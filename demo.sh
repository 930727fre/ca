#!/usr/bin/env bash
# 一鍵跑完全部 7 個步驟。在專案根目錄執行：./demo.sh
#   QUICK=1   ./demo.sh   pre-sim 每層只跑一組（幾秒），預設跑完整 128 張（約 1 分鐘）
#   SYNTH=0   ./demo.sh   跳過合成和 post-sim
#   GATE=0    ./demo.sh   只跳過 post-sim（4x4 netlist：編譯約 6.5 分鐘 + 模擬約 20 分鐘）
#   THREADS=4 ./demo.sh   post-sim 指定執行緒數（預設自動：核心數的一半，最多 6）
set -euo pipefail                       # 任何一步失敗就停下來
cd "$(dirname "$0")"                    # 不管從哪裡執行，都切到專案根目錄

if ! command -v uv >/dev/null; then
    echo "uv not found. Install it:  curl -LsSf https://astral.sh/uv/install.sh | sh"
    exit 1
fi
uv sync --frozen --quiet                # 依 uv.lock 安裝 Python 套件（已裝好就跳過）
RUN="uv run --frozen --quiet"
T0=$SECONDS

$RUN scripts/01_golden.py               # 1. Python golden model
if [ "${QUICK:-0}" = 1 ]; then          # 2. pre-sim（RTL）
    $RUN scripts/02_rtl_sim.py --quick
else
    $RUN scripts/02_rtl_sim.py
fi
$RUN scripts/03_analysis.py             # 3. 效能模型與 sweep
$RUN scripts/04_pipeline.py             # 4. pipeline 時序圖
if [ "${SYNTH:-1}" = 1 ]; then
    $RUN scripts/05_synth.py            # 5. Yosys 合成
    if [ "${GATE:-1}" = 1 ]; then       # 6. post-sim（gate-level netlist）
        $RUN scripts/06_gate_sim.py --threads "${THREADS:-0}"   # 0 = 自動
    fi
fi
$RUN scripts/07_report.py               # 7. HTML 報告

echo
echo "all steps done in $((SECONDS - T0)) s. Open out/report.html in a browser."
# 在 Docker 裡檔案是 root 建立的，把擁有者改回主機上的使用者，才能正常刪改
if [ -n "${HOST_UID:-}" ]; then
    chown -R "$HOST_UID:${HOST_GID:-$HOST_UID}" out
fi
