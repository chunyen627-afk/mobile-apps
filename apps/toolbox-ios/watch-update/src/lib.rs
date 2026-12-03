mod apk;
use apk::{identify, RELEASES};
use async_trait::async_trait;
use droidmux_client::AdbClient;
use droidmux_package::{InstallOptions, PackageManager, PackageTransferCancellation};
use droidmux_pairing::{
    connect_paired_device, pair_device, CredentialStore, CredentialStoreError, PairingRequest,
    StoredHostCredential, StoredPairedDevice,
};
use serde_json::{json, Value};
use std::{
    error::Error,
    ffi::{c_char, CStr, CString},
    net::IpAddr,
    path::Path,
    sync::Mutex,
    time::Duration,
};
type Result<T> = std::result::Result<T, Box<dyn Error>>;
const CLIENT: &str = "toolbox@iphone";

// Secrets live here only for the duration of one user action. Swift persists the
// successful pairing record as a ThisDeviceOnly Keychain item.
#[derive(Default)]
struct PairStore {
    key: Mutex<Option<StoredHostCredential>>,
    watch: Mutex<Option<StoredPairedDevice>>,
}

#[async_trait]
impl CredentialStore for PairStore {
    async fn load_host_credential(
        &self,
    ) -> std::result::Result<Option<StoredHostCredential>, CredentialStoreError> {
        Ok(self.key.lock().unwrap().clone())
    }
    async fn save_host_credential(
        &self,
        key: &StoredHostCredential,
    ) -> std::result::Result<(), CredentialStoreError> {
        *self.key.lock().unwrap() = Some(key.clone());
        Ok(())
    }
    async fn load_paired_device(
        &self,
        id: &str,
    ) -> std::result::Result<Option<StoredPairedDevice>, CredentialStoreError> {
        Ok(self
            .watch
            .lock()
            .unwrap()
            .as_ref()
            .filter(|w| w.device_id == id)
            .cloned())
    }
    async fn save_paired_device(
        &self,
        device: &StoredPairedDevice,
    ) -> std::result::Result<(), CredentialStoreError> {
        *self.watch.lock().unwrap() = Some(device.clone());
        Ok(())
    }
}

fn field<'a>(v: &'a Value, key: &str) -> Result<&'a str> {
    v[key]
        .as_str()
        .filter(|s| !s.is_empty())
        .ok_or_else(|| format!("缺少 {key}").into())
}

async fn text(client: &AdbClient, service: &str) -> Result<String> {
    let bytes = client.read_service(service).await?;
    Ok(std::str::from_utf8(&bytes)?.trim().to_owned())
}

async fn versions(manager: &PackageManager<'_>) -> Result<Vec<Value>> {
    let mut values = Vec::new();
    for release in &RELEASES {
        let details = manager.package_details(release.id).await?;
        values.push(json!({"name":release.name,"id":release.id,"code":details.version_code.ok_or("無法讀取手錶版本")?,
            "version":details.version_name,"target":release.code}));
    }
    Ok(values)
}

async fn execute(input: Value) -> Result<Value> {
    let action = field(&input, "action")?;
    if action == "identify" {
        let release = identify(Path::new(field(&input, "path")?))?;
        return Ok(json!({"id":release.id,"name":release.name}));
    }
    let address: IpAddr = field(&input, "host")?
        .parse()
        .map_err(|_| "請輸入手錶無線偵錯畫面的 IP 位址")?;
    let host = address.to_string();
    let port = input["port"]
        .as_u64()
        .and_then(|v| u16::try_from(v).ok())
        .filter(|p| *p != 0)
        .ok_or("連接埠無效")?;
    let store = PairStore::default();
    if action == "pair" {
        let request = PairingRequest {
            host,
            port,
            pairing_code: field(&input, "code")?.into(),
            client_name: CLIENT.into(),
        };
        let watch = pair_device(request, &store).await?;
        let key = store.load_host_credential().await?.ok_or("無法儲存配對")?;
        return Ok(
            json!({"guid":watch.device_id,"fingerprint":watch.certificate_fingerprint,"key":key.expose_private_key_pem()}),
        );
    }
    if action != "versions" && action != "update" {
        return Err("未知操作".into());
    }
    let saved = &input["identity"];
    let guid = field(saved, "guid")?;
    store
        .save_host_credential(&StoredHostCredential::new(
            field(saved, "key")?.into(),
            CLIENT,
        ))
        .await?;
    store
        .save_paired_device(&StoredPairedDevice {
            device_id: guid.into(),
            host: host.clone(),
            certificate_fingerprint: field(saved, "fingerprint")?.into(),
        })
        .await?;
    let client = connect_paired_device(guid, host, port, &store).await?;
    if text(&client, "shell:getprop persist.adb.wifi.guid").await? != guid {
        return Err("這台裝置與配對的手錶不同，請確認連線埠。".into());
    }
    if text(&client, "shell:getprop ro.build.characteristics")
        .await?
        .split(',')
        .all(|c| c.trim() != "watch")
    {
        return Err("連線的裝置不是手錶。".into());
    }
    let manager = PackageManager::new(&client);
    let before = versions(&manager).await?;
    if action == "versions" {
        return Ok(json!({"versions":before}));
    }
    let dir = Path::new(field(&input, "directory")?);
    let mut pending = Vec::new();
    for (release, current) in RELEASES.iter().zip(&before) {
        if current["code"].as_u64().unwrap_or(0) >= release.code {
            continue;
        }
        let path = dir.join(format!("{}.apk", release.id));
        if !path.is_file() {
            return Err(format!("請先匯入已簽署的{} APK。", release.name).into());
        }
        if identify(&path)?.id != release.id {
            return Err("更新包與預定套件不同。".into());
        }
        pending.push((release, path));
    }
    if pending.is_empty() {
        return Ok(json!({"versions":before}));
    }
    let install = async {
        for (release, path) in pending {
            manager
                .install_apk(
                    &path,
                    InstallOptions::default(),
                    PackageTransferCancellation::default(),
                    |_| {},
                )
                .await
                .map_err(|e| {
                    format!("{} 安裝失敗，請確認原簽章並重新讀取版本：{e}", release.name)
                })?;
            if manager.package_details(release.id).await?.version_code != Some(release.code) {
                return Err(format!("{} 安裝後回讀版本不符", release.name).into());
            }
        }
        Ok::<_, Box<dyn Error>>(json!({"versions":versions(&manager).await?}))
    }
    .await;
    let screen = text(&client, "shell:input keyevent KEYCODE_SLEEP").await;
    if install.is_ok() && screen.is_err() {
        return Err("已完成更新，關閉錶螢幕時連線中斷。請讀回版本。".into());
    }
    install
}

// Each call is made off the main thread. The caller owns the returned CString.
#[no_mangle]
pub unsafe extern "C" fn watch_update_run(request: *const c_char) -> *mut c_char {
    let result = std::panic::catch_unwind(|| -> Result<Value> {
        if request.is_null() {
            return Err("缺少資料".into());
        }
        let input = serde_json::from_slice(CStr::from_ptr(request).to_bytes())?;
        let rt = tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()?;
        rt.block_on(async { tokio::time::timeout(Duration::from_secs(300), execute(input)).await? })
    });
    let value = match result {
        Ok(Ok(v)) => v,
        Ok(Err(e)) => json!({"error":e.to_string()}),
        Err(_) => json!({"error":"更新程序中斷，請重新讀取手錶版本。"}),
    };
    CString::new(value.to_string()).unwrap().into_raw()
}

#[no_mangle]
pub unsafe extern "C" fn watch_update_free(value: *mut c_char) {
    if !value.is_null() {
        drop(CString::from_raw(value));
    }
}
