"""步驟 5：用 Yosys 做開源邏輯合成，每種 ICP x OCP 跑一次。

Yosys 把電路對應到通用的 CMOS 閘（NAND / NOR / NOT + flip-flop）並估算電晶體數，不需要下載 PDK。
`ltp -noff` 找出最長的組合邏輯路徑有幾個閘，當作和製程無關的 critical path 指標。
合成出的 gate-level netlist 寫到 out/synth/<ICP>x<OCP>/CONV_TOP_syn.v，給步驟 6 的 post-sim 用。
  uv run scripts/05_synth.py                 # 1x1、2x2、4x4
  uv run scripts/05_synth.py --configs 4x4 8x8
"""
import argparse
import json
import re
import shutil
import subprocess
import sys
import time

import cav

DEFAULT = ["1x1", "2x2", "4x4"]

# 每種 CMOS 閘的電晶體數，和 Yosys `stat -tech cmos` 用的權重相同。
# Yosys 的估算不含非同步 reset 的 flip-flop（$_DFF_PN0_，只在 Ctrl 裡有幾十個），
# 這裡一樣當 16 個電晶體算（近似值）。
WEIGHT = {"$_NAND_": 4, "$_NOR_": 4, "$_NOT_": 2}


def transistors(cells: dict) -> int:
    """用各種閘的數量換算電晶體數。"""
    n = 0
    for k, v in cells.items():
        if "DFF" in k:
            n += 16 * v
        elif k in WEIGHT:
            n += WEIGHT[k] * v
        else:
            sys.exit(f"unexpected cell type {k} after abc -g cmos2")
    return n


def synth(icp: int, ocp: int) -> dict:
    """合成一種設定，回傳 cell 數、flip-flop 數、電晶體數、logic depth。"""
    work = cav.OUT / "synth" / f"{icp}x{ocp}"
    work.mkdir(parents=True, exist_ok=True)
    rtl = " ".join(str(p) for p in sorted((cav.ROOT / "rtl").glob("*.v")))
    # Yosys 指令：讀 RTL -> 設定 ICP/OCP -> 合成並攤平 -> 把帶 enable 的 flip-flop 拆成一般 flip-flop
    #             -> 對應到 NAND/NOR/NOT -> 統計 -> 找最長路徑 -> 寫出 netlist
    script = (f"read_verilog {rtl}; chparam -set ICP {icp} -set OCP {ocp} CONV_TOP; "
              f"synth -top CONV_TOP -flatten; dffunmap; abc -g cmos2; opt_clean; "
              f"tee -q -o {work}/stat.json stat -tech cmos -json; "
              f"tee -q -o {work}/ltp.txt ltp -noff; "
              f"write_verilog -noattr {work}/CONV_TOP_syn.v")
    t0 = time.time()
    with open(work / "yosys.log", "w") as f:
        r = subprocess.run(["yosys", "-p", script], stdout=f, stderr=subprocess.STDOUT)
    dt = time.time() - t0
    if r.returncode != 0:
        sys.exit(f"yosys failed for {icp}x{ocp}, see {work / 'yosys.log'}")
    # 從 Yosys 的輸出檔讀數字
    st = json.loads((work / "stat.json").read_text())["design"]
    cells = st["num_cells_by_type"]
    m = re.search(r"length=(\d+)", (work / "ltp.txt").read_text())
    return {"icp": icp, "ocp": ocp, "cells": st["num_cells"],
            "dff": sum(v for k, v in cells.items() if "DFF" in k),
            "transistors": transistors(cells),
            "depth": int(m.group(1)) if m else None, "seconds": round(dt, 1)}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--configs", nargs="+", default=DEFAULT, help="e.g. 1x1 2x2 4x4 8x8")
    a = ap.parse_args()
    cav.banner("5/7 synthesis, Yosys (generic CMOS gates)")
    if not shutil.which("yosys"):
        print("yosys not found: skipping synthesis (sudo apt install yosys, or use the Docker image)")
        return
    rows = []
    for c in a.configs:
        icp, ocp = map(int, c.lower().split("x"))
        print(f"synthesizing ICP={icp} OCP={ocp} ...", flush=True)
        r = synth(icp, ocp)
        rows.append(r)
        print(f"  cells {r['cells']:>9,}   flip-flops {r['dff']:>7,}   transistors {r['transistors']:>11,}"
              f"   logic depth {r['depth']} gates   ({r['seconds']} s)")
    cav.save_json(cav.OUT / "synth" / "synth.json", rows)


if __name__ == "__main__":
    main()
