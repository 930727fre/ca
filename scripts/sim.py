"""Verilator 編譯與模擬的共用函式，02_rtl_sim.py（RTL）和 06_gate_sim.py（netlist）都用這裡。"""
from __future__ import annotations

import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

import cav


def build(icp: int, ocp: int, netlist: Path | None = None, threads: int = 1) -> Path:
    """編譯 testbench + RTL（或 testbench + netlist），回傳執行檔路徑。

    原始檔都沒有比執行檔新的話，直接沿用上次編譯好的執行檔。
    """
    # 每種設定編到各自的資料夾，例如 build/v_4x4、build/v_4x4_gate_t4
    tag = f"{icp}x{ocp}" + ("_gate" if netlist else "") + (f"_t{threads}" if threads > 1 else "")
    exe = cav.BUILD / f"v_{tag}" / "simv"
    dut = [netlist] if netlist else sorted((cav.ROOT / "rtl").glob("*.v"))
    srcs = [cav.ROOT / "tb" / "tb_conv.sv", *dut]
    if exe.exists() and exe.stat().st_mtime > max(s.stat().st_mtime for s in srcs):
        print(f"reuse {exe.relative_to(cav.ROOT)} (already compiled)")
        return exe

    # 組 Verilator 指令：--binary 直接產生執行檔，--timing 支援 testbench 裡的 # 延遲和 @ 事件
    cav.BUILD.mkdir(exist_ok=True)
    cmd = ["verilator", "--binary", "--timing", "-j", "0", "-Wno-fatal", "-Wno-lint", "-Wno-style",
           f"-DICP={icp}", f"-DOCP={ocp}", "--top-module", "tb_CONV_TOP",
           "-Mdir", str(exe.parent), "-o", "simv"]
    if netlist:
        cmd.append("-DNETLIST")                 # testbench 改接 netlist（不傳 parameter）
    if threads > 1:
        cmd += ["--threads", str(threads)]      # 多執行緒模擬
    cmd += [str(s) for s in srcs]

    what = "gate-level netlist" if netlist else "RTL"
    hint = "5-15 min for the 4x4 netlist" if netlist else "about 20 s"
    print(f"verilator: compiling {what} ICP={icp} OCP={ocp}"
          f"{f', {threads} threads' if threads > 1 else ''} ({hint}) ...", flush=True)
    log = cav.BUILD / f"v_{tag}.log"
    t0 = time.time()
    # 在背景編譯，每 30 秒印一次「還在編譯」，讓人知道沒有當掉
    with open(log, "w") as f:
        p = subprocess.Popen(cmd, stdout=f, stderr=subprocess.STDOUT)
        while p.poll() is None:
            time.sleep(1)
            el = int(time.time() - t0)
            if el and el % 30 == 0:
                print(f"  still compiling ... {el} s", flush=True)
    if p.returncode != 0 or not exe.exists():
        sys.exit(f"Verilator build failed, see {log}")
    print(f"  compiled in {time.time() - t0:.0f} s")
    return exe


def run(exe: Path, workdir: Path, args: list[str]) -> str:
    """執行模擬，一邊把進度行即時印出來，一邊把完整輸出存進 sim.log；回傳完整輸出。"""
    for d in ("layer1", "layer2"):
        (workdir / d).mkdir(parents=True, exist_ok=True)   # testbench 會把圖寫到這兩個資料夾
    lines = []
    with open(workdir / "sim.log", "a") as log:
        p = subprocess.Popen([str(exe), f"+DATA={cav.DATA}", *args], cwd=workdir,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, bufsize=1)
        for line in p.stdout:
            log.write(line)
            lines.append(line)
            s = line.strip()
            # 只把進度和錯誤印到畫面上，統計表等最後由 simulate() 整理
            if s.startswith(("layer", "ERROR", "FAIL")) or "row" in s:
                print("  " + s, flush=True)
        p.wait()
    return "".join(lines)


def parse_stats(text: str) -> list[dict]:
    """把 testbench 的 STAT 行（key=value）解析成 dict，每層一個。"""
    return [{k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", line)}
            for line in text.splitlines() if line.startswith("STAT ")]


def simulate(icp: int, ocp: int, mode: str, workdir: Path, netlist: Path | None = None,
             threads: int = 1, progress_rows: int = 0) -> dict:
    """編譯、執行、把輸出圖片跟 golden checksum 比對，印出並存下摘要。

    mode  "l1"    : 只跑 layer 1 的第 0 組輸出（ICP >= 3 時只有一個 pass）
          "quick" : layer 1 和 layer 2 各跑第 0 組（layer 2 的輸入讀 golden model 的 layer-1 圖）
          "full"  : 兩層全部 128 個輸出 channel
    progress_rows > 0 時，testbench 每推入這麼多列像素就回報一次進度（gate-level 很慢時用）。
    """
    if 64 % ocp:
        sys.exit("OCP must divide 64")
    if not shutil.which("verilator"):
        print("verilator not found: skipping (sudo apt install verilator, or use the Docker image)")
        return {}
    exe = build(icp, ocp, netlist, threads)
    if workdir.exists():
        shutil.rmtree(workdir)                  # 清掉上次的結果，避免比對到舊圖
    extra = [f"+PROGRESS={progress_rows}"] if progress_rows else []
    t0 = time.time()

    if mode == "l1":
        print("simulating output group 0 of layer 1 ...", flush=True)
        text = run(exe, workdir, ["+ONLY_LAYER=1", "+ONLY_GROUP=0", *extra])
        names = [cav.bmp_name(1, c) for c in range(ocp)]
        n_runs = 1
    elif mode == "quick":
        gold_l1 = cav.OUT / "golden" / "layer1"
        if not (gold_l1 / "cat_VGG63.bmp").exists():
            sys.exit("run scripts/01_golden.py first (the quick layer-2 run reads its layer-1 images)")
        print("simulating output group 0 of each layer ...", flush=True)
        text = run(exe, workdir, ["+ONLY_LAYER=1", "+ONLY_GROUP=0", *extra])
        text += run(exe, workdir, ["+ONLY_LAYER=2", "+ONLY_GROUP=0", f"+L1_BMP={gold_l1}", *extra])
        names = [cav.bmp_name(1, c) for c in range(ocp)] + [cav.bmp_name(2, c) for c in range(ocp)]
        n_runs = 2
    else:
        print("simulating all 64 + 64 output channels ...", flush=True)
        text = run(exe, workdir, extra)
        names = [cav.bmp_name(l, c) for l in (1, 2) for c in range(64)]
        n_runs = 1
    dt = time.time() - t0

    # 三個檢查都要過：testbench 自我檢查、沒有 FAIL、每張圖都和 golden 一樣
    stats = parse_stats(text)
    tb_pass = text.count("ALL PASS") == n_runs and "FAIL" not in text
    ok, bad = cav.compare_folder(workdir, names)
    for s in stats:
        acc = s["in"] + s["wgt"] + s["bias"] + s["prd"] + s["pwr"] + s["out"]
        print(f"layer {s['layer']}: {s['och']:2d} channels, {s['passes']:4d} passes, {s['cycles']:>11,} cycles,"
              f" memory accesses {acc:>12,}")
    print(f"testbench self-check : {'PASS' if tb_pass else 'FAIL'}")
    print(f"images same as golden: {ok}/{len(names)}   ({dt:.1f} s)")
    result = {"icp": icp, "ocp": ocp, "mode": mode, "quick": mode != "full", "netlist": bool(netlist),
              "threads": threads, "layers": stats, "tb_pass": tb_pass, "images_ok": ok,
              "images": len(names), "seconds": round(dt, 1)}
    cav.save_json(workdir / "stats.json", result)
    if bad or not tb_pass:
        sys.exit("simulation FAILED")
    return result
