"""步驟 6：post-sim，用同一個 testbench 模擬 Yosys 合成出的 gate-level netlist（零延遲）。

目的：證明合成沒有改變功能。步驟 5 寫出的 netlist 取代 RTL 當作 DUT，輸出的圖片再跟 golden 比對一次。
沒有閘延遲（開源模擬器不支援 SDF），所以驗證的是功能，不是 timing。
netlist 模擬比 RTL 慢很多；以下是 4x4 netlist 在 Ubuntu 主機上的實測時間：
  uv run scripts/06_gate_sim.py            # layer 1 和 layer 2 各一組（編譯約 6.5 分鐘 + 模擬約 20 分鐘）
  uv run scripts/06_gate_sim.py --l1       # 只跑 layer 1 一組（編譯 + 約 1–2 分鐘）
  uv run scripts/06_gate_sim.py --full     # 全部 128 張（好幾個小時）
  uv run scripts/06_gate_sim.py --threads 4    # 指定執行緒數（預設自動：核心數的一半，最多 6）
  uv run scripts/06_gate_sim.py --icp 1 --ocp 1   # 小的 netlist，要先 uv run scripts/05_synth.py --configs 1x1
"""
import argparse
import os

import cav
import sim


def auto_threads() -> int:
    """預設執行緒數：邏輯核心數的一半（大約等於實體核心數），最多 6。

    Verilator 的執行緒數超過實體核心時會互相空等，反而變慢；
    Ryzen 5 3600（6 核 12 緒）實測：6 執行緒比 1 執行緒快約 1.4 倍。
    """
    return max(1, min(6, (os.cpu_count() or 2) // 2))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--icp", type=int, default=4)
    ap.add_argument("--ocp", type=int, default=4)
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--l1", action="store_true", help="only output group 0 of layer 1")
    g.add_argument("--full", action="store_true", help="all 128 images")
    ap.add_argument("--threads", type=int, default=0, help="Verilator simulation threads (0 = auto)")
    a = ap.parse_args()
    cav.banner(f"6/7 post-sim: gate-level netlist from Yosys, ICP={a.icp} OCP={a.ocp}")

    # netlist 是步驟 5 產生的，沒有就提示先合成
    netlist = cav.OUT / "synth" / f"{a.icp}x{a.ocp}" / "CONV_TOP_syn.v"
    if not netlist.exists():
        print(f"{netlist.relative_to(cav.ROOT)} not found: run "
              f"`uv run scripts/05_synth.py --configs {a.icp}x{a.ocp}` first. Skipping.")
        return
    mode = "full" if a.full else "l1" if a.l1 else "quick"
    threads = a.threads or auto_threads()
    # 每 32 列回報一次進度：4x4 netlist 大約每 10–20 秒一行，看得出來還在跑
    sim.simulate(a.icp, a.ocp, mode, cav.OUT / f"gate_{a.icp}x{a.ocp}", netlist,
                 threads=threads, progress_rows=32)


if __name__ == "__main__":
    main()
