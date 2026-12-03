use sha2::{Digest, Sha256};
use std::{
    collections::BTreeMap,
    fs::File,
    io::{Read, Seek, SeekFrom},
    path::Path,
};
use zip::ZipArchive;

pub struct Release {
    pub id: &'static str,
    pub name: &'static str,
    pub code: u64,
    pub content: &'static str,
}

// These digests identify the exact uncompressed release contents before local APK signing.
pub const RELEASES: [Release; 3] = [
    Release {
        id: "tw.royaloak.tourbillon",
        name: "原生錶面",
        code: 5,
        content: "75bfc847e68ac3dc6bcd29cbfd1bc82cbdb5c8194c95d0cf7613ea97229f1bbb",
    },
    Release {
        id: "tw.royaloak.viewer",
        name: "流暢版",
        code: 24,
        content: "4e07d753564a54276f7cfbf7d7c8a27ac58f14db86378ef53ea9682dbaac5d47",
    },
    Release {
        id: "io.github.chunyen627afk.watch7bridge",
        name: "橋接器",
        code: 26,
        content: "eabc4f12c8261fe147ac0b41f6622fa8e701fd2d62937db0d4e085f5e947f646",
    },
];

fn signature_entry(name: &str) -> bool {
    name.strip_prefix("META-INF/").is_some_and(|file| {
        !file.contains('/')
            && (file == "MANIFEST.MF"
                || [".SF", ".RSA", ".EC", ".DSA"]
                    .iter()
                    .any(|suffix| file.ends_with(suffix)))
    })
}

pub fn identify(path: &Path) -> Result<&'static Release, Box<dyn std::error::Error>> {
    let mut file = File::open(path)?;
    if file.metadata()?.len() > 64 * 1024 * 1024 {
        return Err("APK 超過大小限制".into());
    }
    let mut zip = ZipArchive::new(file.try_clone()?)?;
    // v2/v3 signing block footer directly precedes the central directory.
    let offset = zip
        .central_directory_start()
        .checked_sub(16)
        .ok_or("APK 格式錯誤")?;
    file.seek(SeekFrom::Start(offset))?;
    let mut magic = [0; 16];
    file.read_exact(&mut magic)?;
    if &magic != b"APK Sig Block 42" {
        return Err("需要使用原金鑰簽署的 v2 或 v3 APK。".into());
    }
    let mut entries = BTreeMap::new();
    let mut remaining = 64_u64 * 1024 * 1024;
    for index in 0..zip.len() {
        let entry = zip.by_index(index)?;
        if entry.is_dir() || signature_entry(entry.name()) {
            continue;
        }
        let name = entry.name().to_owned();
        let mut sum = Sha256::new();
        let size = std::io::copy(&mut entry.take(remaining + 1), &mut sum)?;
        remaining = remaining.checked_sub(size).ok_or("APK 解壓後過大")?;
        if entries.insert(name, sum.finalize()).is_some() {
            return Err("APK 項目重複".into());
        }
    }
    let mut sum = Sha256::new();
    for (name, digest) in entries {
        sum.update((name.len() as u32).to_be_bytes());
        sum.update(name.as_bytes());
        sum.update(digest);
    }
    let hex = format!("{:x}", sum.finalize());
    RELEASES
        .iter()
        .find(|r| r.content == hex)
        .ok_or_else(|| "檔案內容與此版工具箱指定的更新不一致。".into())
}
