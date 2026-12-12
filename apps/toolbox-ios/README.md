# 工具箱（toolbox-ios）

## build 51 搭配新版 Windows 小幫手

[桌面遙控的電腦端修正](../desk-remote-ios/README.md)可將 Hermes 回覆裡支援的 Markdown 網路圖片顯示為可放大的縮圖。已在 Windows 驗證讀取與補圖，手機沿用原 build 51 安裝檔。本次未另建置，實機顯示待確認。

## 0.8.0 build 51 · Hermes 推理與看圖

在「桌面遙控 → 電腦 → Hermes・本機 35B」開新對話時可選推理強度。續聊時點頂端的「推理強度」即可選下一則訊息要使用的程度。新舊對話都能按相機或相簿圖示，可搭配文字、語音轉文字或只傳照片。每次最多 4 張。需要搭配[新版小幫手](../desk-remote-ios/README.md)。

[build 51 建置及模擬器測試](https://github.com/chunyen627-afk/mobile-apps/actions/runs/48980745608)通過。iPhone 模擬器 361 項測試通過，包含新對話和續聊的推理選擇、模擬拍照、圖片回看及只傳圖片。小幫手 241 項測試中有 9 項跳過，其餘通過。已核對未簽署安裝檔版本 0.8.0 build 51。實體 iPhone 上的拍照與相簿選取尚未驗證。

## 0.8.0 build 50 · 切回日常的狀態驗證

保留 build 49 的操作及單次確認。從「桌面遙控 → 電腦 → Hermes・本機 35B」可查看模式，非日常且允許切換時可按「切回日常」。修正[模擬器讀到圖示](https://github.com/chunyen627-afk/mobile-apps/actions/runs/48961567824)的問題，分開驗證切換前後的模式及模型文字。[build 50 第二次建置](https://github.com/chunyen627-afk/mobile-apps/actions/runs/48965412812/attempts/2)已編譯並通過 iPhone 模擬器 361 項測試，含切回日常與新對話。電腦小幫手測試 239 項中有 9 項跳過，其餘通過。已核對未簽署安裝檔為 0.8.0 build 50。尚未在實體 iPhone 驗證。

## 0.8.0 build 49 · 手機切回日常

前往「桌面遙控 → 電腦 → Hermes・本機 35B」。電腦處於其他可切換模式時，按「切回日常」即可要求載入 35B。挖礦已經在跑時會繼續。若已關閉，請確認「啟動挖礦並切回日常」，並在手機單獨批准本次 elevate 請求。取消或未確認就不發送。日常模式下隱藏按鈕。此版取代 build 48 的載入鍵。詳見[桌面遙控](../desk-remote-ios/README.md)。

手機功能已實作。編譯、模擬器與實機待驗證。

## 0.8.0 build 48 · 查看電腦模式、載入 35B

桌面遙控的電腦頁顯示目前控制台模式和模型狀態。進入 Hermes，可查看記憶體、算力、TPS 及顯存用量，亦可手動載入 35B。只送出載入模型要求，不啟停挖礦。上次異常關機仍在保護模式、狀態不明或控制台忙碌時不能載入。手機不直接連到模型服務。詳細條件見[桌面遙控說明](../desk-remote-ios/README.md)。[build 48](https://github.com/chunyen627-afk/mobile-apps/actions/runs/48960961589) 編譯及模擬器通過，未做實機測試。此版載入按鈕已由 build 50 取代，搭配新版小幫手請使用 build 50。

## 0.8.0 build 47 · 自動開啟 Hermes

「桌面遙控 → 電腦 → Hermes・本機 35B」會檢查並啟動電腦上的 Hermes，開啟後不重複啟動。按右上角新增對話即可執行任務。保留遊戲及保護模式，不自動載入關閉的模型。電腦端已實測跨輪記憶、寫檔讀回及停止，手機端新增模擬器測試。已同步更新測試預期數，建置、模擬器與真機驗證待完成。詳見[設定與限制](../desk-remote-ios/README.md)。

## 0.8.0 build 46 · 桌面遙控加入 Hermes

在「桌面遙控」選擇已配對且啟用 Hermes 的電腦，點「Hermes・本機 35B」和右上角的新增對話圖示。可打字或語音輸入、查看執行進度、停止本輪及接續手機建立的對話。模型離線時仍可讀取已保存的對話。沒有啟用的電腦維持原樣。需要電腦端新版小幫手，見[設定說明](../desk-remote-ios/README.md)。此版的 Hermes 不傳照片，不從手機核准工具權限。已實作手機介面，建置、模擬器和實機驗證待完成。

**iPad mini 檢查（2026-12-03，模擬器全數通過）**：使用者要把 build 45 裝到 iPad mini 8。第一輪 [run 47095160649](https://github.com/chunyen627-afk/mobile-apps/actions/runs/47095160649) 在 iPad mini (A17 Pro)、iPadOS 26.5 模擬器（744×1133 點；雲端尚無 iPad mini 8 的模擬器）跑 365 項：364 項通過；手錶分頁新增的 iPad 版面截圖（儀表板、錶盤圖庫、導航、手錶工具、更新手錶，直式與橫式）全數完成、版面正常。唯一失敗的 `testWatchHubSettingsAndPower` 是測試點在開關列寬度 91% 處，iPad 的列較寬點不到開關；改為從右緣往內 28 點後重跑。第二輪 [run 47109374847](https://github.com/chunyen627-afk/mobile-apps/actions/runs/47109374847) 手錶測試與截圖全數通過；iPad 只剩 `IPadLayoutShots.test2Miner` 輸入控制密碼時欄位尚未取得鍵盤就打字（第一輪同一項通過），改為點到欄位取得鍵盤再打字；同輪 iPhone 的 `test38ClaudeUpdateIsPressedOnlyFromThePhone` 偶發逾時（第一輪通過，與 iPad 無關）。第三輪 [run 47124081846](https://github.com/chunyen627-afk/mobile-apps/actions/runs/47124081846) iPad 與 iPhone 兩個工作全數通過（iPad 工具箱 UI 18 項、相簿 UI 6 項、桌面遙控 UI 及各單元測試 0 失敗；188 張 iPad 截圖）。未見 iPad 版面問題。iPad mini 8（8.5 吋）實機、藍牙連手錶、SMB 相簿與 SideStore 安裝未驗證。

工具箱 0.8.0 build 45 在「手錶連結 → 手錶工具 → 更新手錶」新增 iPhone 直連 Watch7 的更新器，適用於已安裝橋接 0.8.4 的手錶。開啟手錶 Wi-Fi 與無線偵錯，兩台裝置連到同一網路，首次輸入 IP、配對埠及六位配對碼。之後使用無線偵錯首頁的連線埠讀取實際版本。更新檔可隨私人 IPA 附帶，也可從 iPhone「檔案」一次匯入三個已簽署 APK。Android 覆蓋更新需沿用各套件既有簽章；公開建置不含私人 APK。「更新手錶」會先核對更新檔內容與版本需求，依序更新不足的原生錶面、流暢版及橋接，逐一讀回版本，安裝作業結束後送出關閉錶螢幕指令。中斷後可重讀並繼續。對應版本為原生 1.4（5）、流暢版 1.10.5（24）、橋接 0.8.6（26）。本次私人交付版已內附三個原簽章 APK；手機可直接配對並更新。已以 Android SDK 核對套件名稱、版本、內容與舊版簽章，並核對私人 IPA 內版本 0.8.0（45）、容量 86,042,566 位元組與上傳後 SHA-256 `9a1b97e120151b525a712bfdf468cd3a9c9b9e5186d38fa7de26acc93be733b1`。iPhone 模擬器 359 項 XCTest 通過，包含更新頁的配對與檔案控制。以本機模擬手錶端點驗證配對、三個測試 APK 的完整傳輸、讀回版本、重試略過與送出熄屏指令。Watch7 實機配對、覆蓋安裝、熄屏與照片外圈仍待驗證。[建置與測試紀錄](https://github.com/chunyen627-afk/mobile-apps/actions/runs/47042391654)

0.8.0 build 44 支援「我的照片」自由配置的四角外圈。點預覽角落或編輯器內的「外圈資訊」，各自選日期、電量、步數、天氣、最近心率或隱藏，並可在編輯器中自選顏色與恢復預設色。外圈隨草稿與命名配置儲存。搭配橋接 0.8.6（26）、原生錶面 1.4 及選用的流暢版 1.10.5。iPhone 模擬器 358 項 XCTest 全數通過，包含編輯照片左上外圈、切回預設配置、重新進入編輯器後讀回電量與秒數選擇。已核對未簽署 IPA 的版本 0.8.0（44）、大小 61,282,373 位元組及私人雲端檔案 SHA-256 `59c668d0b8474d1cc6a5b9ce63ed7a9074204a316334cdfe5b0469b7d0778cb7`。手機代更新橋接器仍是後續功能；照片與四角外圈在原生及流暢版上的同步、充電靜音與抬腕恢復待實機驗證。[建置與測試紀錄](https://github.com/chunyen627-afk/mobile-apps/actions/runs/47020015906)

0.8.0 build 43 在「錶盤圖庫 → 我的照片」新增自由配置。直接點「編輯照片錶盤」，可分別拖曳、縮放、改色或隱藏時間、日期、步數，時間可選 12／24 小時，點「秒數」可切換顯示或隱藏。可命名儲存並用既有藍牙套用。舊草稿維持原配置。點「完成」啟用自由配置，點「使用預設配置」可切回原版並保留編輯內容。原生錶面需 1.4、橋接需 0.8.5，啟用流暢版時另需 1.10.5。iPhone 模擬器 358 項 XCTest 全數通過，包含更改秒數、切回預設並重新開啟後仍保留選擇。已核對未簽署 IPA 內版本 0.8.0（43）、大小 61,267,693 位元組與 SHA-256 `157a56aea3294ab3f7b67a00e595f0c421f2ddc40cc0d75f58a2090459362960`。照片透過藍牙套用、原生與流暢版顯示及充電行為待實機驗證。[建置與測試紀錄](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46933218791)

0.8.0 build 42 在錶盤圖庫的九款自製面盤加入個別走時聲與 0–100% 音量，可隨命名組合儲存。「套用到手錶」沿用配對藍牙；搭配橋接 0.8.4 及流暢版 1.10.4，在流暢版播放，充電、熄屏或失去焦點時靜音。音量只調整走時聲。舊草稿可繼續使用。iPhone 模擬器執行 357 項 XCTest，全部通過，包含切換兩款錶盤後讀回各自音量。已核對未簽署 IPA 的版本與 SHA-256（`1903f74424d6ace918a50bac1e06ba77c69dc4cf1187b39d84730a94e81a9e14`）。手機與手錶的藍牙同步、實際音量及充電靜音待實機驗證。[建置紀錄](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46712847599)

若 GitHub 因無可用 macOS 主機而取消建置，可在提交訊息加上 `[intel-runner]`，使用同為免費標準規格的 Intel 主機執行相同的 iPhone 測試與封裝流程。備用主機的時限為 180 分鐘，容納速度較慢的模擬器。

build 41 修正通知與來電編輯器的暫態綁定；LINE、簡訊、來電的欄位在展開與收合時均有穩定的儲存位置。重開工具箱會採用 Core Bluetooth 還原的服務與訂閱，提醒設定、錶盤及導航回覆也會更新連線狀態。配對和手錶端設定會保留。回歸測試涵蓋重複開關 LINE 自訂提醒、收合子欄位與變更震動。手機實機閃退原因與修復效果仍需核對。

工具箱 0.8.0（40）[完整建置與測試](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46438682371) 通過。8 個 XCTest 套件共 357 項通過，包含手錶核心 36 項、工具箱 UI 10 項。未簽署 IPA 為 61,214,916 bytes，SHA-256 為 `8ddbbe702e1fe136bacdbb39bda8a63be7f5e2f60f1857f1ce8aa91c344761e9`。

build 40 手錶首頁、圖庫編輯、通知設定、電量和導航入口已通過 [iPhone 模擬器測試](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46434590229)。Watch7 以測試指令確認橋接 0.8.2 可套用設定、拒絕無效秒數並回報網路狀態。實際 iPhone 藍牙命令與騎乘導航仍待驗收。build 39 的 [完整測試及 IPA 封裝](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46425378933) 已通過，IPA SHA-256 為 `518d8f2b47d4a4131b3f1899238bfdb4313a7915afb9eaa4735991406d103fc3`。

工具箱 0.8.0 build 40 的手錶首頁整合導航與騎乘、通知與來電、三個可替換捷徑、常用目的地、錶盤組合與電量趨勢。新設定搭配手錶橋接 0.8.2，安裝後可從「手錶連結」使用。手機端實機驗證待覆蓋安裝。

Build 40 在「手錶連結」加入自製錶盤四個可自訂外圈位置，導航入口預設使用 Watch7 原生 Google 地圖，支援手機核對地點後傳送座標。搭配手錶橋接 0.8.1。[功能與驗證紀錄](../watch-link-ios/README.md)


## 工具箱 build 39 手錶圖庫

「手錶連結」集中錶盤圖庫、健康與運動、手錶工具、天氣與行事曆。圖庫提供六種陀飛輪配色、日常數位、運動數位與照片。每款可分別設定兩個資訊欄位與流暢版自動啟動。照片置中裁切後只傳給已訂閱的單一手錶。顯示手錶已儲存需收到同一筆設定的回覆。免費資源在開啟圖庫時核對來源，各款連到作者頁。初次需網路，清單可離線查看。分類優先使用作者標註。六款機械預覽從已連線手錶的本機圖層產生並快取在手機。編譯、模擬器與手機連錶驗證分開記錄。

## 工具箱 build 38 連線狀態

iPhone 收到藍牙關閉或重設事件會立即清除舊訂閱與待發資料。重回手錶連結頁時會核對手錶是否回應。搭配手錶橋接 0.7.3，前景頁面在近期沒有資料時約每 8 秒詢問一次手錶狀態，超過 16 秒沒有回應會取消綠色連線指示。上次同步顯示到秒。使用者實機驗證手機顯示的時序仍待覆蓋安裝驗收。

第一次建置有 355 項測試通過，桌面遙控長對話的 UI 測試在 XCTest 讀取文字啟用點時失敗。重跑版本用文字框與輸入欄的位置核對最後一則回覆是否完整顯示。[首次測試紀錄](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46410428761)

## 工具箱 build 37 手錶運動與 GPS 軌跡

已通過模擬器測試與 IPA 封裝，版本 0.8.0（37），SHA-256 為 `fdc0b8875a2b26fb2bc6978dbdd86e0988bbfa128b146d7cd9f9b9cd67cc0f7a`。已核對主程式內嵌的 HealthKit 權限。手錶端已在 SM-L310 驗證合成 GPS 點分頁與確認；戶外軌跡、實際 iPhone 藍牙接收和 Apple 健康寫入仍待實機驗證。[建置與測試紀錄](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46282779210)

封裝時直接檢查 Mach-O 內的 HealthKit 權限，供個人帳號重簽。指定產出 IPA 的建置各自跑完，避免後續更新取消前一份已要求的安裝檔。

手錶橋接 0.7.0 在「運動 GPS」中由使用者選擇運動並開始、結束。活動的定位、時間、距離由手錶記錄；手機離線時也可收集。工具箱在藍牙重連後分批儲存，完成後在「手錶連結 → 運動軌跡」依日期查看活動與地圖。「健康與活動」彙整一日與近七日運動次數和已結束場次的總時間；時段重疊的被動運動優先使用手動場次。沒有定位點時仍保留活動時間，定位中斷超過 90 秒分開繪製。日常查看不用授權 Apple 健康。實際戶外路線、熄屏持續定位及耗電待驗證。

## 工具箱 build 36 活動紀錄

可選擇日期，手動將步數、爬升樓層與起訖完整的運動寫入 Apple 健康。首次寫入會由系統詢問授權。產物用 ad hoc 標記 HealthKit 權限，安裝仍需由使用者以 SideStore 個人帳號重簽。重簽後授權與寫入需在 iPhone 驗證。

「手錶連結 → 健康與活動」顯示手錶健康服務提供的每日步數、距離、總熱量、樓層及爬升。依裝置能力顯示，有收到的項目才會出現。運動紀錄以裝置回報的狀態與類型標示開始及結束，缺少結束事件時標為待同步。手錶在離線期間暫存資料，手機寫入成功後回覆對應版本，重送不會重複累加。歷史資料保留約 90 天。搭配手錶橋接 0.6.0。實際騎乘導航、整晚睡眠、真實運動開始及結束仍需實機驗證。


把相簿、礦機狀態、桌面遙控、溫濕度和手錶連結放進同一個 App（iPhone 與 iPad 共用一個），用分頁切換（iPhone 在底部，iPad 在上方），以後的新工具也加在這裡。

免費 Apple 帳號每台手機同時只能有 3 個側載 App（SideStore 自己佔 1 個），每 7 天也只能建立 10 個 App ID。把工具合在一起，就只佔 1 個名額、只要續簽一次。

## 手錶相機（工具箱 build 35、手錶橋接 0.5.1）

先在 iPhone「手錶連結」點「設定手錶相機通知」並允許通知。手錶從 App 清單點「手機相機」，iPhone 收到「開啟手錶相機」通知。點通知並依系統提示解鎖，工具箱開啟後鏡頭；首次須允許相機和新增照片。手錶收到縮小的預覽後才可按「快門」，手機拍攝並儲存到系統照片。取景只經由已加密的藍牙連線送給發起請求的手錶。離開取景、手機退到背景或手錶連線逾時就結束相機。iPhone 若已被使用者從多工畫面滑掉，請先手動開一次工具箱。

真實通知、解鎖導向、兩端取景延遲、照片儲存及背景省電須由兩台實機一起驗證。

## 心跳與睡眠（工具箱 0.8.0 build 34）

手錶連結頁顯示近七日心率範圍與平均、非運動清醒時段的估計值，以及依醒來日期加總的睡眠時數。平均依各十分鐘格的樣本數加權。睡眠依成對的狀態變化計算，中途清醒時間扣除；資料不足時顯示待同步。此版使用工具箱本機檔案保存約 90 天，寫入成功才通知手錶清除。重新傳送同一格會更新原紀錄。

使用者已在 iPhone 安裝 build 33，在手錶上確認出現多目的地清單。實際道路導航、鎖屏改道、恆亮耗電，以及 build 34 健康資料的實機同步仍待驗證。編譯及模擬器結果以本次建置的 [工具箱工作流程](https://github.com/chunyen627-afk/mobile-apps/actions/workflows/toolbox-ios.yml?query=branch%3Aclaude%2Ftoolbox-ios) 為準。

## 內容

| 分頁 | 來源 | 說明 |
| --- | --- | --- |
| 相簿 | [apps/album-ios](../album-ios) | SMB 相簿、照片與影片播放，功能同光盒相簿 0.3.2 |
| 礦機狀態 | [apps/miner-status-ios](../miner-status-ios) | 燈號、收益與電費、今日電價、開挖建議、遠端控制，功能同礦機狀態 0.6.4（被 iOS 關掉後重開會自動接回來源；挖另一種幣的機器，例如 FPGA 挖 QTC，用它自己的幣價算收益；累計收益估算與約當 BTC；礦池錢包餘額） |
| 桌面遙控 | [apps/desk-remote-ios](../desk-remote-ios) | 在手機上看 Claude／Codex 桌面版的對話、傳訊息（文字、語音、照片）、回答選項問題、按電腦上跳出的視窗、核准需要系統管理員權限的指令、看電腦畫面，功能同桌面遙控 0.6.2；電腦端要裝 `apps/desk-remote-ios/pc-helper` 的小幫手 0.5.29 以上 |
| 溫濕度 | [apps/thermo-ios](../thermo-ios) | 同時看多顆藍牙溫濕度計的溫度、濕度、電量與更新時間，點進去看 24 小時／7 天／30 天紀錄曲線，可改名與隱藏；經 ZeroTier 讀溫濕度計旁的閘道（`apps/thermo-ios/pc-gateway`），可同時設多個閘道。沒有單獨的 App |
| 手錶連結 | [apps/watch-link-ios](../watch-link-ios) | 透過藍牙傳送天氣、行程與 Google 逐向導航到 Galaxy Watch7 |

- **程式只有一份**：工具箱直接編譯各工具資料夾裡的原始碼（溫濕度只有工具箱版，沒有啟動檔），只排除它們各自的啟動檔（`LightboxApp.swift`、`MinerStatusApp.swift`、`DeskRemoteApp.swift`）與 Info.plist。單獨的相簿、礦機與桌面遙控 App 仍可從同一份原始碼建置。
- **桌面遙控的通知連結**：小幫手的手機通知帶 `deskremote://` 連結，工具箱也接這個連結，點通知會切到桌面遙控分頁、直接開那個對話（分頁列先收到連結，再交給分頁）。單獨的桌面遙控 App 還裝著時，iOS 會挑其中一個開；停用單獨版後就固定開工具箱。
- **記住上次的工具**：下次打開時回到上次用的分頁。
- **各分頁保留自己的畫面**：切到另一個工具再切回來，畫面停在原處。
- **iPad**：同一個 App 也是 iPad 原生版面（`TARGETED_DEVICE_FAMILY` "1,2"；其實 0.6.1 以前的 IPA 就已經是 iPhone＋iPad，`project.yml` 專案層寫的 "1" 被 XcodeGen 的 target 預設蓋掉，現在兩層都明寫 "1,2"）。iPadOS 18 起分頁在畫面上方。為 iPad 調過的地方：礦機左右分欄（左邊清單設最少 300 點（iPad mini 直向實測約 310 點，原本約 288，狀態文字仍會折行）、機器排在最上面、右邊預設顯示第一台、開停的確認框指著按鈕）；相簿資料夾、溫濕度列表與詳情、桌面遙控的電腦清單、電腦頁與對話列表在寬螢幕（橫向）維持約 720 點寬置中，不拉滿；溫濕度詳情在 iPad 橫向時兩排選項並成一排、曲線改矮，不用捲就看得到；桌面遙控對話在打字時，上方的跳出視窗卡片縮成一行（名稱＋按鈕）。iPhone 版面不變。

## Watch7 接手入口（2026-11-28）

目前 iPhone 工具箱為 0.7.0 build 31，手錶橋接為 0.3.2 build 5。天氣、行事曆與重連已實機驗證。使用者選擇直接在手錶的 Google 地圖設定導航，其餘聯動以免費方案開發。兩端程式版本、測試證據、費用限制與待確認的需求請見 [Watch7 接手摘要](https://github.com/chunyen627-afk/mobile-apps/blob/claude/watch7-bridge/watch/watch7-bridge/README.md)。

## 語音導航：同名地點讓使用者選（0.8.0 build 33，2026-11-29）

搜尋結果有兩筆以上、而且沒說「最近的」時，不再直接採用第一筆：把最相關的前四筆（去掉重複）由近到遠送到手錶，使用者點了才開始導航；90 秒沒選就取消。只有一筆結果，或說了「最近的…」「附近的…」時照舊直接前往。

驗證狀態：清單排序與訊息格式有單元測試（手錶連結單元測試 27 項）；實際搜尋結果與手錶上的選擇流程尚未在實機驗證。

## 手錶連結新增功能（0.8.0 build 32，2026-11-29）

- 手錶儀表板：裝置卡片、活動圓環與一週步數、天氣、行程、尋找手錶、同步聯絡人。
- Apple 地圖導航：不需要金鑰也不收費。可選機車（開車路線並避開高速公路與收費道路）、開車、步行；與原本的 Google 導航二選一。送到手錶的內容包含箭頭、距離、路名與前方 350 公尺的簡化路線。
- 語音導航：手錶錄音後經藍牙送來，由 iPhone 辨識成文字並傳回手錶確認；確認後以目前位置搜尋並開始導航。說「最近的…」「附近的…」或只說類別時挑直線距離最近的一間。
- Siri 與捷徑：尋找手錶、停止手錶響鈴、手錶狀態、導航並顯示在手錶。

第一次使用語音導航前，請在「手錶連結 → 導航」按「允許語音辨識」與「允許背景定位」。背景定位需要選「永遠」，否則手機收進口袋時無法從手錶開始導航。

驗證狀態：雲端模擬器全部通過（工具箱畫面測試 9 項、手錶連結單元測試 26 項，以及其他工具的既有測試）。模擬器只能驗證編譯、畫面與文字處理；語音辨識、背景定位、實際道路導航、與手錶之間的錄音傳輸都尚未在實機驗證。

安裝檔以未簽署 IPA 交給使用者自行簽署安裝，未公開發佈。

## 手錶連結（0.7.0 build 31）

**維護交接**　iPhone 工具箱請從 `claude/toolbox-ios` 拉取最新版。分頁入口在 `Toolbox/ToolboxApp.swift`，藍牙、導航畫面與協定共用碼在 [apps/watch-link-ios](../watch-link-ios)。Watch7 端與獨立版在[橋接分支](https://github.com/chunyen627-afk/mobile-apps/tree/claude/watch7-bridge)；若修改藍牙訊息格式，請同步檢查兩端相容性。

整合程式提交為 `4a5e4b8`。iPhone 模擬器 328 項 XCTest 通過，iPad 模擬器與裝置版 IPA 封裝也通過。這版交付未簽署 IPA。[建置與測試紀錄](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46144782087)

用原本簽署工具箱的帳號與識別碼覆蓋更新。第一次點「手錶連結」才啟動藍牙；需要行程時才開放行事曆權限。從「手錶連結 → 導航」設定自己的 Google Navigation SDK 金鑰並開始導航，手錶透過原有橋接顯示下一個轉彎與距離。切換分頁時會保留連線與導航。若金鑰限制 iOS App，請填入工具箱簽署後的 Bundle ID。實際道路導航須用自己的金鑰及配對手錶驗證。

2026-11-28 實機紀錄：工具箱 0.7.0 與 Watch7 橋接 0.3.0 已完成首次天氣同步。當時手錶能收到 iPhone 的系統通知，也掃到同一支已配對手機廣播的工具箱 UUID，但已探索的 9 個 GATT 服務裡沒有工具箱。針對該手機更新手錶的服務快取後重新探索，取得 10 個服務，其中包含工具箱。手動同步後，手錶天氣與手機資料一致。此次使用診斷工具更新快取；當時 0.3.0 的「重新連線」在已連線狀態會直接返回；0.3.1 起已修正並在實機驗證。實際路線的轉彎、改道與背景導航仍待實測。

## 安裝與資料

- 沿用相簿的 Bundle ID `org.personal.lightbox.album`，版本接續相簿編號（目前發布版 **0.6.15 build 30**（2026-11-22 發布：[Release toolbox-0.6.15-build30](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.15-build30)、[run 44972493256](https://github.com/chunyen627-afk/mobile-apps/actions/runs/44972493256)，三個 job 都綠；commit `25a1176`；已備份 G:、手機 11/22 已裝）：桌面遙控 Codex 選項卡「略過」、新對話頁可選權限模式（桌面遙控 App 0.6.18 build 30＋小幫手 0.5.97）。上一版 **0.6.14 build 29**（2026-11-19 發布：[Release toolbox-0.6.14-build29](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.14-build29)、[run 44437900368](https://github.com/chunyen627-afk/mobile-apps/actions/runs/44437900368)，三個 job 都綠；commit `db368fc`；已備份 G:、手機尚未安裝）：桌面遙控建議下一句完整換行顯示（桌面遙控 App 0.6.17 build 29＋小幫手 0.5.85）。上一版 **0.6.13 build 28**（2026-11-18 發布、run 44287831973、手機 11/18 已裝）：桌面遙控顯示桌面版建議字＋Tab 鍵。再上一版 **0.6.12 build 27**（2026-11-15 晚發布：[Release toolbox-0.6.12-build27](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.12-build27)、[run 43699534462](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43699534462)，iPhone 約 50 分、iPad 約 70 分、release <1 分，第一輪三個 job 都綠；commit `0ab8f3f`；已備份 G:、手機尚未安裝）：桌面遙控首頁重設倒數加上日期（桌面遙控 App 0.6.15 build 27＋小幫手 0.5.76）。上一版 **0.6.11 build 26**（2026-11-15 發布：[Release toolbox-0.6.11-build26](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.11-build26)、[run 43622970594](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43622970594)，iPhone 約 50 分、iPad 約 70 分、release <1 分，第一輪三個 job 都綠；commit `c64183a`；已備份 G:、手機尚未安裝）：桌面遙控首頁同帳號用量讀數同一時刻內容變了也會更新（家用電腦的 Claude 重設倒數不再消失；桌面遙控 App 0.6.14 build 26＋小幫手 0.5.65）。上一版 **0.6.10 build 25**（2026-11-14 發布：[Release toolbox-0.6.10-build25](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.10-build25)、[run 43556708189](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43556708189)，commit `6192f60`，手機 11/15 已裝）：新對話頁也有照片、拍照、語音輸入。再上一版 **0.6.9 build 24**（2026-11-12 發布：[Release toolbox-0.6.9-build24](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.9-build24)、[run 43186524929](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43186524929)，iPhone 約 60 分、iPad 約 80 分、release <1 分，第一輪三個 job 都綠；commit `1e843a5`；已備份 G:、手機 11/13 已裝）：桌面遙控首頁每台電腦下多一行離每週額度重設還剩多久（「Claude 每週 64%・2 天 19 小時後重設」），首頁對話改成全部 App 合起來最新 6 則（桌面遙控 App 0.6.12 build 24＋小幫手 0.5.58–0.5.59）。上一版 **0.6.8 build 23**（2026-11-12 發布：[Release toolbox-0.6.8-build23](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.8-build23)、[run 43157966371](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43157966371)，commit `3546703`，手機沒裝過）：礦機分頁「今日」改成實際。再上一版 **0.6.7 build 22**（2026-11-11 發布：[Release toolbox-0.6.7-build22](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.7-build22)、[run 43015000714](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43015000714)，iPhone 46 分、iPad 66 分、release <1 分，三個 job 都綠；commit `1cb7e2b`；手機 11/12 00:10 已裝）：**修 BUG**——相簿用 VLC 播的影片（AVI、MKV 等）播完停在最後一格、不跳下一個也不重播，現在會接下一個、只有一部就從頭重播（模擬器已驗、實機未驗，見相簿 README 與下方測試紀錄）；另外桌面遙控「看鏡頭」頁多了**燈光監看**——電腦端小幫手 0.5.45 起盯著鏡頭畫面裡使用者圈的那扇門（上班日 08–18、每 30 秒看一次），鏡頭頁顯示那盞燈現在亮著／暗的與今天的開關時間（「今天：08:05 亮、12:01 暗」），亮燈推播 ntfy（小幫手 0.5.46 另可推 LINE）；長期紀錄只存電腦的 `light_log.csv`；鏡頭被碰歪會用門框圖案自己找回位置。使用者 11/11：「判斷這區域每天記錄亮白燈和關燈的時間 如果亮燈要通知我」「時間記錄在APP看畫面的那一頁看的到 另外需要長時間紀錄統計的資料存在電腦就好」。小幫手測試 192、桌面遙控單元測試 48（UI 43 不變）。上一版 **0.6.6 build 21**（2026-11-11 發布：[Release toolbox-0.6.6-build21](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.6-build21)、[run 42938130252](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42938130252)，iPhone 55 分、iPad 65 分、release <1 分，三個 job 第一次就綠；commit `af0a76d`）：桌面遙控的每台電腦多一個「區網位址」備用路線——手機和電腦在同一個 Wi-Fi 時不經 ZeroTier 直連（電腦端小幫手 0.5.44 開了 `lan` 會自動回報位址，App 存起來；讀狀態時兩個位址同時試、誰先回就用誰，電腦列顯示「連線正常（區網）」；離開那個 Wi-Fi 自動回 ZeroTier）。起因：手機換到公司 Wi-Fi 後連辦公室電腦一直逾時、連家裡正常，查到是 ZeroTier 在同一個 NAT 後面要好幾分鐘才找到直連路徑；使用者裁示「做備用位址」。小幫手測試 186、桌面遙控單元測試 47（UI 43 不變）。0.6.5 build 20（2026-11-10 發布：[Release toolbox-0.6.5-build20](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.5-build20)、[run 42794439380](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42794439380)（commit `e2926de`），已備份 G:；**手機已裝**（2026-11-10 19:40，看鏡頭與「清晰」開關在實機確認正常）；取代同日的 0.6.4 build 19 發布輪 run 42757106679）：桌面遙控的電腦頁多一列「看鏡頭」，電腦攝影機的即時畫面，只在那頁開著時鏡頭才開、離開幾秒就關；預設省流量（約 15 KB／張），右上角「清晰」開關才要大圖（使用者 11/10 要求；需要小幫手 0.5.42＋OpenCV，目前只有辦公室電腦有鏡頭）。上一版 0.6.3 build 18（2026-11-09 發布：[Release toolbox-0.6.3-build18](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.3-build18)、[run 42567927606](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42567927606)（commit `4599491`），已備份 G:；**手機已裝**（2026-11-09 使用者告知裝到最新版；剪貼簿新行為等功能在實機上還沒逐項確認）。第一次走「iPhone＋iPad 都綠才發布」的 `release` job：iPhone 46 分、iPad 79 分都綠後 release job 不到 1 分鐘就發了，IPA 49,082,874 bytes、SHA256 與公告一致。同輪前的合併 commit `a69ddf5` 帶著桌面遙控 README 的衝突標記、它的 run 被取消；只改 README 的修正 commit 不在 workflow 的 paths 內不會起 run，所以在這裡加一行說明重推）：剪貼簿清單的列只有複製鈕才複製，圖片點了放大（可從分享存到照片）、網址點了開瀏覽器（使用者 11/09 要求）。上一版 0.6.2 build 17（2026-11-09 發布：[Release toolbox-0.6.2-build17](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.2-build17)、[run 42511452483](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42511452483)，手機未裝、已備份 G:）：桌面遙控分頁首頁多一列「剪貼簿」——手機與兩台電腦互通的剪貼簿（電腦上複製的文字／圖片點一下到手機、手機的用「貼上」送到每台電腦；與 Claude／Codex 對話無關、不用額度；兩台電腦靠 Google 雲端硬碟的 `G:\我的雲端硬碟\剪貼簿` 資料夾互相同步，需要小幫手 0.5.40，兩台 2026-11-09 已更新）；桌面遙控 UI 測試 42 項、小幫手測試 178 項。上一版 0.6.1 build 16（2026-11-08 發布、手機未裝；電腦端小幫手另已更新到 0.5.39，App 不必重發：0.5.39 改 HTTP/1.1 keep-alive 讓手機沿用同一條連線、大圖先縮到長邊 1600 px 再給手機（AirPlay 時遙控卡住）；0.5.38 把 Codex 對話裡所有圖片（電腦上貼的、Codex 自己看的、MCP 工具截圖）都送到手機；0.5.37 拍照傳給 Codex 的訊息不再顯示 Codex 自己加的「Files mentioned by the user…My request:」模板、改顯示圖片與你打的字，見桌面遙控 README）：併入桌面遙控 0.6.5＋小幫手 0.5.36——Codex 對話可從手機切推理強度、新對話頁可先選模型與推理強度（使用者 2026-11-08 要求），見桌面遙控 README；0.6.0 build 15：加入溫濕度分頁，已發布（手機未裝）；0.5.4 build 14 已裝機；0.5.4 併入桌面遙控 0.6.4：對話上方的跳出視窗卡片預設收合成一行＋橫向按鈕列、下一步摘要預設一行、輸入列上方的卡片最多 240 點超過就捲（使用者 11/05 反映卡片把打字的地方擠掉），搭配小幫手 0.5.34（Codex 選項題可從手機答；管理員程式的視窗交提權夥伴代按、電腦上也能核准），見桌面遙控 README；0.5.3 讓相簿連不到 NAS 時（經 ZeroTier 逾時）自動再試，最多 5 次，見相簿 README；0.5.2 修正相簿連著 NAS 一段時間後點進資料夾就閃退（忽略 SIGPIPE、失敗時重連再試一次），見相簿 README；0.5 是桌面遙控加進來成為第三個分頁；0.5.1 在相簿的診斷紀錄加上記憶體用量、目前分頁與每 15 秒一次的心跳，追 11/01 四次在前景突然結束、又沒有 iOS 閃退報告的原因，見相簿 README；也併入桌面遙控 0.6.3：電腦頁的記憶體列、版本後面的更新提醒、從手機重啟換新版小幫手，搭配小幫手 0.5.31）。
- **手機上已經有工具箱**：新版直接覆蓋安裝在工具箱上，不要先刪；相簿與礦機的設定都會保留，不用重填。
- **第一次從相簿換成工具箱**：覆蓋安裝在相簿上，相簿的連線設定、密碼與已存清單都會保留，不要先刪除相簿。
- 主畫面名稱是「工具箱」。`Info.plist` 的 `CFBundleDisplayName` 是英文 `Toolbox`，因為 SideStore 拿它當 Apple App ID 名稱，不接受中文；中文名稱放在 `zh-Hant.lproj/InfoPlist.strings`。
- 礦機的設定（資料來源網址、控制密碼、收益與電費設定）**不會**從單獨的礦機 App 帶過來，第一次在工具箱裡要重新設定一次。設定好之後，就可以在 SideStore 停用單獨的礦機 App，空出名額。
- 桌面遙控的配對（電腦的位址、連線密碼、核准金鑰）同樣**不會**從單獨的桌面遙控 App 帶過來（Bundle ID 不同，Keychain 不共用）：第一次在工具箱的桌面遙控分頁按「＋」重新配對每台電腦，核准金鑰也要重新貼。**單獨的桌面遙控 App 先留著**，等工具箱版在手機上確認能用再停用。手機上存的對話快取也是各自一份。
- 各工具的 UserDefaults 與 Keychain 鍵各有前綴（相簿 `connection`／`Lightbox.SMB`、礦機 `sourceURL`／`org.personal.minerstatus.control`、桌面遙控 `deskremote.*`／`org.personal.deskremote.*`、溫濕度 `thermo.*`），不會互相覆蓋。
- 溫濕度分頁第一次是示範資料，到右上角齒輪填閘道網址（一行一個）。
- 產物是**未簽署 IPA**，大小約 50 MB（主要是相簿用的 VLC 播放器），要用自己的 Apple 帳號簽署後安裝。
- 權限說明（相機、麥克風、語音辨識、Face ID）是桌面遙控用的，第一次拍照、講話或核准提權時 iOS 才會問。

## 建置與測試

只能在 macOS 上建置（Windows 沒有 iOS 模擬器）。CI：`.github/workflows/toolbox-ios.yml`，在 `claude/toolbox-ios` 分支 push 時執行；相簿、礦機、桌面遙控或溫濕度的原始碼有改動時也會觸發。整個流程約 30 分鐘（桌面遙控的 42 項 UI 測試佔一半）。

```bash
cd apps/toolbox-ios
bash scripts/build.sh
```

`scripts/build.sh` 依序做這些事：

0. 桌面遙控電腦端小幫手的單元測試（純 Python，165 項，其中 3 項只在 Windows 跑、在 macOS 算跳過）；溫濕度閘道的單元測試（純 Python，38 項，不需要藍牙）
1. 產生相簿圖示，下載並核對固定版本的 VLC（存在 `apps/album-ios`）
2. `xcodegen generate`
3. 啟動桌面遙控的 4 個假小幫手（跟它自己的 `scripts/build.sh` 一樣：正常、有人在用電腦、Codex 收到系統匣、桌面有視窗跳出）與溫濕度的假閘道（`--fake`，固定讀數＋造出來的曲線），在 iPhone 模擬器上跑七組測試，每組都要剛好跑到預期數量且 0 失敗：

   | 測試組 | 項目數 | 內容 |
   | --- | --- | --- |
   | 相簿單元測試 | 52 | 相簿自己的測試，原封不動（0.5.1 加了記憶體讀數與心跳兩項；0.5.2 加了 SIGPIPE 與重連重試五項；0.5.3 加了等 NAS 回應的四項） |
   | 礦機單元測試 | 126 | 礦機核心自己的測試，原封不動 |
   | 桌面遙控單元測試 | 45 | 桌面遙控核心自己的測試，原封不動 |
   | 溫濕度單元測試 | 32 | 閘道網址、JSON 與紀錄解析（含每日最高最低、本地時區的日界、名稱房間與推播條件）、送名稱到閘道、時間與電量文字、舒適度、房間分組（手機優先、閘道備援）、°F、改名與隱藏、舊版設定仍可讀 |
   | 工具箱 UI 測試 | 7 | 四個分頁都在、切換後畫面保留、礦機詳情頁在分頁裡能開也能返回、重開 App 回到上次的工具；桌面遙控在分頁裡連到假小幫手、電腦頁與對話在分頁裡開、輸入列在分頁列上面不被擋、切到相簿再回來畫面還在；溫濕度示範資料的列表（房間分組、低電量提醒）、詳情頁舒適度與曲線（切週、濕度）、用改名對話框（預先填好目前名字）與列表左滑改名、選房間後列表多一個房間分組、設定切 °F 後列表跟著變；對假閘道與一個連不到的閘道：過期與錯誤顯示、曲線、詳情頁的閘道名稱與推播條件、隱藏、設定頁、改名送到閘道後重開 App（手機設定清空）名稱仍在 |
   | 相簿 UI 測試 | 6 | 相簿自己的測試，原封不動，在工具箱裡執行，順便確認底部分頁列沒有擋到相簿畫面 |
   | 桌面遙控 UI 測試 | 41 | 桌面遙控自己的測試，原封不動，在工具箱裡執行（`DESK_UI_TEST=1` 會從桌面遙控分頁開始） |

4. 封裝 Release，檢查五個內嵌框架（AMSMB2、MobileVLCKit、MinerStatusCore、DeskRemoteCore、ThermoCore）、Bundle ID、在地網路權限、桌面遙控的四個權限說明與 `deskremote://` 連結、手錶連結的背景藍牙與定位模式、沒有測試資料或小幫手檔案被包進去
5. 產出 `build/Toolbox-unsigned.ipa` 與 SHA256

截圖推到 `ci-screenshots-toolbox-ios` 分支（含桌面遙控自己那 70 多張，上限 10 MB），不必登入就能看。只有 commit 訊息帶 `[release-ipa]`（使用者同意發布後才加）時，才把 IPA 和閃退分析符號檔發布成公開 prerelease `toolbox-<版本>-build<N>`：iPhone job 把測過的 IPA 和符號檔交給另一個 `release` job（暫存 1 天），`release` job 要等 iPhone job 和 iPad job 都通過才發布（2026-11-09 起，使用者要求；之前發布步驟在 iPhone job 裡，0.6.2 build 17 就在 iPad 還有 2 項失敗時發出去了；2026-11-10 0.6.5 build 20 連續幾輪只被 iPad 上的計時偶發擋住，曾提議 iPad 只回報不擋，使用者裁示「維持兩邊都綠」，改以下面的重跑一次處理偶發）。

**偶發不重跑**（2026-11-10）：0.6.5 build 20 連續幾輪被計時偶發擋下後，曾加上「UI 測試失敗就把那幾項再跑一次、過了算過」（`51175d9`，只跑了一輪的前 8 分鐘就被取消），使用者裁示「不要，拿掉重跑」：失敗一次就是紅，根因照修，不放寬門檻。

**iPad**：workflow 的 `ipad` job 只在 commit 訊息帶 `[release-ipa]` 或 `[ipad]` 時跑，平常推送不跑，不拖慢 CI。它在 macos-26 runner 用最新的 Xcode 與最新 iPadOS 模擬器（iPad mini 最新機型；`SIM_MATCH=iPad mini` 讓 `build.sh` 挑 iPad）把整套 `build.sh` 再跑一次，和 iPhone job 同時進行；帶 `[release-ipa]` 時 iPad 沒全過就不發布。iPad 上多跑 `Tests/UI/IPadLayoutShots.swift` 的 5 項（四個分頁的主要子畫面，直向和橫向各一張，截圖名 `ipad-…`、寬 1000 px），所以工具箱 UI 測試在 iPad 是 12 項、在 iPhone 是 7 項（`build.sh` 在 iPhone 上用 `-skip-testing` 跳過）。礦機的開停按鈕要即時模式，`build.sh` 另外用 `python3 -m http.server` 提供礦機的 fixtures。截圖推到 `ci-screenshots-toolbox-ios-ipad`（上限 15 MB）。

## 驗證狀態

- [run 40330467762](https://github.com/chunyen627-afk/mobile-apps/actions/runs/40330467762)（`d2a63c9`，第一次建置）：編譯成功，171 項通過。工具箱 test01 在收尾關閉 App 時報 `Failed to terminate …:0`；它的檢查本身都通過，截圖顯示兩個分頁正常。收尾改成先看 App 狀態，提前結束就明確報出來
- [run 40332751139](https://github.com/chunyen627-afk/mobile-apps/actions/runs/40332751139)（`37f9db4`）：相簿單元 41、礦機單元 121、工具箱 UI 4、相簿 UI 6，全部 0 失敗；IPA 48,096,236 bytes。截圖已人工檢視：相簿頁下方的分頁列不擋畫面；礦機頁、礦機詳情頁在分頁裡正常，有返回鍵
- [run 40340299846](https://github.com/chunyen627-afk/mobile-apps/actions/runs/40340299846)（`31f2b12`，已合併礦機 0.6.1：重開後自動接回來源，並修正啟動時第一次讀取被取消、清單空白最多 30 秒）：相簿單元 41、礦機單元 121、工具箱 UI 4、相簿 UI 6，全部 0 失敗；IPA 48,097,981 bytes。截圖已人工檢視：重開後回到上次的礦機分頁
- [run 40548727208](https://github.com/chunyen627-afk/mobile-apps/actions/runs/40548727208)（`f122f5e`，0.4.1 build 7，已合併礦機 0.6.2：挖另一種幣的機器用它自己的幣價算收益、礦池認列算力依大小換單位）：相簿單元 41、礦機單元 123、工具箱 UI 4、相簿 UI 6，全部 0 失敗；IPA 48,102,374 bytes。截圖已人工檢視：礦機分頁的示範礦機 B 以 QTC 計價，分頁列不擋畫面
- [run 40623905139](https://github.com/chunyen627-afk/mobile-apps/actions/runs/40623905139)（`679128b`，0.4.2 build 8，已合併礦機 0.6.3：累計收益估算與約當 BTC）：相簿單元 41、礦機單元 125、工具箱 UI 4、相簿 UI 6，全部 0 失敗；IPA 48,120,525 bytes。截圖已人工檢視：礦機分頁正常、分頁列不擋畫面；累計區塊的內容在礦機 App 的 run 40623881960 截圖確認
- 發布：[run 40631339706](https://github.com/chunyen627-afk/mobile-apps/actions/runs/40631339706)（`7fa7c8a`，只多了上一行說明）重跑同樣四組測試，全部 0 失敗，發布公開 prerelease [toolbox-0.4.2-build8](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.4.2-build8)；IPA 48,120,525 bytes，SHA256 `1a94a5365783df14c9b84e0648d6e45ecaec96b5282d78e6c29009aa216ca8c7`
- 實機：使用者手機上已裝工具箱（較早的版本）；0.4.2 build 8 尚未確認安裝
- [run 41282168484](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41282168484)（`dc122bb`，0.5.0 build 10，第一次含桌面遙控分頁）：小幫手 140、相簿單元 41、礦機單元 126、桌面遙控單元 44、工具箱 UI 5、相簿 UI 6 全過；桌面遙控 UI 41 項裡 40 過、test39（超大訊息後落在最新）在分頁裡畫面空白沒救回來（單獨版同一份程式的 run 41281651314 有過，是偶發的空白畫面）。截圖已人工檢視：桌面遙控分頁的電腦清單、對話清單（分支線、按天分段）、對話頁都正常，輸入列在分頁列上方不被擋。空白救援已加強（`acce7a0`）再跑
- [run 41284785269](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41284785269)（`b187931`，0.5.0 build 10，含加強後的空白救援）：小幫手 140、相簿單元 41、礦機單元 126、桌面遙控單元 44、工具箱 UI 5、相簿 UI 6、桌面遙控 UI 41，全部 0 失敗；build.sh 33 分鐘；IPA 48,763,148 bytes，SHA256 `6ac2d6f9d7d442893d6c9c5707ca2097874d31b09b3d1edf4b39f9080c9fb7ca`（未上傳）。截圖已人工檢視：test39 的超大訊息後正確落在最新一則，工具箱三張桌面遙控截圖同上
- 發布：使用者 11/01 同意後，以同一份程式再加這一行說明推 `[release-ipa]`，由發布的 run 重跑六組測試並上傳 IPA（結果見下一行）
- 發布：[run 41293529419](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41293529419)（`4caf913`）六組測試加小幫手全部 0 失敗，發布公開 prerelease [toolbox-0.5.0-build10](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.5.0-build10)；IPA 48,763,148 bytes，SHA256 `cb71b85b7b2db4b263d2a179cfac79bcd67fef01934049fcdee90e04c175e658`。**尚未實機**：工具箱裡的桌面遙控要重新配對，單獨版先留著
- [run 41344142967](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41344142967)（`2a996f4`，0.5.1 build 11，診斷記錄加記憶體／分頁／心跳，併入桌面遙控 0.6.3 與小幫手 0.5.31）：小幫手 157、相簿單元 43、礦機單元 126、桌面遙控單元 45、工具箱 UI 5、相簿 UI 6、桌面遙控 UI 41，全部 0 失敗；IPA 48,787,217 bytes（未上傳）。截圖已人工檢視：桌面遙控分頁的記憶體列與重啟小幫手、版本後的更新提醒、從手機回覆防火牆視窗都正常，設定頁顯示 0.5.1 (build 11)
- 發布：使用者 11/02 同意後，以同一份程式再加這一行說明推 `[release-ipa]`，由發布的 run 重跑測試並上傳 IPA
- 0.5.2 build 12（`15aaed4`，相簿連著 NAS 一段時間後點進資料夾不再閃退）：使用者 11/02 要求直接發布最新版，所以沒有先跑一次不發布的 CI，由帶 `[release-ipa]` 的 run 跑完全部七組測試（相簿單元改成 48 項），全過才上傳 IPA；截圖在發布後、裝手機前人工檢視
- 發布：[run 41358807102](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41358807102)（`71d913f`）小幫手 157、相簿單元 48、礦機單元 126、桌面遙控單元 45、工具箱 UI 5、相簿 UI 6、桌面遙控 UI 41，全部 0 失敗，發布公開 prerelease [toolbox-0.5.2-build12](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.5.2-build12)；IPA 48,789,385 bytes，SHA256 `087b9545388944c0e9b6630070a1857702491d8ef8acfd064e102ced901f937c`。截圖已人工檢視：相簿分頁、診斷紀錄、桌面遙控電腦頁正常。0.5.1 build 11 也已發布（[run 41355453079](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41355453079)，[toolbox-0.5.1-build11](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.5.1-build11)），被 0.5.2 取代。11/02 實機：使用者確認閒置後點資料夾**不再閃退**，但斷線後很難再連上（作業逾時），由 0.5.3 處理
- [run 41422927208](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41422927208)（`7e52cc6`，0.5.3 build 13，相簿連不到 NAS 時最多試 5 次）：小幫手 157、相簿單元 52、礦機單元 126、桌面遙控單元 45、工具箱 UI 5、相簿 UI 6、桌面遙控 UI 41，全部 0 失敗；IPA 48,791,937 bytes（未上傳）。截圖已人工檢視：相簿分頁與播放準備頁正常。等 NAS 回應的按鈕文字在模擬器測不到（假資料不走網路），由單元測試涵蓋
- 發布：使用者 11/02 同意後，以同一份程式再加這一行說明推 `[release-ipa]`，由發布的 run 重跑測試並上傳 IPA
- 第一次發布 [run 41430257259](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41430257259)（`3658aa3`）沒有上傳：272 項過，3 項 UI 測試在等待時限內沒等到畫面（相簿兩項影片測試等進度列 8 秒、桌面遙控 test38 按鈕點擊判定），同一份程式在 run 41422927208 全過，runner 當時排隊壅塞，判定為偶發；只加這一行說明重推 `[release-ipa]`。第二次 [run 41437209560](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41437209560)（`bfae46f`）GitHub 沒分配到 macOS runner（The job was not acquired by Runner），測試沒跑，再推一次
- 發布：[run 41439342053](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41439342053)（`d19f74d`）小幫手 157、相簿單元 52、礦機單元 126、桌面遙控單元 45、工具箱 UI 5、相簿 UI 6、桌面遙控 UI 41，全部 0 失敗，發布公開 prerelease [toolbox-0.5.3-build13](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.5.3-build13)；IPA 48,791,937 bytes，SHA256 `425fd5441d6e412324e201ee6e4eed2a33a42d0d3417a34342e8823352ad5832`。**尚未實機**
- 發布：使用者 11/05 選「直接發布」，0.5.4 build 14（併入桌面遙控 0.6.4 與小幫手 0.5.34，Swift 改動沒在本機編譯過）直接推 `[release-ipa]`，由發布的 run 跑全部測試並上傳 IPA
- [run 41947313140](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41947313140)（`179e706`，0.5.4 build 14 第一次發布）：275 項裡 271 過，失敗 test40／test41（開示範對話超過 10 秒，排在 test39 塞進超大訊息之後）、test36（長按捲軸軌道沒翻頁，計時敏感）、相簿 testPausedPhotoPinchPanResetAndTapGestures（與這次改動無關）；test40／41 等待拉長到 30 秒後再發一次
- [run 41951628058](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41951628058)（`b812a35`，第二次）：同樣 4 項失敗、數字一模一樣（test36「位置 0.58 大小 0.33 內容 1143」、test40／41 等 30 秒仍載不出來、test38），不是偶發：輸入列上方的 `frame(maxHeight: 240)` 即使沒有卡片也撐滿 240 點，把對話區壓到剩三分之一。改成量卡片實際高度再限高後第三次發布
- 發布：[run 41954886215](https://github.com/chunyen627-afk/mobile-apps/actions/runs/41954886215)（`1f84d46`，第三次）小幫手 165、相簿單元 52、礦機單元 126、桌面遙控單元 45、工具箱 UI 5、相簿 UI 6、桌面遙控 UI 41，全部 0 失敗；prerelease [toolbox-0.5.4-build14](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.5.4-build14)，IPA 48,797,424 bytes，SHA256 `ca088d60b3bd619ba44493e3d404e6b67ee920f58fb49b983b0a031196dea630`。截圖已檢視：任務清單收成一行貼在輸入列上方、鍵盤升起時對話仍看得到；跳出視窗卡片展開／收合正常。**尚未實機**
- 0.6.0 build 15（溫濕度分頁）：[run 42170681674](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42170681674)（`2821c29`，第一次跑完）編譯通過，304 項過、5 項失敗：溫濕度 3 項是測試本身的問題（示範紀錄測試的時間在 1970 年附近、月往回推成負數；電量與舒適度標籤的無障礙文字被圖示名稱蓋掉；假閘道開久了「40 分鐘前」變 47 分鐘），另外桌面遙控 test38／test39 偶發（沒改到桌面遙控）。截圖看到列表第二行時間與電量被擠成直排，改成舒適度一行、時間與電量一行不換行
- [run 42174825284](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42174825284)（`346b7bc`）小幫手 165、溫濕度閘道 38、相簿單元 52、礦機單元 126、桌面遙控單元 45、溫濕度單元 32、工具箱 UI 7、相簿 UI 6、桌面遙控 UI 41，全部 0 失敗；IPA 49,002,998 bytes（未上傳）。溫濕度 12 張截圖已逐張檢視：房間分組、舒適度、低電量提醒、日曲線與週每日高低長條、改名對話框、房間選擇、°F、兩個閘道（一個連不到）、隱藏、設定頁、改名存到閘道後重開 App 仍在。小瑕疵：詳情頁溫濕度那列的分隔線只畫半條
- 發布第一次：[run 42187212800](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42187212800)（`9fe2165`）308 項過，只有桌面遙控 test38 失敗：等更新說明文字時去問它「點得到嗎」，剛好文字在換，XCTest 直接判失敗（activation point invalid）；之前也失敗過，不是偶發。讀文字只要列表建出來就好，改成捲到存在為止、不問點不點得到（先在桌面遙控分支 `0b39577` 提交再合併）後再發一次
- 發布第二次：[run 42191989395](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42191989395)（`7d28a8e`）test38 已過；308 項過，只有相簿 testAVIPlaybackSeekPauseAndReopen 失敗：點畫面中央後 2 秒內控制列沒出現（CI 機器忙時點擊的延遲回呼更晚或點擊遺失）。改成等 5 秒，還沒出現就再點一次後第三次發布
- 發布：[run 42197523584](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42197523584)（`39f8533`，第三次）小幫手 165、溫濕度閘道 38、相簿單元 52、礦機單元 126、桌面遙控單元 45、溫濕度單元 32、工具箱 UI 7、相簿 UI 6、桌面遙控 UI 41，全部 0 失敗；prerelease [toolbox-0.6.0-build15](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.0-build15)，IPA 49,002,998 bytes，SHA256 `d1adb608d4f2a85c2f64bc1557fc36b0836385c64acfa78fdd103b53cbd12066`。**尚未實機**
- 0.6.1 build 16 發布：[run 42437904349](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42437904349)（`76be659`，第一次就過）小幫手 169、溫濕度閘道 38、相簿單元 52、礦機單元 126、桌面遙控單元 45、溫濕度單元 32、工具箱 UI 7、相簿 UI 6、桌面遙控 UI 41，全部 0 失敗；prerelease [toolbox-0.6.1-build16](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.1-build16)，IPA 49,009,096 bytes，SHA256 `59bbe4359ea5f2c6b70fb1cb7fa966b28ee970587735c71875c8ccb67c3c8366`（下載後核對一致）。截圖已檢視：新對話頁有「模型」「推理強度」兩列、推理強度選單列出照目前的／低／中／高／超高。**尚未實機**（新對話帶模型／強度在真電腦上還沒試）
- iPad 檢查（2026-11-08，未發布、未實機；版本仍 0.6.1 build 16）：在 macos-26 的 Xcode 26.6、iPadOS 26.5 模擬器 iPad mini (A17 Pro)（744×1133 點、1488×2266 像素，8.3 吋；使用者說的 iPad mini 8 約 8.5 吋，模擬器還沒有）跑整套測試加 `IPadLayoutShots`。修正前發現：礦機直向右邊空白要自己選機器、側欄窄、開停確認框不指著按鈕、橫向機器清單要捲；各清單在橫向拉滿整個寬度；溫濕度詳情橫向要捲才看得到高低溫；桌面遙控打字時跳出視窗卡片佔掉大半對話區
- iPad 修正驗證：[run 42448887783](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42448887783)（`4ba9cec`）iPad 版面截圖 5 項全過，修前修後逐張對照過（礦機預設第一台、橫向不用捲、確認框指著按鈕；清單橫向約 720 點置中；溫濕度橫向曲線變矮、高低溫看得到；打字時卡片一行）。iPad 上失敗的測試都是測試本身：iPad 的確認框與對話框把按鈕列兩次（改取第一個）、iPadOS 18 起分頁不在 `tabBars`（改用按鈕找）、版面截圖讓礦機留在即時模式（工具箱測試加 `-resumeLive NO`）、XCTest 的雙指放大在 iPad 模擬器結束在 100%（模擬器限定的記錄證實 App 沒有重設縮放，測試改成換兩種手勢再試）。[run 42452250252](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42452250252)（`71a49e6`）iPhone 全部 0 失敗；[run 42459465153](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42459465153)（`47820a5`）iPad 的雙指放大已過，兩邊各剩 2 項之前跑過的計時偶發（iPad 溫濕度隱藏開關點擊、桌面遙控 test14；iPhone 桌面遙控 test27、相簿 AVI），開關改成沒切到再點一次。[run 42463296836](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42463296836)（`d8a9f39`）開關已過，iPhone 308 過、iPad 312 過，各剩桌面遙控的計時偶發（iPhone test38；iPad test21、test37），也都在之前的 run 過過。結論：iPad 版面已修正並在模擬器確認；整套測試在 iPhone 曾全部通過（run 42452250252），在 iPad 每一項都至少通過過一次，但還沒有一輪全綠
- 偶發測試修根因（2026-11-08，使用者：「先修到全綠」）：分析五輪失敗後，多數是測試點在還在動的畫面上——甩動後清單還在滑，點下去只讓它停下；iPad 表單剛滑進來還不收點擊；對話列在資料陸續到時還會往下移；播放畫面的控制列 4 秒自動收起，而 XCUITest 點按前重新找按鈕在忙碌的模擬器上超過 4 秒。改法：桌面遙控捲動改成不甩動的拖曳、等元素停住才點、模型面板用位置判斷不再問捲出去的列能不能點（test14／21／27／38）；快速模式開關點了沒開始才再點一次（test37）；溫濕度隱藏開關等清單停住才點；相簿播放控制列先記下按鈕位置再點，若控制列已收起（點到畫面只會叫出控制列）就再叫出來點（AVI）。另修一個 App 的真問題：電腦頁回答 Claude「仍在處理中」時若更新追蹤還沒結束，說明文字會停在舊提示（桌面遙控 `653ebe7`）。三組 UI 測試失敗時都保留當下畫面（截圖分支 `fail-L行號`）。run 42490517389（`268f308`）：iPhone 308/309、iPad 313/314，各剩一項且都是新原因——iPhone test38 的「取消」在導覽列下面（fail-L862 截圖），測試判斷「在畫面上」改成扣掉導覽列與分頁列；iPad test07 假閘道讀數在所有 UI 測試開始前就是 40 分鐘前，iPad 那輪跑到這項已超過一小時、顯示「1 小時前」，測試改成「分鐘前或小時前、不是剛剛」。run 42506489990（`d33c1e9`，含 0.6.2 build 17 共用剪貼簿）：iPad 全綠；iPhone 309/310，只剩 test38 第二次問 Claude 時卡片在已捲走的頁頂、清單沒建那列（fail-L872），改成邊捲邊找。run 42511452483（`5b1c747`，發布輪）：iPhone 全綠；iPad 剩 test38（重建中的說明列先問在不在再讀文字，改成一次取快照）與相簿 AVI（固定 17–24 秒的視窗，忙碌時控制列晚出現、影片正確地已到 29 秒；改成跟按「繼續」後實際經過的秒數比）。發布其實已在這輪完成：發布步驟在 iPhone 工作裡、iPad 工作不擋，iPhone 全綠（小幫手 178、溫濕度閘道 38、相簿單元 52、礦機單元 126、桌面遙控單元 45、溫濕度單元 32、工具箱 UI 7、相簿 UI 6、桌面遙控 UI 42；IPA 49,075,415 bytes）就發了 0.6.2 build 17。兩項測試修法（`6fd57bc`，只改測試與 README）：run 42517754270 iPhone 122 張截圖、iPad 167 張，0 失敗。已發布的 IPA 與這輪全綠的 App 程式碼相同。
- 0.6.3 build 18 發布：[run 42567927606](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42567927606)（`4599491`，剪貼簿列只有複製鈕才複製、圖片放大、網址開瀏覽器）第一次由 `release` job 發布：iPhone job 46 分全綠、iPad job 79 分全綠、release job 下載 artifact 核對 SHA256 後建 [Release toolbox-0.6.3-build18](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.3-build18)（IPA 49,082,874 bytes，a36f48b8…5788d；符號檔 150,964,908 bytes）。桌面遙控 UI test42 改成點圖片列確認看圖頁開啟、按複製鈕確認勾勾，iPhone＋iPad 都過。同一程式碼的前一輪 run 42567010034（`a69ddf5`）被這輪取消。
- 0.6.10 build 25（新對話照片與語音）發布輪（2026-11-14，使用者：「手機開新對話也要加上傳照片和語音那些功能」、驗證輪全綠後「發布」）：內容同下一條驗證輪（桌面遙控 App 0.6.13 build 25＋小幫手 0.5.60），工具箱只改版本號。**已發布**：run 43556708189（commit 6192f60）第一輪三個 job 都綠（iPhone 約 70 分、iPad 約 75 分），Release `toolbox-0.6.10-build25`，IPA 已備份 G:（0.6.9 已刪），手機尚未安裝。
- 小幫手 0.5.61–0.5.62 合併（2026-11-14 下午，App 不變、仍 0.6.10 build 25，只跑驗證輪 `[ipad]`）：家裡 Codex 收 3 張照片後文字沒進輸入框；手機「重試」因 clientMsgId 去重複拿回舊的失敗、什麼都沒跑。0.5.61 貼完照片把焦點拉回輸入框、空的就再貼一次；0.5.62 上次失敗就重新執行、被擋的請求寫進 log。兩台已部署；2026-11-15 00:42 手機裝 0.6.10 後實機：1 張照片＋文字送進辦公室 Claude 既有對話成功，Codex 多張照片仍待驗。驗證輪 run 43563469463（bcfe114）：iPhone 綠（含小幫手 203 項）；iPad 紅在兩個跟這次無關的 UI 測試計時——test14BusyPCAsksBeforeSending「PC state did not load」（等狀態 10 秒）與 test1bAlbumVideo「album-video did not appear」，App 程式跟一小時前全綠的 0.6.10 發布輪相同；使用者「放寬重跑」：兩處等待放寬到 30 秒（desk d92c68f＋IPadLayoutShots），重跑 run 43569512268 iPhone、iPad 都綠（release 照規則略過）。
- 小幫手 0.5.63 合併（2026-11-14 晚，App 不變、仍 0.6.10 build 25）：家裡開著全螢幕遊戲時桌面版切不到前面、送出 9 次都失敗；依使用者裁示改為一律強制把桌面版拉到最上層（最後手段縮小擋住的視窗，送完還原並切回），失敗時附上實際蓋住桌面版的程式。EXPECTED_DESK_HELPER_TESTS 204；兩台已部署；遊戲開著時的實機送出尚未驗證；CI run 43591373032 iPhone 綠（iPad、release 照規則略過）。
- 小幫手 0.5.64 合併（2026-11-14 晚，App 不變）：實測遊戲開著時送出成功但桌面版沒切回遊戲；改為動作開始前記下前面的視窗、做完切回（打開對話除外）。EXPECTED_DESK_HELPER_TESTS 205；兩台已部署；23:06 實機驗證（遊戲開著代送：attach 切到前面、送完回到遊戲，使用者確認）；CI run 43602833874 iPhone 綠（iPad、release 照規則略過）。
- 小幫手 0.5.65 合併（2026-11-15 凌晨，App 不變、仍 0.6.10 build 25）：①家裡 Moonlight 全螢幕蓋住 Claude 視窗，UI Automation 讀不到頁面，手機傳照片誤報「有同名的對話」；改為讀不到頁面先把桌面版強制拉到最上層。實機：家裡 Claude 1 張照片＋文字、家裡 Codex 3 張照片＋文字都成功，送完切回 Moonlight。②Claude 用量卡一天內改寫「於 上午11:00 重設」，首頁 Claude 倒數不見；改為不帶星期取下一個該時刻，辦公室實測已有重設時間。EXPECTED_DESK_HELPER_TESTS 206。驗證輪 run 43618319453：iPhone 紅在相簿 testAVIPlaybackSeekPauseAndReopen（控制列 8 秒未收起，與本次無關），iPad 未跑。
- 0.6.15 build 30 發布輪（2026-11-22 凌晨，使用者：「發布」；`[release-ipa] [ipad]`，iPhone、iPad 都綠才發布）：桌面遙控 App 0.6.18 build 30——Codex 的選項卡在「送出選擇」旁多一個「略過」，按下由小幫手在電腦上按 Codex 卡片自己的「略過」、卡片消失才算成功（使用者：「如果不選的話應該也要提供一個略過的選項」）；卡片標題依 App 顯示「Codex 在等你選擇」。合併小幫手 0.5.86–0.5.95（電腦端、兩台已部署）：Codex 電腦操作允許詢問、模型清單、舊卡不顯示、剪貼簿 PNG、電腦上取消的卡手機也移除、結束沒密碼的螢幕保護程式再切到前面、略過，細節見桌面遙控 README。EXPECTED_DESK_HELPER_TESTS 220→229；驗證輪 run 44933223540 iPhone 綠。略過尚未在實機按過。第一輪 run 44969026438 跑到一半，使用者選「取消重發一起含」：再併小幫手 0.5.96–0.5.97——Claude 瀏覽器逐站核准卡手機按「允許」改成真的點、認得「不詢問」模式按鈕與改名的「規劃」、**新對話頁可先選權限模式**（使用者：「在新對話裡面也要讓我可以選擇權限略過」），版本號不變重發。 **已發布**：[run 44972493256](https://github.com/chunyen627-afk/mobile-apps/actions/runs/44972493256)（commit `25a1176`）三個 job 都綠，[Release toolbox-0.6.15-build30](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.15-build30)，IPA 49,159,280 bytes、SHA256 與公告一致，已備份 G:（0.6.14 已刪）；手機 11/22 已安裝。發布後再併小幫手 0.5.98（Codex 推理強度選單沒關時先關再換模型，電腦端、App 不受影響）。
- 0.6.14 build 29 發布輪（2026-11-18 晚，使用者：「發布」；`[release-ipa] [ipad]`，iPhone、iPad 都綠才發布）：桌面遙控 App 0.6.17 build 29——建議字完整顯示：原本放在輸入框 placeholder 只有一行、長句被截成「…」（使用者：「需要可以看到完整的建議文字」），改成空輸入框後面墊灰字、自動換行最多 6 行（桌面遙控分支 e5d7527，CI run 44307540707 綠）。合併小幫手 0.5.85（電腦端、兩台已部署）：Codex 的建議下一句也傳到手機（OCR 讀輸入框、排除 Codex 平常的提示字），細節見桌面遙控 README。EXPECTED_DESK_HELPER_TESTS 219→220。第一輪 run 44319237149：iPhone 綠、iPad 的 test26 在聊天頁後面問清單「在不在」逾時（Failed to get matching snapshots，跟本次改動無關、該測試上一輪也要 222 秒），改成用一次快照看、逾時只算沒看到（桌面遙控 9b348e7），再發一輪。第二輪 run 44334366579：iPad job 等不到 runner 被取消（not acquired by Runner）。第三輪先用空提交重發，但這個 workflow 只看 `apps/toolbox-ios/**` 等路徑，空提交不會觸發（11/19 上午才發現沒開跑），改成連同這段說明一起提交再發。**已發布**：[run 44437900368](https://github.com/chunyen627-afk/mobile-apps/actions/runs/44437900368)（iPhone、iPad、release 三個 job 都綠）、[Release toolbox-0.6.14-build29](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.14-build29)，IPA 與符號檔已備份（SHA256 與 Release 一致），手機尚未安裝。
- 0.6.13 build 28 發布輪（2026-11-18 下午，使用者：「發布」；`[release-ipa] [ipad]`，iPhone、iPad 都綠才發布）：桌面遙控 App 0.6.16 build 28——對話輸入框空著時以灰字顯示 Claude 桌面版的建議下一句，旁邊「Tab」鍵把它填進輸入框（使用者：「app也能有提示文。並能選類似tap鍵接受送出嗎」；桌面遙控分支 CI run 44229932515 綠）。合併小幫手 0.5.77–0.5.84（電腦端、兩台已部署）：上週 Claude 讀數不再蓋過新的、回覆裡 Markdown 本機圖片送手機、自動修只在手機送不出文字時立刻跑其他改台灣 03:00、建議字用 OCR 讀、燈光重啟期間變化與監看中斷補報，細節見桌面遙控 README。EXPECTED_DESK_TESTS 48→49、EXPECTED_DESK_HELPER_TESTS 213→219。**已發布**：run 44287831973 第一輪三個 job 都綠（iPhone 約 50 分、iPad 約 74 分），Release `toolbox-0.6.13-build28`，IPA 與符號檔已備份，0.6.12 已刪；手機尚未安裝，Tab 鍵未經實機驗證。
- 0.6.12 build 27 發布輪（2026-11-15 晚，使用者：「發布 0.6.12」）：內容同上面的驗證輪（首頁倒數加日期，桌面遙控 App 0.6.15 build 27）加上小幫手 0.5.76（電腦端，App 不受影響）。`[release-ipa] [ipad]`，iPhone、iPad 都綠才發布。**已發布**：[run 43699534462](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43699534462)（commit `0ab8f3f`）第一輪三個 job 都綠（iPhone 約 50 分、iPad 約 70 分、release <1 分），[Release toolbox-0.6.12-build27](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.12-build27)，IPA 49,148,829 bytes、SHA256 與公告一致，已備份 G:（0.6.11 已刪）；手機尚未安裝，倒數日期只在模擬器與單元測試驗過。
- 小幫手 0.5.71–0.5.76 合併（2026-11-15 傍晚，App 不變、仍 0.6.12 build 27，`[skip ci]`，桌面遙控分支 CI 驗小幫手測試）：**每週自檢＋無人值守自動修＋傳訊失敗自動重送**（使用者：「認不到你就自動幫我修」「發送失敗也啟動自動修」），細節與兩次實機自動修紀錄見桌面遙控 README。EXPECTED_DESK_HELPER_TESTS 209→213。
- 0.6.12 build 27 驗證輪（2026-11-15 傍晚，驗證輪 [run 43692345765](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43692345765) iPhone、iPad 都綠；使用者「先不要」，**未發布**，`[ipad]`）：桌面遙控 App 0.6.15 build 27——首頁倒數加上實際日期「Claude 每週 0%・11/22（日）11:00 重設・剩 6 天 19 小時」（使用者：「加上日期」）；小幫手 0.5.67–0.5.70（家裡 Codex 26.1111 新介面：模型選單、5 格推理強度、新對話偵測；所有動作都會先拉上被蓋住的視窗；用量按鈕的舊讀數不再蓋掉新一期；小幫手自己貼上的內容不發布到共用剪貼簿）。兩台已部署並實機逐項測過，細節見桌面遙控 README。EXPECTED_DESK_HELPER_TESTS 206→209。
- 小幫手 0.5.66 合併（2026-11-15 下午，App 不變、仍 0.6.11 build 26；`[skip ci]` 合併，桌面遙控分支 CI 驗小幫手測試，交給下一輪一起驗）：手機開新對話附照片＋文字被回「內容太大」——新對話的 `POST /v1/<app>/sessions` 仍是 64 KB 上限，改成跟送訊息一樣 40 MB。測試數不變（206）。兩台已部署、300 KB 請求兩台都不再回 413；手機實際開新對話附圖待確認。
- 0.6.11 build 26 發布輪（2026-11-15，使用者「等 CI 後發布」）：桌面遙控 App 0.6.14 build 26＋小幫手 0.5.65。手機記住的同帳號用量，同一台電腦同一時刻的讀數內容變了也會更新（家用電腦借用辦公室舊讀數、Claude 倒數不出現）。iPhone、iPad 都綠才發布。**已發布**：[run 43622970594](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43622970594)（commit `c64183a`）第一輪三個 job 都綠（iPhone 約 50 分、iPad 約 70 分、release <1 分），[Release toolbox-0.6.11-build26](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.11-build26)，IPA 49,146,451 bytes、SHA256 與公告一致，已備份 G:（0.6.10 已刪）；手機尚未安裝，UsageBook 修正只在模擬器與單元測試驗過。
- 新對話照片與語音合併（2026-11-14，使用者：「手機開新對話也要加上傳照片和語音那些功能」；**未發布**、工具箱版本不變，只跑驗證輪 `[ipad]`）：桌面遙控 App 0.6.13 build 25 的新對話頁放進對話頁那條輸入列（照片、拍照、語音），仍按右上「送出」；小幫手 0.5.60 開新對話也收照片（能力 `new-photos`，兩台 11/14 已部署）。小幫手測試 201→202。桌面遙控分支 run 43545488294 已綠（前一輪 43541404375 紅在 test15：示範模式的 Codex 照片沒帶圖檔資料，已補）。驗證輪 run 43549320072（merge 87fc471）第一輪全綠：iPhone、iPad 都過，release 依規則跳過；小幫手 0.5.60 已部署兩台。
- 0.6.9 build 24（首頁重設倒數）發布輪（2026-11-12，使用者：「首頁可以的話也順便提醒離 reset 還剩幾天幾小時」「綠了就發布」）：桌面遙控 App 0.6.12 build 24——首頁每台電腦下多一行「Claude 每週 64%・2 天 19 小時後重設」（每個 App 一行，取每週那格）；小幫手 0.5.58 首頁只留全部 App 合起來最新 6 則對話（不再各 3 則）、0.5.59 把 Claude 的「週日上午11:00 重設」換算成時刻。desk UI test35 跟著改（舊版預期首頁一定有 Codex 對話）。`[release-ipa] [ipad]`，取代 0.5.57 驗證輪 run 43179197439。**已發布**：[run 43186524929](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43186524929) 第一輪三個 job 都綠（iPhone 約 60 分、iPad 約 80 分），IPA 49,143,685 bytes、SHA256 與公告一致，已備份 G:（0.6.8 的 IPA 已刪）；手機 11/13 已裝。
- 小幫手 0.5.49–0.5.52 合併（2026-11-12，App 程式不變、仍 0.6.8 build 23，**未發布**；只跑驗證輪 `[ipad]`）：0.5.49 燈光監看開鏡頭後等曝光穩定再量、當天第一次判定要兩次一致（08:00 泛白幀誤報）；0.5.50 每次取樣都記 `light_samples.csv`（關門後亮燈讀數 158→104）；0.5.51 小幫手重啟時狀態沒變不再推「啟動時已亮」；0.5.52 LINE 的圖改由 office 經 Cloudflare 快速隧道自己供圖（電腦版 LINE 看不到 ntfy 附件）。小幫手測試 192→198，`EXPECTED_DESK_HELPER_TESTS` 同步改（驗證輪 run 43140723705 被同程式碼的發布輪取代）。同日再合併 0.5.53–0.5.56（圖改放 GitHub `pictures` 分支給公司電腦的 LINE 看、LINE 多人 multicast、多組官方帳號各用各的額度、私人通知只給本人那組；測試 198→200，`[skip ci]` 合併，交給下一個發布輪一起驗）。發布後再合併 0.5.57（鏡頭畫面左下角印日期時間；測試 200→201），只跑驗證輪 `[ipad]`，結果待補。
- 0.6.8 build 23（礦機「今日」改成實際，**已發布**）：使用者 11/12：「筆電我只挖離峰那幾個小時今日收益數據的電費對嗎」「好，改成實際」。礦機分頁的「今日」區塊改用電腦端新的 `today` 紀錄（每台每小時實際挖的秒數與顯卡瓦時、估算收益），電費照每個小時的電價算，已關機的筆電也算進去；見礦機 README 與 docs/STATUS.md。礦機單元測試 126→129、UI 數量不變（test12 多兩個檢查）。第一輪 [43120151101](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43120151101) 不算數：iPhone job 因 GitHub macOS runner 容量不足沒被排到（取消），iPad 319/322 過、礦機全過，失敗的 3 項都是桌面遙控等待逾時（test31 UI query、test40 主執行緒忙 30 秒、test43），同時段 desk 分支 run 43125467191 的 test43 是過的，判定 runner 過載偶發。第二輪 [run 43132224880](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43132224880)（`c8b3fd1`，只改 README）：**iPhone 與 iPad 同一輪全部通過**（截圖 127／172 張；礦機單元 129、小幫手 192、相簿單元 52、桌面遙控單元 48、溫濕度單元 32、溫濕度閘道 38、桌面遙控 UI 43、相簿 UI 6、工具箱 UI 7（iPad 12）都 0 失敗）。這輪沒帶 `[release-ipa]`，未發布；礦機「今日」只在模擬器驗過，實機未驗。使用者 11/12：「發布」——發布輪（含上一段小幫手 0.5.49–0.5.52，取代合併的驗證輪 run 43140723705）帶 `[release-ipa] [ipad]`，iPhone 與 iPad 都全綠才發布。第一次發布輪 [run 43141038790](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43141038790)（`c6f345b`）沒發：iPhone 全綠，iPad 碰到 runner 極慢（工具箱 test4Thermo 一項 1509 秒），130 分鐘 job 上限到了被中止，相簿 AVI 也因慢而在 time=28 失敗，release 跳過。第二次發布輪 [run 43157966371](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43157966371)（`3546703`，在小幫手 0.5.53–0.5.56 合併 `83ebe56` 之上）：iPhone 48 分、iPad 66 分都全綠，release job 不到 1 分鐘發出 [Release toolbox-0.6.8-build23](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.8-build23)，IPA 49,141,460 bytes、SHA256 `69e73077…` 與公告一致、已備份。
- 0.6.7 build 22（燈光監看）發布輪：[run 42962872164](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42962872164)（Swift 編譯過，iPhone 313 過 1 失敗、iPad 317 過 2 失敗）：desk UI test43 找不到 `camera-light`——identifier 放在 SwiftUI `Label` 上會落到它的圖示（找到的是 label 為符號名的 Image），改放在文字上；iPad 另有 `test1bAlbumVideo` 舊的計時偶發（只改 App 的 identifier、沒改測試）。前一個 commit 9c866e1 的 run 42962747893 是 merge 沒合進去（git merge 缺 identity 靜默失敗）就推了，已取消。第二輪 [run 42970581456](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42970581456)：iPhone 313 過、iPad 318 過，鏡頭頁 test43 已過，兩邊都只剩相簿 `testAVIPlaybackSeekPauseAndReopen`（舊的影片計時偶發：iPhone 找不到「暫停」、iPad 暫停 10 秒後沒維持）紅，release 跳過。沒有再推第三輪（使用者裁示不急）。
- 相簿 `testAVIPlaybackSeekPauseAndReopen` 修根因（2026-11-11，使用者：「要，修根因」；測試＋模擬器限定的除錯資訊，並修了一個 App 問題，見本段最後）：失敗兩次的「拖到 0:15」截圖，影片畫面其實都停在最後一格（燒錄時碼 29.833、第 179 格；通過的輪次是 14–17 秒），測試片長 30 秒，原本先繼續播放、等控制列收起、截圖才暫停拖動，忙碌的 runner 上這段就把影片播完了，拖動後顯示「0:15」但畫面與播放都停在結尾（run 42511452483 的「29 秒」、run 42970581456 iPad 的「停在 15 秒、10 秒後沒前進」都是這個）。改法：一開始就暫停再拖到中間，播放中的版面檢查移到拖動之後；繼續後的位置改讀播放器的除錯列（模擬器 UI 測試限定、新增 `time=` 與 VLC 狀態，不會跟著控制列收起），不用再叫出控制列；iPhone 的「暫停」找不到是先問存在再讀位置、中間控制列收起，改成一次取快照。另加一段檢查：拖到接近結尾後繼續，單一影片要從頭重播、不能停在最後一格。[run 42996973051](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42996973051)（`022379b`）：拖動與繼續兩段在 iPhone 與 iPad 都過了，只剩新檢查失敗——除錯列「time=30 vlc=0@30」：VLCKit 在片尾回報的是「已停止」（0）不是「播完」，App 只認「播完」，所以 VLC 播的影片（AVI 等）播完會停在最後一格、不跳下一個，**這是 App 的真問題**。修正：顯示過畫面後、不是 App 自己停的「已停止」也當成播完，且播完後繼續監看（暫停在結尾時按繼續才往下走）；見相簿 README。[run 43004013825](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43004013825)（`515f5c3`）：**iPhone 全部通過**（含片尾從頭重播，App 修正生效）；iPad 318 過，只剩新檢查的前半——滑桿拖到 0.9 在 iPad 只要求了 19 秒（除錯列 time=19），不是 App 問題。改成不拖滑桿、讓影片自己播到片尾，看到 20 秒以上之後回到 10 秒內就算從頭重播（最多等 45 秒）。使用者 11/11：「如果是修復BUG的版本 我就會安裝」「全綠就發布」——驗證輪改成直接帶 `[release-ipa] [ipad]`（`5cc04d9` 的 run 被取代），iPhone 與 iPad 都全綠才發布 0.6.7 build 22。[run 43015000714](https://github.com/chunyen627-afk/mobile-apps/actions/runs/43015000714)（`1cb7e2b`）：**iPhone 與 iPad 同一輪全部通過**（截圖頁各 127／172 張、沒有失敗），影片自己播到片尾後兩台都回到片頭（截圖時碼 iPhone 1.167、iPad 1.500 秒），release job 發布 0.6.7 build 22。片尾重播只在模擬器驗過，實機未驗。
- 0.6.6 build 21（區網備用位址）發布輪：第一次發（`[release-ipa] [ipad]`）就三個 job 都綠——[run 42938130252](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42938130252)：build 55 分、ipad 65 分、release <1 分，發布 [Release toolbox-0.6.6-build21](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.6-build21)（IPA 49,098,030 bytes，SHA256 與下載後核對一致）。手機 11/11 12:20 已裝（SideStore 要在 Wi-Fi 下才裝得了，4G 會報 No wifi interface satisfied）；公司 Wi-Fi 實機：辦公室電腦 `netstat` 看到手機的連線都接在區網位址，區網備用位址實機通過。
- 0.6.5 build 20（看鏡頭＋省流量）發布輪：前三次 [run 42757106679](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42757106679)、[run 42757792675](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42757792675)、[run 42758310387](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42758310387) 都在 60–75 秒內紅在「Helper tests」：兩邊的 build.sh 釘死小幫手測試數 178、桌面遙控 UI 測試 42，而鏡頭把它們加到 184／43（以後加減測試要同時改 toolbox 與 desk-remote 的 build.sh）。第四次 [run 42758950390](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42758950390)（`d544a2a`）跑完整輪：新的 test43（看鏡頭、切清晰）在 iPhone 與 iPad 都過，假小幫手記錄「camera opened／closed after 28 frames in 5 s」；敗在三項舊測試的計時——iPhone test38（更新鈕在畫面上也點了、5 秒內沒出確認框，fail-L846）、iPhone test39（超大訊息後沒落在最新，App 自己的 3 秒補捲在忙碌的模擬器上不夠，fail-L929，之前也偶發、iPad 這輪有過）、iPad test26（點開對話列的面板後立刻找面板的清單，面板還在滑入、兩種清單都還不在，問表格的位置直接判失敗）。改測試：test38 沒出確認框就再點一次更新鈕；面板清單先等到出現再找列、問位置前先確認清單存在；test39 不改（是 App 在慢機器上的行為）後再發一次。第五次 [run 42766832721](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42766832721)（`d4a44f5`）：iPhone 61 分全綠（桌面遙控 UI 43 全過、含 test38／39）；iPad 的桌面遙控 UI 43 全過（test26 已過），只剩工具箱 iPad 版面截圖 test1Album 在 App 剛啟動的第一個查詢就「Timed out while evaluating UI query」（跑了 60 分鐘、接在桌面遙控 28 分鐘的測試後面，機器忙），上一輪同一測試 67 秒過。release job 要兩邊都綠所以沒發；相簿版面測試改成啟動後等 App 到前景再靜置 3 秒才問第一個元素後再發一次。第六次 [run 42775101678](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42775101678)（`ff78dd5`）4 分鐘就紅：那段補強被貼了兩次（invalid redeclaration of launchAlbum），刪掉重複的再發一次。第七次 [run 42775759673](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42775759673)（`a01d260`）：iPhone 56 分全綠（第二次）；iPad 桌面遙控 43 全過、相簿版面 test1Album 已過，只剩相簿 testAVIPlaybackSeekPauseAndReopen——點畫面收控制列後 2 秒內離開鈕還在樹裡（播放器自己已回報 controls=false，是淡出沒結束），等待放寬到 6 秒後再發一次。第八次 [run 42783465756](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42783465756)（`99aa49d`）：iPhone 49 分全綠（第三次）；iPad 315 過、只剩版面截圖 test1bAlbumVideo——先問「暫停」在不在、再點，中間控制列收起來，第二次查不到直接判失敗（跟 11/08 修過的 test38 同型）。改成一次取快照、照位置點。第九次（`51175d9`，含「偶發重跑一次」）跑了 8 分鐘就取消：使用者裁示「不要，拿掉重跑」，拿掉後再發一次（發布門檻維持 iPhone 與 iPad 都綠）。第十次 [run 42794439380](https://github.com/chunyen627-afk/mobile-apps/actions/runs/42794439380)（`e2926de`，不含重跑）：iPhone 52 分、iPad 81 分都全綠，release job 不到 1 分鐘發出 [Release toolbox-0.6.5-build20](https://github.com/chunyen627-afk/mobile-apps/releases/tag/toolbox-0.6.5-build20)，IPA 49,095,965 bytes、SHA256 `cc3db10e…` 與公告一致、已備份 G:。這一輪沒有再出現前幾輪的任何一項偶發（test38／39／26、test1Album、AVI 淡出、test1bAlbumVideo），每一項都是改測試本身的等待方式修掉的，App 程式沒改
