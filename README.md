# Mobile Apps

工具箱 build 51 補上 [Hermes 手機對話](apps/desk-remote-ios/README.md)的推理強度、拍照及相簿選圖。[驗證紀錄](apps/toolbox-ios/README.md)。

工具箱 build 50 顯示電腦模式與 35B 狀態。可從 [Hermes 對話列表](apps/desk-remote-ios/README.md)切回日常，保留執行中的挖礦。若挖礦已關閉，會先要求當次同意。[驗證紀錄](apps/toolbox-ios/README.md)。

工具箱 0.8.0 build 47 可從「桌面遙控」自動開啟已設定的 Hermes 桌面程式，使用本機 35B 進行多輪工作。[使用說明與驗證狀態](apps/toolbox-ios/README.md)。

工具箱 0.8.0 build 46 在[桌面遙控](apps/desk-remote-ios/README.md)加入可選的 Hermes 本機 35B 任務入口。僅在支援的電腦顯示。手機端已實作，驗證狀態見[工具箱紀錄](apps/toolbox-ios/README.md)。

個人手機 App 專案集。每個 App 有獨立目錄、使用說明與編譯流程。

0.3.1 保留資料夾索引跨勾選組合重用、手機本機診斷匯出及 VLC 解碼，新增掃描階段診斷並移除影片裁切選項，一律完整等比例顯示。來源 `1d2e425` 通過 34 項單元、5 項模擬器 UI 測試及 Release 封裝，已檢查原生影片、兩種 AVI 與診斷匯出畫面；已覆蓋更新手機，USB 讀回確認 0.3.1／build 4。新版實機功能與長時間穩定性待確認，偶發閃退原因仍未確認。

| App | 平台 | 用途 | 驗證狀態 |
| --- | --- | --- | --- |
| [光盒相簿](apps/album-ios) | iPhone / iOS 17+ | SMB 相簿、資料夾索引、照片預載、影片播放與診斷匯出 | 0.3.1 的 39 項測試、畫面檢查及封裝通過；已覆蓋安裝並讀回確認 build 4，新版功能回歸與偶發退出問題待實機驗證 |
| [工具箱](apps/toolbox-ios) | iPhone / iOS 17+ | 相簿、礦機狀態、桌面遙控、溫濕度與手錶連結合成一個 App，底部分頁切換，只佔 1 個側載名額；沿用相簿的 Bundle ID 覆蓋安裝 | 0.7.0 build 31 已加入手錶連結。iPhone 與 iPad 模擬器通過，實機道路導航待驗。開發分支為 `claude/toolbox-ios`。[驗證紀錄](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46144782087) |
| [桌面遙控](apps/desk-remote-ios) | iPhone / iOS 17+ | 在手機上看 Claude／Codex 桌面版的對話、傳訊息、回答問題、按視窗、核准提權；電腦端有 Python 小幫手 | 0.6.2 build 14 已裝在手機；程式在 `claude/desk-remote` 分支，已併進工具箱的 `claude/toolbox-ios` |
| [礦機狀態](apps/miner-status-ios) | iPhone / iOS 16+ | 以燈號與白名單詳情顯示礦機狀態；預設離線示範，可手動設定唯讀來源（僅前景） | macOS CI 編譯通過；80 項單元測試、11 項模擬器 UI 測試 0 失敗，截圖已人工檢視（[run 40109294512](https://github.com/chunyen627-afk/mobile-apps/actions/runs/40109294512)）；IPA 以公開 prerelease 發布；**build 2 實機通過**（打得開、畫面正常），接電腦端唯讀服務的真實資料兩台皆綠燈；iPad 未驗證 |

## 目錄

```text
apps/
  album-ios/               光盒相簿（SwiftUI 原生 App）
  miner-status-ios/        礦機狀態（SwiftUI、XcodeGen，沿用相簿架構）
  desk-remote-ios/         桌面遙控（SwiftUI；pc-helper/ 是電腦端小幫手）
  thermo-ios/              溫濕度（只在工具箱裡；pc-gateway/ 是電腦藍牙閘道，esp32/ 是 CYD 藍牙／Wi-Fi 閘道原始碼）
  toolbox-ios/             工具箱（直接編譯上面四個工具的原始碼，不複製）
.github/workflows/
  album-ios.yml            相簿的 macOS 編譯與測試
  miner-status-ios.yml     礦機的 macOS 編譯與測試（只在開發分支 push 時觸發，不上傳大檔）
  desk-remote-ios.yml      桌面遙控的 macOS 編譯與測試（只在開發分支 push 時觸發）
  toolbox-ios.yml          工具箱的 macOS 編譯與測試（相簿、礦機、桌面遙控或溫濕度原始碼改動時也會執行）
docs/
  ios-app-autonomous-ci.md 新 App 的 AI 自主建置流程與實戰日記
```

後續新 App 放在 `apps/<名稱>/`，各自建立 README 與必要的 workflow，並依 [AI 自主建置流程](docs/ios-app-autonomous-ci.md) 建置與驗證。

**工具箱整合規劃**：免費 Apple 帳號每台裝置只能同時啟用 3 個側載 App（SideStore 本身佔 1 個），每 7 天最多建立 10 個 App ID。因此各工具最終會整合成一個「工具箱」App，打開後從首頁選要進哪一個工具，只佔 1 個名額、只需續簽一次。流程：每個新工具先做成單獨 App，模擬器測試與截圖檢視通過、實機確認能動，再以同一份模組整合進工具箱；工具箱預計沿用相簿的 Bundle ID，覆蓋安裝時保留相簿資料。目前順序：礦機驗穩（含收益與電費，0.6.0 已完成）→ 整合（進行中，[apps/toolbox-ios](apps/toolbox-ios)；首頁改用底部分頁，每個工具一頁）→ 規劃之後的新 App。STM32 板子相關內容留在 [stm32h7s78-project](https://github.com/chunyen627-afk/stm32h7s78-project)。

## 相簿下載與安裝

先在 macOS CI 的 iPhone 模擬器執行單元測試與實際 UI 操作，保留截圖，通過後才產出供手機更新的 IPA。Windows 本機沒有 Apple iOS 模擬器。模擬器使用人工產生的媒體，不含私人相簿；實際 SMB、iPhone 效能與裝置限定問題仍需實機確認。

前往 [0.3.1 已驗證編譯](https://github.com/chunyen627-afk/mobile-apps/actions/runs/39559469901)，在 Artifacts 下載 `Lightbox-unsigned-ipa`。來源 `1d2e425`，Xcode 16.4、iPhone 16 Pro / iOS 18.5 模擬器，39 項測試與封裝檢查均通過，另保留截圖及閃退分析符號檔。產物到期時可從 [Build Album iOS](https://github.com/chunyen627-afk/mobile-apps/actions/workflows/album-ios.yml) 手動重建。

產物為**未簽署 IPA**，需用自己的 Apple 帳號簽署後才能裝到 iPhone。Windows 可使用 Sideloadly；免費帳號簽署需每 7 天續簽。編譯成功不代表手機上的 SMB 連線與播放已經通過實測。完整功能、設定與限制請看 [相簿 README](apps/album-ios/README.md)。

2026-10-24：光盒相簿 0.3.2／build 5 已加入暫停照片雙指縮放／拖移及暫停影片控制列切換，已授權推送獨立功能分支。第二輪 macOS CI 編譯與 41 項單元通過，UI 3／6 通過；正依錄影修正並重測，尚無新版 IPA。最新證據與操作說明見 [App README](apps/album-ios/README.md)。

2026-10-21 手機續簽進度：使用者已透過 SideStore 匯入相簿，切回 ZeroTier 後確認設定保留且可播放。重開登出問題經 USB 取證定位為缺少 App Group、反覆執行清除登入的維護；以官方 IPA 覆蓋後權限恢復，連續兩次重開均保持登入。17:13 使用者將 App 全部滑掉、關閉螢幕後，排程成功續簽相簿與 SideStore，USB 讀回兩份新描述檔確認有效至 10/28 17:13（台灣時間）。使用者接受實際續簽成功即可；鎖屏通知未顯示，後續發現通知標題空白，但原因及補填後結果未驗證。Windows 舊背景續簽已停用。下次依 [續簽快速重建與避坑](docs/iphone-renewal-rebuild.md) 接手，避免重走已排除的問題。

本公開倉庫使用 GitHub 標準 macOS runner，workflow 會在私人倉庫跳過。不要將照片、真實連線設定、密碼或 Apple 憑證提交到倉庫。

## 文件維護

通用入門與 AI 交接請先讀 [Windows → iPhone 免費開發與安裝快速上手](docs/windows-iphone-quickstart.md)。指南不包含特定 App 名稱、個人帳號、網路位址或私人路徑；倉庫內版本為原稿。當前以 iPhone 為優先；實際 0.3.1 IPA 宣告 iPhone／iPad，但 iPad 尚未驗證。

每次功能、操作方式、建置流程、限制或驗證結果變更時，同步更新對應 App 的 README；影響專案總覽時也更新此檔案。明確分開實作完成、編譯通過、模擬器通過與實機通過，並附上測試證據。

最後更新：2026-11-01。
