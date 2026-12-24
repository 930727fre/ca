# conv-accel：VGG-16 conv1 加速器（計算機結構 Bonus Demo）

把 HDL HW5 的 CNN 卷積加速器改成**平行度可調**（ICP × OCP），整套流程換成開源工具：
Verilator 模擬、Python golden model、Yosys 合成，並用 Docker 包成可在任何 Ubuntu 上重現的環境。

- 核心 Verilog 來自 HDL HW5（原始檔保留在 `legacy/`）
- 這次新做的：參數化 RTL、平衡加法樹、參數化 testbench、Python 腳本、分析與圖、Docker

## 快速開始

**用 Docker（推薦，什麼都不用裝）**

```bash
cd ~/M153040029_source_code
./run_docker.sh              # build image + 跑完七個步驟，結果在 out/
```

**不用 Docker**（Ubuntu 24.04）

```bash
sudo apt install verilator yosys g++ make
curl -LsSf https://astral.sh/uv/install.sh | sh
cd ~/M153040029_source_code
./demo.sh
```

**Windows**：雙擊 `install_docker_windows.bat` 安裝 Docker Desktop，再雙擊 `run_docker.bat`，
詳細步驟見 [`STEP_BY_STEP_WINDOWS.md`](STEP_BY_STEP_WINDOWS.md)。

跑完後用瀏覽器打開 `out/report.html`。給第一次使用的人看的完整教學（含安裝 Docker、每一步的預期畫面）在
[`STEP_BY_STEP.md`](STEP_BY_STEP.md)。

在 Docker 裡只跑某一個腳本：`./run_docker.sh scripts/02_rtl_sim.py --icp 2 --ocp 2`

| 環境變數 | 作用 |
|---|---|
| `QUICK=1` | RTL 模擬每層只跑一組輸出 channel（幾秒），預設跑完整 128 張 |
| `SYNTH=0` | 跳過 Yosys 合成和 post-sim |
| `GATE=0` | 只跳過 post-sim |
| `THREADS=4` | post-sim 指定執行緒數（預設自動：核心數的一半，最多 6） |

完整流程在 Ubuntu 主機（Ryzen 5 3600）上約 23 分鐘：步驟 1–5 約 3 分鐘，post-sim 的 netlist 編譯約 6.5 分鐘、
模擬約 14 分鐘（6 執行緒；單執行緒約 20 分鐘）。

## 七個步驟

| 腳本 | 做什麼 | 輸出 |
|---|---|---|
| `scripts/01_golden.py` | Python golden model 跑兩層，跟原作業的 golden checksum 比對 | `out/golden/`、feature map 圖 |
| `scripts/02_rtl_sim.py` | pre-sim：Verilator 編譯並模擬 RTL，比對 128 張圖 | `out/rtl_<ICP>x<OCP>/` |
| `scripts/03_analysis.py` | 效能／記憶體存取模型，先跟 RTL 計數器比對，再做 ICP × OCP sweep | `out/analysis.json`、sweep 圖 |
| `scripts/04_pipeline.py` | 畫 6 級 datapath 的 pipeline 時序圖 | `out/figs/pipeline.png` |
| `scripts/05_synth.py` | Yosys 合成成 generic CMOS 閘，估電晶體數與 logic depth，寫出 netlist | `out/synth/` |
| `scripts/06_gate_sim.py` | post-sim：用同一個 testbench 模擬 Yosys netlist（零延遲），兩層各一組，再跟 golden 比對 | `out/gate_<ICP>x<OCP>/` |
| `scripts/07_report.py` | 全部結果整理成一頁 HTML | `out/report.html` |

每個腳本都能單獨跑，例如：

```bash
uv run scripts/02_rtl_sim.py --icp 2 --ocp 2          # 任意平行度（OCP 要整除 64）
uv run scripts/02_rtl_sim.py --quick                  # 每層一組，快速檢查
uv run scripts/05_synth.py --configs 1x1 4x4 8x8      # 指定合成哪些設定
uv run scripts/06_gate_sim.py --l1                    # post-sim 只跑 layer 1 一組（快很多）
uv run scripts/06_gate_sim.py --threads 4             # post-sim 多執行緒
```

post-sim 沒有閘延遲（開源模擬器不支援 SDF），驗證的是「合成沒有改變功能」，不是 timing。

## 目錄

```text
rtl/        參數化 RTL：CONV_TOP（ICP, OCP）、Ctrl、LineBuffer、PEGroup、PE、AdderTree、SumTree、ReLU
tb/         參數化 testbench（-DICP= -DOCP=），自我檢查並統計 cycle 與記憶體存取
data/       cat224.bmp、conv1/conv2 的 kernel 與 bias、原作業的 golden checksum
scripts/    01–07 七個步驟；cav.py、sim.py 是共用函式
legacy/     原本 HW5 的 RTL、testbench 與 VCS／DC 腳本（只供對照）
out/        所有產出（不進 git）
```

## 架構重點

- **6 級 datapath**：WIN → MUL → CSUM → TREE → ACC → OUT，每個 cycle 輸出一個像素
- **LineBuffer**：長度 2 × 226 + 3 的 shift register，每個像素每個 pass 只讀一次
- **ICP × OCP**：每個 pass 處理 ICP 個輸入 channel、產生 OCP 個輸出 channel，乘法器 9 × ICP × OCP 個
- **AdderTree**：兩級暫存器、平衡樹（`SumTree` 遞迴切半），latency 固定 2 cycle，所以 `Ctrl` 不隨 ICP 改變

## 驗證狀態

| 項目 | 結果 | 在哪裡跑過 |
|---|---|---|
| Python golden model vs 原作業 checksum | 128 / 128 | Docker（Ubuntu 24.04） |
| RTL 4 × 4 完整兩層 | 128 / 128，testbench 自我檢查 PASS | Docker |
| RTL 2 × 2 | 兩層各抽一組，全對 | 開發環境 |
| 效能模型 vs RTL 計數器 | 記憶體存取完全一致，cycle 差 ≤ 1 | Docker |
| Yosys 合成 1 × 1、2 × 2、4 × 4 | 電晶體 208k / 585k / 1.86M，logic depth 都是 72 gates | Docker |
| post-sim：Yosys netlist 1 × 1 | layer 1 一組（3 個 pass，含 partial sum 路徑），全對 | 開發環境 |
| post-sim：Yosys netlist 4 × 4 | 兩層各一組，8 / 8，testbench PASS（編譯 386 s、模擬 1182 s） | Docker |
| Docker 一鍵重現 | 全部步驟通過 | Ubuntu 24.04 主機 |

面積與 timing 的實際數字（0.95 ns、56,577.7 µm²）來自原本 HW5 用 Design Compiler 的合成結果；
這裡的 Yosys 數字是 generic CMOS 閘的估算，用來比較不同平行度的**相對**成本。
# ca
