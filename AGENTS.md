# Repository instructions

- 新接手先讀 [Windows／iPhone 開發快速上手與 AI 交接](docs/windows-iphone-quickstart.md)，再讀根目錄與目標 App 的 README。通用教學不得加入特定 App 名稱、私人 IP、帳號或路徑；此倉庫版本為原稿，桌面僅為同步副本。
- 實機安裝前若存在 `.runtime/install-handoff.md`，讀取本機版本與固定安裝副本資訊；該目錄已忽略，不得把其中的私人路徑與裝置資訊提交公開倉庫。
- 處理手機續簽、SideStore 登入或環境重建前，必讀 [續簽快速重建與避坑](docs/iphone-renewal-rebuild.md)。先確認既有驗收，不重做已成功流程；缺少通知與續簽失敗必須分開判定。
- 當前產品優先支援 iPhone；畫面使用動態容器尺寸，不綁定機型或吋數。實際 0.3.0 IPA 的 UIDeviceFamily 為 [1, 2]，但 iPad 尚未驗證；以封裝產物為準，不可只憑專案層設定或可安裝就宣稱平板適配完成。

- 使用繁體中文撰寫使用者文件。
- 每個手機 App 位於 `apps/<app-name>/`，共用 CI workflow 放在 `.github/workflows/`。
- 新增 App 或為 App 建 CI 時，依 [新 iOS App：AI 自主建置與驗證流程](docs/ios-app-autonomous-ci.md) 操作：沿用 album-ios 架構，失敗靠公開 annotation 自行修到通過，不上傳大檔，不請使用者複製 log。
- 修改功能、安裝方式、設定、建置流程、已知限制或驗證狀態時，必須在同次提交更新對應 App 的 README；總覽受影響時也更新根目錄 README。
- README 必須區分實作完成、編譯通過、模擬器測試通過與實機測試通過，不可用靜態檢查代替執行結果。已驗證結果附 workflow 或其他可查證證據。
- 提交一律用匿名身分，不可用本名或個人信箱（公開倉庫）：`git -c user.name=chunyen627-afk -c user.email=266673425+chunyen627-afk@users.noreply.github.com commit …`，或先在工作目錄 `git config user.name chunyen627-afk` 與 `git config user.email 266673425+chunyen627-afk@users.noreply.github.com`。推送前用 `git log -1 --format='%an <%ae> / %cn <%ce>'` 確認作者與提交者都是這組；不是就用同一組身分 `git commit --amend --reset-author --no-edit` 修正後再推。
- 不提交個人媒體、真實 SMB 位址與帳密、Apple 憑證、登入資訊或本機執行暫存。
- CI 只使用公開倉庫的標準 GitHub-hosted runner，不自行切換付費方案。
- 實機安裝只處理本專案 App；不得更新、還原或抹除 iPhone 的 iOS。系統升級由使用者在手機上自行決定。
