# VGG-16 conv1 加速器：一步一步重現（Ubuntu）

這份文件帶你在一台 Ubuntu 電腦上，從零開始跑出這個專案的全部結果。
**使用 Windows 的話，請改看 [`STEP_BY_STEP_WINDOWS.md`](STEP_BY_STEP_WINDOWS.md)**。
每一步都附上**應該會看到的畫面**，可以逐行對照。不需要懂 Verilog 或 Python。

---

## 0. 你會得到什麼

跑完之後，`out/` 資料夾裡會有：

- 用 Python 和用 Verilog 硬體各算一次的 VGG-16 前兩層輸出（128 張貓的 feature map 圖片），並自動跟標準答案比對
- 合成出來的電路（netlist），以及用它再模擬一次的結果
- 效能分析的圖表
- 一頁整理好的報告：`out/report.html`

**需要的時間**

| 項目 | 時間 |
|---|---|
| 安裝 Docker（只有第一次） | 約 5 分鐘 |
| 建立執行環境（只有第一次） | 約 3–10 分鐘，看網路速度 |
| 跑完全部 7 個步驟 | 約 25 分鐘（測試機：AMD Ryzen 5 3600） |

**需要的東西**

- 一台 Ubuntu 電腦，可以連上網路
- 硬碟空間：至少 3 GB 空閒空間（執行環境約 1.2 GB，加上執行時的暫存檔和輸出）
- 一個終端機（Terminal）：按 `Ctrl` + `Alt` + `T` 打開

> 下面所有 `灰底的指令`，都是**複製後貼到終端機，按 Enter 執行**。
> 在終端機裡貼上要用 `Ctrl` + `Shift` + `V`（不是 `Ctrl` + `V`）。

---

## 1. 安裝 Docker

Docker 是一個「裝好所有工具的盒子」。這個專案需要的模擬器、合成工具、Python 都裝在盒子裡，
所以你的電腦只要裝 Docker 就好，不用另外裝其他東西。

### 1-1 檢查是不是已經裝過

```bash
docker --version
```

- 看到類似 `Docker version 29.8.2, build ...`：已經裝好了，**直接跳到 1-4**。
- 看到 `docker: command not found` 或 `Command 'docker' not found`：繼續 1-2。

### 1-2 安裝

```bash
sudo apt update && sudo apt install -y docker.io
```

會要求輸入你的電腦登入密碼。輸入時畫面**不會顯示任何字**，這是正常的，打完按 Enter 即可。

### 1-3 讓目前的帳號可以使用 Docker

```bash
sudo usermod -aG docker $USER
```

**接著登出再登入**（或直接重新開機），這個設定才會生效。

### 1-4 確認 Docker 可以用

```bash
docker run --rm hello-world
```

應該會看到（中間還有幾行說明文字）：

```text
Hello from Docker!
This message shows that your installation appears to be working correctly.
```

如果看到 `permission denied ... docker.sock`，代表 1-3 還沒生效：請登出再登入，或重新開機後再試一次。

---

## 2. 下載專案

1. 從 Google Drive 下載 `M153040029_source_code.zip`，存到「下載」資料夾（`~/Downloads`）
2. 解壓縮到家目錄：

```bash
cd ~ && unzip -o ~/Downloads/M153040029_source_code.zip
```

3. 確認檔案都在：

```bash
ls ~/M153040029_source_code
```

應該會看到這些檔案和資料夾（排列順序可能不同）：

```text
Dockerfile  README.md  STEP_BY_STEP.md  STEP_BY_STEP_WINDOWS.md  data  demo.sh  install_docker_windows.bat
install_docker_windows.ps1  legacy  pyproject.toml  rtl  run_docker.bat  run_docker.ps1  run_docker.sh  scripts  tb  uv.lock
```

（`.bat`、`.ps1` 是 Windows 用的，在 Ubuntu 上不需要理會。）

---

## 3. 一鍵執行

```bash
cd ~/M153040029_source_code && ./run_docker.sh 2>&1 | tee run.log
```

這一行會做兩件事：

1. **建立執行環境**（只有第一次）：下載 Ubuntu、安裝模擬器 Verilator、合成工具 Yosys 和 Python 套件。
   畫面會跑很多 `#1`、`#2`…開頭的行，每一段結束時會顯示 `DONE`。建好之後會自動接著開始步驟 1，不用做任何事。
   第二次以後這步只要幾秒。
2. **依序跑 7 個步驟**，每一步開頭都有一行 `==== 第幾步/7 ... ====` 的標題。

全部畫面同時會存到 `run.log`，之後可以再打開來看。

> **怎麼判斷結果對不對**：下面每一步附的畫面是我們實際跑出來的。
> 括號裡的秒數（例如 `(41.9 s)`）每次都會有一點差異，**其他數字應該完全一樣**。

> **跑的時候不要關掉終端機。** 如果是用 SSH 連到這台電腦，請改用第 7 節「SSH 斷線怎麼辦」的指令，
> 斷線也不會中斷。

下面一步一步說明每個步驟在做什麼、會看到什麼。

---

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

## 4. 看結果

### 4-1 打開報告

```bash
xdg-open ~/M153040029_source_code/out/report.html
```

會用瀏覽器打開一頁報告，裡面有：驗證結果（全部 PASS）、效能表格與圖、pipeline 時序圖、合成結果、128 張 feature map。

### 4-2 輸出的檔案在哪裡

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

## 5. 進階：只跑某一步、或換成別的平行度

`./run_docker.sh` 後面接腳本名稱，就只跑那一個腳本。例如：

**換成 2×2 的平行度跑 pre-sim**（約 1 分鐘）：

```bash
cd ~/M153040029_source_code && ./run_docker.sh scripts/02_rtl_sim.py --icp 2 --ocp 2
```

**pre-sim 每層只跑一組**（幾秒）：

```bash
cd ~/M153040029_source_code && ./run_docker.sh scripts/02_rtl_sim.py --quick
```

**post-sim 只跑 layer 1**（編譯約 6 分鐘 + 模擬約 1 分鐘）：

```bash
cd ~/M153040029_source_code && ./run_docker.sh scripts/06_gate_sim.py --l1
```

**跳過最久的 post-sim，只跑其他步驟**（約 3 分鐘）：

```bash
cd ~/M153040029_source_code && GATE=0 ./run_docker.sh
```

每個步驟都可以單獨重跑，結果會覆蓋 `out/` 裡對應的部分。

---

## 6. 檔案說明

| 資料夾 / 檔案 | 內容 |
|---|---|
| `rtl/` | 加速器的 Verilog（逐行中文註解） |
| `tb/tb_conv.sv` | testbench：餵資料、收結果、自我檢查、統計 cycle 與記憶體存取 |
| `scripts/` | 7 個步驟的 Python 腳本，`01_` 到 `07_` |
| `data/` | 輸入的貓圖、weight、bias、標準答案的 checksum |
| `legacy/` | 原本 HDL 作業的版本（只供對照，不會執行） |
| `run_docker.sh` | 一鍵執行（在 Docker 裡） |
| `run_docker.bat` / `run_docker.ps1` | Windows 版的一鍵執行 |
| `install_docker_windows.bat` / `.ps1` | Windows 版的 Docker 安裝腳本 |
| `demo.sh` | 7 個步驟依序執行，`run_docker.sh` 會在 Docker 裡呼叫它 |
| `Dockerfile` | 執行環境的設定：Ubuntu 24.04 + Verilator + Yosys + Python |

---

## 7. 常見問題

**`permission denied while trying to connect to the Docker daemon socket`**

目前帳號還沒有 Docker 權限。做第 1-3 步，然後**登出再登入**。

**`unzip: command not found` 或 `Command 'unzip' not found`**

這台電腦沒有解壓縮工具，裝起來再重新執行第 2 節：

```bash
sudo apt install -y unzip
```

**`bash: ./run_docker.sh: Permission denied`**

執行權限在解壓縮時遺失了，補上即可：

```bash
cd ~/M153040029_source_code && chmod +x run_docker.sh demo.sh
```

**建立環境時卡住或出現網路錯誤（`Temporary failure resolving`、`connection timed out`）**

第一次建立需要下載套件。確認網路正常後，重新執行第 3 節的指令即可，已經下載的部分不會重來。

**SSH 斷線怎麼辦**

用 SSH 連線時，建議改用下面這行，在背景執行，斷線也不會中斷：

```bash
cd ~/M153040029_source_code && nohup ./run_docker.sh > run.log 2>&1 &
```

隨時用這行查看進度（按 `Ctrl` + `C` 只會停止查看，不會中斷執行）：

```bash
cd ~/M153040029_source_code && tail -f run.log
```

**跑到一半想停下來**

按 `Ctrl` + `C`。如果是用 `nohup` 在背景執行的，用這行停止：

```bash
docker stop $(docker ps -q --filter ancestor=conv-accel)
```

**我想重新跑一次乾淨的**

```bash
cd ~/M153040029_source_code && rm -rf out && ./run_docker.sh 2>&1 | tee run.log
```

---

## 附註

- post-sim 是「零延遲」的模擬：驗證合成後的電路功能正確，不包含閘的延遲時間（timing）。
- 核心的 Verilog 改寫自 HDL 課的 HW5；這次新做的部分是平行度參數化、開源工具流程、分析與 Docker。
