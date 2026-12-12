# Windows 控制台的手機載入介面

使用既有配對與小幫手，不新增網路監聽。此目錄的模組放在六模式控制台的 console.py 旁。小幫手只會在控制台狀態新鮮、允許手機載入且使用者明確按下按鈕時送出要求。程式不接受遠端路徑、指令列或其他控制台動作。

整合步驟如下。

1. 在 console.py 的 ACTIONS 加入 mobile35，在每次寫入 console-state.json 時加入欄位 phone_load 並設為 true。接收動作時若 pending_login 為真或 mode 為 protected，立即拒絕，保留原開機判定。
2. 在 Panel.change_mode 的第一個分支處理 mobile35，完成後回傳。不得轉成會啟動挖礦或要求停止挖礦的模式。
3. 重新開啟控制台。讓小幫手讀取此控制台的目錄。測試載入前後應核對同一礦工 PID 及新增份額，並確認本機模型狀態與實際對話回覆。

\`\`\`python
if action == 'mobile35':
    from console_mobile35 import load35
    def reload_engine():
        with requests.Session() as client:
            client.trust_env = False
            client.post(f'http://127.0.0.1:{PORT}/v1/load', json={}, timeout=180).raise_for_status()
    load35(self, miners, QWEN, api_status, reload_engine, power_plan)
    (MINING / 'console-dedicated').unlink(missing_ok=True)
    return
\`\`\`

控制台只會在現有服務上載入或建立 35B 模型工作。已在挖礦時進入日常，沒有挖礦時使用 AI 專用。既有的啟動與停止挖礦函式不在這條路徑上。
