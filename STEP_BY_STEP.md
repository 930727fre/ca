# VGG-16 conv1 加速器：一步一步重現

這份文件帶您從自己的 Windows 電腦，透過 SSH 連到報告人（莊翔鈞）的 Ubuntu 電腦，在上面跑出這個專案的全部結果。
執行環境（Docker、模擬器、合成工具）都已經在那台電腦上準備好，您的電腦**只需要 SSH**，不用安裝其他東西。
每一步都附上**應該會看到的畫面**，可以逐行對照。不需要懂 Verilog 或 Python。

> 下面所有 `灰底的指令`，都是**複製後貼上，按 Enter 執行**。
> 第 1、2、3、6 節在**您自己的 Windows PowerShell** 執行；第 4、5 節在**連線後的報告人電腦**上執行。
> 打開 PowerShell 的方法：在開始選單搜尋「PowerShell」，點開即可。

**需要的時間**

| 項目 | 時間 |
|---|---|
| 安裝 SSH、產生金鑰（只有第一次） | 約 5 分鐘 |
| 跑完全部 7 個步驟 | 約 25 分鐘 |

---

## 1. 確認有 SSH（只有第一次）

在 PowerShell 輸入：

```powershell
ssh -V
```

- 看到類似 `OpenSSH_for_Windows_9.5p1, ...`：已經有了，**直接跳到第 2 節**。
- 看到 `無法辨識 'ssh' 詞彙` 或 `is not recognized`：需要安裝，繼續下面的步驟。

**安裝 OpenSSH 用戶端**

1. 在開始選單搜尋「PowerShell」，按右鍵選「**以系統管理員身分執行**」
2. 輸入下面這行，等一兩分鐘：

   ```powershell
   Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0
   ```

   最後看到 `RestartNeeded : False` 就是裝好了。

3. **關掉這個視窗，重新打開一個一般的 PowerShell**，再輸入一次 `ssh -V` 確認。

> 也可以用設定介面安裝：**設定 → 應用程式 → 選用功能 → 新增功能**，搜尋「OpenSSH 用戶端」。

---

## 2. 產生登入用的金鑰（只有第一次）

金鑰是一對檔案：**私鑰**留在您的電腦上，**公鑰**寄給報告人。之後登入就不需要密碼。

**2-1 產生金鑰**

```powershell
ssh-keygen -t ed25519 -C "teacher-ca-demo"
```

接下來會問三個問題（存檔位置、密碼、再輸入一次密碼），**全部直接按 Enter** 即可。

**2-2 顯示公鑰**

```powershell
type $HOME\.ssh\id_ed25519.pub
```

會印出一行以 `ssh-ed25519` 開頭的文字，例如：

```text
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAA...（很長的一串）... teacher-ca-demo
```

請把**這一整行**複製，寄給報告人。報告人加入後會通知您，就可以進行下一步。

> `$HOME\.ssh\` 資料夾裡另一個**沒有 `.pub` 的檔案（`id_ed25519`）是私鑰，請不要寄出或分享**。

---

## 3. 連線

報告人會提供一組**連線位址和 port**（例如 `0.tcp.jp.ngrok.io` 和 `15017`），每次可能不同。在 PowerShell 輸入：

```powershell
ssh -p <port> teacher@<連線位址>
```

例如 port 是 `15017` 時：

```powershell
ssh -p 15017 teacher@0.tcp.jp.ngrok.io
```

第一次連線會問：

```text
Are you sure you want to continue connecting (yes/no/[fingerprint])?
```

輸入 `yes` 按 Enter。看到提示字元變成 `teacher@2604-vlsi-1080ti:~$`，就代表已經連進報告人的電腦了。
**第 4、5 節的指令都在這裡執行。**

---

## 4. 下載程式碼並執行

**4-1 下載程式碼**

```bash
git clone https://github.com/930727fre/ca.git M153040029_source_code
```

如果出現 `already exists and is not an empty directory`，代表程式碼已經在了，直接做 4-2 即可。

**4-2 一鍵執行**

```bash
cd ~/M153040029_source_code
nohup ./run_docker.sh > run.log 2>&1 &
tail -f run.log
```

這三行依序是：進入專案資料夾、在背景開始執行全部 7 個步驟、即時顯示進度。
每一步開頭都有一行 `==== 第幾步/7 ... ====` 的標題，最後一行 `all steps done in ... s` 就是**全部完成**了，
按 `Ctrl` + `C` 離開進度畫面。

> **程式是在背景執行的**：按 `Ctrl` + `C`、關掉視窗，甚至網路斷線，都**不會**中斷執行。
> 重新連線（第 3 節）後，用下面這行就能接著看進度：
>
> ```bash
> tail -f ~/M153040029_source_code/run.log
> ```

> **怎麼判斷結果對不對**：下面每一步附的畫面是實際跑出來的。
> 括號裡的秒數（例如 `(41.9 s)`）每次都會有一點差異，**其他數字應該完全一樣**。

### 步驟 1/7：Python 標準答案（約 1 秒）

用 Python 把 VGG-16 的前兩層卷積算一遍，產生 128 張輸出圖片，
再跟原本作業提供的標準答案（checksum）比對。

```text
==== 1/7 Python golden model =====================================
conv1_1 + conv1_2 in 0.3 s  (1.94 G MAC)
same as the original golden checksums: 128/128
```

**看這裡**：`128/128` 代表 128 張圖全部和標準答案一模一樣。

---

### 步驟 2/7：pre-sim，模擬 Verilog 硬體（約 1 分鐘）

把 Verilog 寫的加速器編譯成模擬程式（約 20 秒），再讓它算完兩層、全部 128 張圖。
每算完一組（4 張圖）就印一行進度，共 16 + 16 行。

```text
==== 2/7 pre-sim: RTL with Verilator, ICP=4 OCP=4 ================
verilator: compiling RTL ICP=4 OCP=4 (about 20 s) ...
  compiled in 12 s
simulating all 64 + 64 output channels ...
  layer1: output group 1/16 done, cycle 51084, errors 0
  layer1: output group 2/16 done, cycle 102167, errors 0
  ...（中間省略）
  layer2: output group 16/16 done, cycle 13077248, errors 0
layer 1: 64 channels,   16 passes,     817,329 cycles, memory accesses    5,664,704
layer 2: 64 channels,  256 passes,  13,077,248 cycles, memory accesses  151,887,936
testbench self-check : PASS
images same as golden: 128/128   (41.9 s)
```

**看這裡**：

- 每一行最後都是 `errors 0`
- `testbench self-check : PASS`：testbench 自己抽查了十萬多個數值，全部正確
- `images same as golden: 128/128`：硬體算出的 128 張圖和標準答案完全一樣

`cycles` 是硬體需要的時脈數；以 1 GHz 計算，兩層共約 13.9 毫秒。

---

### 步驟 3/7：效能分析（約 1 秒）

先確認效能模型和步驟 2 實際量到的數字一致，再用模型估算不同平行度（ICP × OCP）的效能。

```text
==== 3/7 performance model and ICP x OCP sweep ===================
model vs RTL counters:
  ICP=4 OCP=4 layer 1: accesses match, cycles RTL 817,329 vs model 817,328 (diff 1)
  ICP=4 OCP=4 layer 2: accesses match, cycles RTL 13,077,248 vs model 13,077,248 (diff 0)

ICP x OCP  mults       cycles  ms@1GHz  speedup   util mem acc (M)   GB/s
   1 x 1        9  219,043,904   219.04      1.0  98.2%         643     10
   2 x 2       36   55,578,304    55.58      3.9  96.8%         321     20
   4 x 1       36   55,578,304    55.58      3.9  96.8%         322     13
   1 x 4       36   54,760,976    54.76      4.0  98.2%         479     37
   4 x 4      144   13,894,576    13.89     15.8  96.8%         158     40
   8 x 8      576    3,677,976     3.68     59.6  91.4%          79     80
  16 x 16    2304    1,021,660     1.02    214.4  82.3%          39    160

figures in out/figs/
```

**看這裡**：

- `accesses match`：模型算的記憶體存取次數和硬體實測完全相同，cycle 數最多差 1
- 表格每一列是一種平行度：乘法器越多（`mults`），速度越快（`speedup`），但需要的記憶體頻寬（`GB/s`）也越大

---

### 步驟 4/7：pipeline 時序圖（約 1 秒）

```text
==== 4/7 pipeline diagram ========================================
wrote out/figs/pipeline.png
```

畫出硬體 6 級 pipeline 每個 cycle 在做什麼，存成圖片。

---

### 步驟 5/7：合成（約 2 分鐘）

用開源工具 Yosys 把 Verilog 轉成邏輯閘電路，分別做 1×1、2×2、4×4 三種平行度。

```text
==== 5/7 synthesis, Yosys (generic CMOS gates) ===================
synthesizing ICP=1 OCP=1 ...
  cells    40,192   flip-flops   4,558   transistors     207,982   logic depth 72 gates   (7.8 s)
synthesizing ICP=2 OCP=2 ...
  cells   124,632   flip-flops   9,574   transistors     584,948   logic depth 72 gates   (25.5 s)
synthesizing ICP=4 OCP=4 ...
  cells   428,269   flip-flops  21,136   transistors   1,855,482   logic depth 72 gates   (96.4 s)
```

**看這裡**：平行度越高，電晶體越多；但 `logic depth`（最長路徑經過幾個閘）都是 72，
代表加大平行度不會讓時脈變慢。

---

### 步驟 6/7：post-sim，模擬合成後的電路（約 20 分鐘，最久的一步）

把步驟 5 合成出的 4×4 電路，用同一個 testbench 再模擬一次，確認合成後功能沒有改變。
電路有 43 萬個邏輯閘，所以分成兩段，都比較久：

**6-1 編譯（約 6 分鐘）**：每 30 秒會印一行 `still compiling`，代表還在進行，不是當掉。

```text
==== 6/7 post-sim: gate-level netlist from Yosys, ICP=4 OCP=4 ====
verilator: compiling gate-level netlist ICP=4 OCP=4, 6 threads (5-15 min for the 4x4 netlist) ...
  still compiling ... 30 s
  still compiling ... 60 s
  ...（中間省略）
  compiled in 358 s
```

`6 threads` 是自動依你的 CPU 決定的，數字可能不一樣。

**6-2 模擬（約 14 分鐘）**：兩層各算一組（各 4 張圖）。每推入 32 列像素印一行進度，
layer 2 要跑 16 個 pass，看 `pass 幾/16` 就知道進度。

```text
simulating output group 0 of each layer ...
  layer1 group 0 pass 1: row 32/226
  ...（中間省略）
  layer1: output group 1/1 done, cycle 51084, errors 0
  layer2 group 0 pass 1: row 32/226
  ...（中間省略）
  layer2 group 0: pass 16/16 done
  layer2: output group 1/1 done, cycle 817329, errors 0
layer 1:  4 channels,    1 passes,      51,084 cycles, memory accesses      354,044
layer 2:  4 channels,   16 passes,     817,329 cycles, memory accesses    9,492,996
testbench self-check : PASS
images same as golden: 8/8   (847.9 s)
```

**看這裡**：`testbench self-check : PASS` 和 `images same as golden: 8/8`。

---

### 步驟 7/7：整理報告（約 1 秒）

```text
==== 7/7 HTML report =============================================
wrote out/report.html  (open it in a browser)

all steps done in 1397 s. Open out/report.html in a browser.
```

看到最後一行 `all steps done` 就是**全部完成**了。秒數會依電腦不同。

---

## 5. 只跑某一步、或換成別的平行度（選做）

`./run_docker.sh` 後面接腳本名稱，就只跑那一個腳本。例如：

**換成 2×2 的平行度跑 pre-sim**（約 1 分鐘）：

```bash
cd ~/M153040029_source_code && ./run_docker.sh scripts/02_rtl_sim.py --icp 2 --ocp 2
```

**pre-sim 每層只跑一組**（幾秒）：

```bash
cd ~/M153040029_source_code && ./run_docker.sh scripts/02_rtl_sim.py --quick
```

**跳過最久的 post-sim，只跑其他步驟**（約 3 分鐘）：

```bash
cd ~/M153040029_source_code && GATE=0 ./run_docker.sh
```

結束連線：

```bash
exit
```

---

## 6. 下載報告到自己的電腦

全部跑完後，在**您自己的 Windows PowerShell**（不是在報告人的電腦上）輸入，`<port>` 和 `<連線位址>` 和第 3 節相同：

```powershell
scp -P <port> teacher@<連線位址>:M153040029_source_code/out/report.html $HOME\Desktop\
```

注意：`scp` 指定 port 用的是**大寫的 `-P`**（`ssh` 是小寫的 `-p`）。

完成後，桌面上會出現 `report.html`，雙擊就會用瀏覽器打開。報告裡有：驗證結果、效能表格與圖、pipeline 時序圖、合成結果、128 張 feature map。

報告人電腦上 `~/M153040029_source_code/` 裡的其他輸出：

| 資料夾 / 檔案 | 內容 |
|---|---|
| `out/report.html` | 整理好的報告（單一檔案，可以直接寄給別人） |
| `out/golden/` | 步驟 1：Python 算出的 128 張圖 |
| `out/rtl_4x4/` | 步驟 2：Verilog 硬體算出的 128 張圖，和模擬紀錄 `sim.log` |
| `out/figs/` | 所有圖表 |
| `out/synth/` | 步驟 5：合成結果，包含電路檔 `CONV_TOP_syn.v` |
| `out/gate_4x4/` | 步驟 6：合成後電路算出的圖 |
| `run.log` | 整個執行過程的畫面紀錄 |

---

## 7. 常見問題

**`Permission denied (publickey)`**

報告人那邊還沒加入您的公鑰，或寄出的不是 `.pub` 那個檔案。請確認第 2-2 節的內容已經寄出，並等報告人通知完成。

**`Connection refused`、`Connection timed out` 或 `Could not resolve hostname`**

連線位址或 port 打錯，或是連線通道已經關閉、位址已經更換。請向報告人確認最新的位址和 port。

**`WARNING: UNPROTECTED PRIVATE KEY FILE!`**

私鑰檔案的權限太寬鬆，Windows 的 SSH 會拒絕使用。在 PowerShell 執行下面這行修正後再連線：

```powershell
icacls "$HOME\.ssh\id_ed25519" /inheritance:r /grant:r "$($env:USERNAME):R"
```

**跑到一半想停下來**

連線後執行：

```bash
docker stop $(docker ps -q --filter ancestor=conv-accel)
```

**我想重新跑一次乾淨的**

連線後執行：

```bash
cd ~/M153040029_source_code && rm -rf out && nohup ./run_docker.sh > run.log 2>&1 &
tail -f ~/M153040029_source_code/run.log
```

---

## 附註

- post-sim 是「零延遲」的模擬：驗證合成後的電路功能正確，不包含閘的延遲時間（timing）。
- 核心的 Verilog 改寫自 HDL 課的 HW5；這次新做的部分是平行度參數化、開源工具流程、分析與 Docker。
- 想在自己的 Ubuntu 電腦上執行的話，見 `README.md` 的「快速開始」。
