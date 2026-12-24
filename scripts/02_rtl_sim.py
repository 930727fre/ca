"""步驟 2：pre-sim，用 Verilator 模擬 RTL（開源，取代 VCS）。

  uv run scripts/02_rtl_sim.py                    # ICP=4 OCP=4（原本的設計），全部 128 張，約 1 分鐘
  uv run scripts/02_rtl_sim.py --quick            # 每層只跑一組，幾秒鐘
  uv run scripts/02_rtl_sim.py --icp 2 --ocp 2    # 任意平行度（OCP 要整除 64）

輸出的圖會跟原本作業的 golden checksum 比對；testbench 的計數器（cycle 數、記憶體存取次數）
存到 out/rtl_<ICP>x<OCP>/stats.json，給後面的步驟用。
"""
import argparse

import cav
import sim


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--icp", type=int, default=4)
    ap.add_argument("--ocp", type=int, default=4)
    ap.add_argument("--quick", action="store_true", help="one output group of each layer only")
    a = ap.parse_args()
    cav.banner(f"2/7 pre-sim: RTL with Verilator, ICP={a.icp} OCP={a.ocp}")
    # 實際的編譯、執行、比對都在 sim.py
    sim.simulate(a.icp, a.ocp, "quick" if a.quick else "full", cav.OUT / f"rtl_{a.icp}x{a.ocp}")


if __name__ == "__main__":
    main()
