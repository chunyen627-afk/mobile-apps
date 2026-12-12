# Windows 控制台的手機日常模式介面

從工具箱 build 49 起，手機只可要求切回日常。使用現有配對連線與鎖定檢查。請將 console_mobile35.py 放在六模式控制台的 console.py 旁。小幫手的私人設定必須指定 console 目錄。

1. 每次輸出狀態時帶入 phone_daily 為 true，並在最近一次快照提供實際 miner_running 布林值。狀態不明時填 null。保留 pid、mode、prepared、updated、busy、pending_login 與 last_request。
2. 只在控制台接收待處理檔案的位置處理 mobile_daily。先移除已讀檔案，記錄 last_request，再用 confirm_daily(self, request, miners) 驗證。失敗時寫入 error 並返回。成功時直接交給既有 daily 切換程序，將回傳的布林值傳入 allow_start。不要把它當成一般命令列參數，也不要修改桌面手動確認流程。
3. 送出的要求綁定這次控制台程序、原模式與礦工狀態。已在挖礦時 allow_start 為 false，礦工突然退出必須拒絕重新啟動。若手機已確認這次要啟動，仍需既有的 elevate 核准。保留忙碌檢查，避免中斷正在進行的對話。手機沒有停止挖礦或離開保護模式的操作。

驗收時比對同一礦工程序、接受份額及模型回覆。以模擬礦工測試未啟動時的分支，勿為測試自動啟動挖礦。
