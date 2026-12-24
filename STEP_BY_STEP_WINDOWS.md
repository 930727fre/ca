# VGG-16 conv1 加速器：一步一步重現（Windows）

這份文件帶你在一台 Windows 電腦上，從零開始跑出這個專案的全部結果。不需要懂 Verilog 或 Python。

所有工具都裝在 Docker 的「盒子」裡，盒子裡面是 Ubuntu，所以**跑出來的結果和 Ubuntu 版完全一樣**。
每一步會看到什麼畫面、怎麼判斷對不對，請對照 [`STEP_BY_STEP.md`](STEP_BY_STEP.md) 的第 3 節。

> 這份 Windows 流程是依照 Docker 官方文件撰寫的；作者實際測試的環境是 Ubuntu。

---

## 0. 需要的東西

- Windows 10 或 Windows 11（64 位元），可以連上網路
- 硬碟空間：至少 10 GB 空閒空間（Docker Desktop 本身、執行環境約 1.2 GB、執行時的暫存檔與輸出）
- 電腦的 BIOS 有開啟虛擬化（多數電腦預設已開啟；沒開的話第 7 節有說明）

**需要的時間**

| 項目 | 時間 |
|---|---|
| 安裝 WSL 2 和 Docker Desktop（只有第一次） | 約 10–20 分鐘，含重新開機 |
| 建立執行環境（只有第一次） | 約 3–10 分鐘，看網路速度 |
| 跑完全部 7 個步驟 | 約 25 分鐘以上（Ubuntu 測試機的時間；Windows 上可能稍慢） |

---

## 1. 下載並解壓縮專案

1. 從 Google Drive 下載 `M153040029_source_code.zip`
2. 在下載的 zip 上按右鍵 →「解壓縮全部」→ 目的地選「桌面」→ 按「解壓縮」
3. 桌面上會出現 `M153040029_source_code` 資料夾，打開它，應該會看到 `run_docker.bat`、`install_docker_windows.bat` 等檔案

---

## 2. 安裝 Docker Desktop

### 2-1 雙擊 `install_docker_windows.bat`

這個腳本會依序：

1. 檢查是不是已經裝過 Docker（裝過就直接結束）
2. 檢查 WSL 2（Windows 內建的 Linux 子系統，Docker Desktop 需要它）
3. 從 Docker 官網下載安裝檔，用「個人安裝模式」安裝（不需要系統管理員權限）

> 如果出現藍色的「Windows 已保護您的電腦」視窗：按「其他資訊」→「仍要執行」。
> 這是因為檔案是從網路下載的，不是病毒。

### 2-2 如果腳本說「還沒有 WSL 2」

照畫面上的說明做：

1. 在開始選單搜尋 **PowerShell**，按右鍵選「**以系統管理員身分執行**」
2. 輸入下面這行，按 Enter：

   ```powershell
   wsl --install --no-distribution
   ```

   （如果已經有舊版 WSL，改輸入 `wsl --update`）

3. 完成後**重新開機**，再雙擊一次 `install_docker_windows.bat`

### 2-3 安裝完成後

1. **登出再登入 Windows**（或重新開機）
2. 從開始選單打開 **Docker Desktop**。第一次會要求同意使用條款，按 **Accept**
3. 等右下角工作列的**鯨魚圖示**不再轉動，代表 Docker 已經啟動

### 2-4 確認 Docker 可以用

在開始選單搜尋 **PowerShell** 打開（一般身分即可），輸入：

```powershell
docker run --rm hello-world
```

應該會看到（中間還有幾行說明文字）：

```text
Hello from Docker!
This message shows that your installation appears to be working correctly.
```

> 想手動安裝也可以：到 Docker 官網 <https://docs.docker.com/desktop/setup/install/windows-install/>
> 下載 `Docker Desktop Installer.exe`，雙擊安裝，再從 2-3 繼續。

---

## 3. 一鍵執行

**先確認 Docker Desktop 已經打開**（工作列有鯨魚圖示），然後在 `M153040029_source_code` 資料夾裡**雙擊 `run_docker.bat`**。

會跳出一個黑色視窗，依序：

1. **建立執行環境**（只有第一次）：畫面會跑很多 `#1`、`#2`…開頭的行，每段結束顯示 `DONE`，建好後自動接著開始步驟 1
2. **依序跑 7 個步驟**，每一步開頭都有一行 `==== 第幾步/7 ... ====` 的標題

每一步的畫面和 Ubuntu 版完全一樣，請對照 [`STEP_BY_STEP.md`](STEP_BY_STEP.md) 第 3 節逐步檢查。
**括號裡的秒數每次都會有一點差異，其他數字應該完全一樣。**

看到最後一行 `all steps done in ... s` 就是**全部完成**了，視窗會停在「請按任意鍵繼續」。

> **跑的時候不要關掉黑色視窗，也不要關掉 Docker Desktop。**
> 第 6 步（post-sim）最久，約 20 分鐘，畫面會每隔一段時間印一行進度，不是當掉。

---

## 4. 看結果

在 `M153040029_source_code\out` 資料夾裡，**雙擊 `report.html`**，會用瀏覽器打開整理好的報告。

其他輸出檔案的說明，見 [`STEP_BY_STEP.md`](STEP_BY_STEP.md) 第 4-2 節（路徑裡的 `/` 在 Windows 上是 `\`）。

---

## 5. 進階：只跑某一步、或換成別的平行度

在 `M153040029_source_code` 資料夾的空白處，按住 `Shift` 再按右鍵 →「在此處開啟 PowerShell 視窗」（或「在終端機中開啟」），
然後輸入下面的指令。

**換成 2×2 的平行度跑 pre-sim**（約 1 分鐘）：

```powershell
powershell -ExecutionPolicy Bypass -File .\run_docker.ps1 scripts/02_rtl_sim.py --icp 2 --ocp 2
```

**pre-sim 每層只跑一組**（幾秒）：

```powershell
powershell -ExecutionPolicy Bypass -File .\run_docker.ps1 scripts/02_rtl_sim.py --quick
```

**跳過最久的 post-sim，只跑其他步驟**（約 3 分鐘）：

```powershell
$env:GATE = "0"; powershell -ExecutionPolicy Bypass -File .\run_docker.ps1
```

---

## 6. 常見問題

**`run_docker.bat` 說「找不到正在執行的 Docker」**

Docker Desktop 沒有打開，或還在啟動中。從開始選單打開 Docker Desktop，等鯨魚圖示不再轉動後再雙擊一次。

**Docker Desktop 顯示 `Virtualization support not detected` 或類似的虛擬化錯誤**

電腦的 BIOS 沒有開啟虛擬化。重新開機進入 BIOS（開機時按 `Del` 或 `F2`，依電腦品牌不同），
找到 Intel VT-x / AMD-V / SVM / Virtualization Technology，改成 Enabled，存檔後重新開機。

**Docker Desktop 說 WSL 需要更新**

用一般的 PowerShell 執行 `wsl --update`，完成後重新打開 Docker Desktop。

**建立環境時卡住或出現網路錯誤**

第一次建立需要下載套件。確認網路正常後，再雙擊一次 `run_docker.bat` 即可，已經下載的部分不會重來。

**跑到一半想停下來**

在黑色視窗按 `Ctrl` + `C`，出現「是否終止批次工作 (Y/N)?」時輸入 `Y`。

**我想重新跑一次乾淨的**

刪掉 `out` 資料夾，再雙擊一次 `run_docker.bat`。

---

## 附註

- post-sim 是「零延遲」的模擬：驗證合成後的電路功能正確，不包含閘的延遲時間（timing）。
- 核心的 Verilog 改寫自 HDL 課的 HW5；這次新做的部分是平行度參數化、開源工具流程、分析與 Docker。
