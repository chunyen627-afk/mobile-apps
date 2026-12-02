# 酒桶形陀飛輪

已在 Apple Watch SE 3 44mm 模擬器（watchOS 26.5、Xcode 26.6）完成編譯、安裝與錄影。368 × 448 影片長 10.44 秒，共 632 幀。前兩個取樣區間約每秒 49、52 次更新，此後各兩秒區間約 120 次更新。逐幀比對六點鐘陀飛輪中央區域，631 組相鄰畫面有 607 組出現可量測變化。[模擬器驗證與錄影](https://github.com/chunyen627-afk/mobile-apps/actions/runs/46835167521)

獨立的 watchOS App 原型。錶殼、指針、齒輪和陀飛輪皆為原創圖層。打開 App 可以看即時時間，前景動畫以每秒 60 幀為目標。放下手腕並降低亮度時，App 暫停擺輪和籠架動畫。

本分支的 GitHub Actions 會選取 Apple Watch SE 3 44mm 的模擬裝置，建置並安裝 App，再錄下約 12 秒畫面。錄影使用示範時間 10:10:30 起跳，方便比較兩支指針和六點鐘擺輪。成功的工作會附上影片、截圖、錄影幀率和環境資料。錄影的幀率僅描述該檔案。實機流暢度、耗電和抬腕體驗仍待驗證。

Windows 可用 Python、Pillow 與 FFmpeg 執行 `python tools/art.py --video motion.mp4` 產生相同圖層的六秒動作預覽。macOS 安裝 Xcode、watchOS 模擬器、XcodeGen 與 FFmpeg 後，可在本目錄設定 `RUNNER_TEMP` 為暫存資料夾並執行 `bash tools/simulate.sh`。
