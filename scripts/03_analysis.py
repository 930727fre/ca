"""步驟 3：效能 / 記憶體存取模型，以及 ICP x OCP 的 design space sweep。

模型用和 testbench 一樣的方式計算 pass 數、cycle 數和記憶體存取次數。
先拿它跟 out/rtl_*/stats.json 裡的 RTL 實測計數器比對（應該完全一致），
確認可信之後，再用它掃過那些一個一個模擬會很花時間的設定。
  uv run scripts/03_analysis.py
"""
import math

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

import cav

CONFIGS = [(1, 1), (2, 2), (4, 1), (1, 4), (4, 4), (8, 8), (16, 16)]   # 要掃的 (ICP, OCP)
DIAG = [(1, 1), (2, 2), (4, 4), (8, 8), (16, 16)]                     # ICP = OCP 的對角線
DDR4_GBS = 25.6          # 一條 DDR4-3200 通道的頻寬，畫圖時當參考線


def layer_model(icp: int, ocp: int, layer: int) -> dict:
    """一層的 pass 數、cycle 數、各種記憶體存取次數（計法和 testbench 的計數器相同）。"""
    ich = cav.LAYER_ICH[layer]
    in_passes = math.ceil(ich / icp)            # 每組輸出要幾個 pass 才能吃完所有輸入 channel
    groups = cav.OCH // ocp                     # 64 個輸出 channel 分成幾組
    passes = groups * in_passes
    return {
        "layer": layer, "passes": passes,
        "cycles": passes * cav.CYCLES_PER_PASS,
        "in": groups * ich * cav.NPAD,                       # 有 LineBuffer：每個像素每個 pass 只讀一次
        "wgt": cav.OCH * ich * 9,
        "bias": cav.OCH,
        "prd": cav.OCH * (in_passes - 1) * cav.NPIX,         # pass 之間要把 partial sum 讀回來 ...
        "pwr": cav.OCH * (in_passes - 1) * cav.NPIX,         # ... 和寫出去（第一個 / 最後一個 pass 不用）
        "out": cav.OCH * cav.NPIX,
        "macs": cav.OCH * ich * 9 * cav.NPIX,                # 真正有用的乘加次數
        "naive_in": cav.OCH * ich * 9 * cav.NPIX,            # 沒有任何重用：每次乘加都自己去讀像素
    }


def config_model(icp: int, ocp: int) -> dict:
    """一種 (ICP, OCP) 設定跑完兩層的總結：速度、使用率、記憶體存取、頻寬需求。"""
    ls = [layer_model(icp, ocp, l) for l in (1, 2)]
    mults = 9 * icp * ocp
    cyc = sum(l["cycles"] for l in ls)
    macs = sum(l["macs"] for l in ls)
    acc = {k: sum(l[k] for l in ls) for k in ("in", "wgt", "bias", "prd", "pwr", "out", "naive_in")}
    # layer 2 中間的 pass 每個 cycle 要搬的 byte 數：ICP 個 8-bit 像素進來，OCP 個 36-bit partial sum 一讀一寫
    bw = icp * 1 + ocp * 4.5 * 2
    return {"icp": icp, "ocp": ocp, "mults": mults, "cycles": cyc, "ms": cyc / (cav.CLOCK_GHZ * 1e6),
            "util": macs / (mults * cyc), "macs": macs, "bytes_per_cycle": bw,
            "linebuf_bits": icp * (2 * cav.PADW + 3) * 9, "layers": ls, **acc}


def check_against_rtl() -> list[str]:
    """拿模型跟每一個完整的 RTL 模擬結果比對，回傳比對結果的文字。"""
    lines = []
    for f in sorted(cav.OUT.glob("rtl_*/stats.json")):
        s = cav.load_json(f)
        if s.get("quick"):                      # 只跑一部分的結果沒辦法比總數，跳過
            continue
        for meas in s["layers"]:
            m = layer_model(s["icp"], s["ocp"], meas["layer"])
            keys = ["passes", "in", "wgt", "prd", "pwr", "out"]
            same = all(m[k] == meas[k] for k in keys)
            dc = meas["cycles"] - m["cycles"]
            lines.append(f"ICP={s['icp']} OCP={s['ocp']} layer {meas['layer']}: accesses "
                         f"{'match' if same else 'DIFFER'}, cycles RTL {meas['cycles']:,} vs model {m['cycles']:,}"
                         f" (diff {dc})")
    return lines


def fig_speedup(rows):
    """左：加速比 vs 乘法器數量（對數座標）；右：乘法器使用率。"""
    d = [r for r in rows if (r["icp"], r["ocp"]) in DIAG]
    base = d[0]["cycles"]
    x = [r["mults"] for r in d]
    fig, ax = plt.subplots(1, 2, figsize=(10.5, 3.8))
    ax[0].plot(x, [base / r["cycles"] for r in d], "o-", color="#0969da", label="this design")
    ax[0].plot(x, [m / 9 for m in x], "--", color="#8c959f", label="ideal (linear)")
    for r in d:
        ax[0].annotate(f"{r['icp']}x{r['ocp']}", (r["mults"], base / r["cycles"]),
                       textcoords="offset points", xytext=(4, -12), fontsize=8)
    ax[0].set_xscale("log", base=2); ax[0].set_yscale("log", base=2)
    ax[0].set_xlabel("multipliers (9 x ICP x OCP)"); ax[0].set_ylabel("speedup vs 1x1")
    ax[0].legend(frameon=False); ax[0].grid(alpha=.3)
    ax[1].bar([f"{r['icp']}x{r['ocp']}" for r in d], [100 * r["util"] for r in d], color="#0969da")
    for i, r in enumerate(d):
        ax[1].text(i, 100 * r["util"] + 1, f"{100*r['util']:.1f}%", ha="center", fontsize=8)
    ax[1].set_ylim(0, 110); ax[1].set_ylabel("multiplier utilization (%)"); ax[1].set_xlabel("ICP x OCP")
    fig.tight_layout(); fig.savefig(cav.FIGS / "sweep_speedup.png", dpi=130); plt.close(fig)


def fig_traffic(rows):
    """各設定的記憶體存取量，依種類堆疊：看出 ICP 和 OCP 的影響不對稱。"""
    sel = [r for r in rows if (r["icp"], r["ocp"]) in [(1, 1), (4, 1), (1, 4), (4, 4), (16, 16)]]
    lab = [f"{r['icp']}x{r['ocp']}" for r in sel]
    parts = [("input reads", "in", "#0969da"), ("psum reads", "prd", "#bf8700"),
             ("psum writes", "pwr", "#d1242f"), ("output writes", "out", "#57606a")]
    fig, ax = plt.subplots(figsize=(7.6, 3.8))
    bottom = [0] * len(sel)
    for name, k, c in parts:
        v = [r[k] / 1e6 for r in sel]
        ax.bar(lab, v, bottom=bottom, label=name, color=c)
        bottom = [b + x for b, x in zip(bottom, v)]
    for i, b in enumerate(bottom):
        ax.text(i, b + 30, f"{b:,.0f}M", ha="center", fontsize=8)
    ax.set_ylabel("memory accesses, both layers (millions)"); ax.set_xlabel("ICP x OCP")
    ax.legend(frameon=False, fontsize=8); ax.grid(axis="y", alpha=.3)
    fig.tight_layout(); fig.savefig(cav.FIGS / "sweep_traffic.png", dpi=130); plt.close(fig)


def fig_reuse(r44):
    """有 LineBuffer vs 完全沒有重用時，輸入像素的讀取次數。"""
    naive = r44["naive_in"] / 1e6
    lb = r44["in"] / 1e6
    fig, ax = plt.subplots(figsize=(6.8, 2.6))
    ax.barh(["no reuse\n(fetch per MAC)", "line buffer\n(this design)"], [naive, lb], color=["#8c959f", "#0969da"])
    ax.text(naive, 0, f" {naive:,.0f}M", va="center", fontsize=9)
    ax.text(lb, 1, f" {lb:,.0f}M  ({naive/lb:.0f}x fewer)", va="center", fontsize=9)
    ax.set_xlabel("input pixel reads, both layers (millions), ICP=OCP=4")
    ax.set_xlim(0, naive * 1.25); ax.grid(axis="x", alpha=.3)
    fig.tight_layout(); fig.savefig(cav.FIGS / "reuse.png", dpi=130); plt.close(fig)


def fig_bandwidth(rows):
    """在 1 GHz 下需要的記憶體頻寬，和一條 DDR4 通道比較（memory wall）。"""
    d = [r for r in rows if (r["icp"], r["ocp"]) in DIAG]
    fig, ax = plt.subplots(figsize=(7.2, 3.6))
    x = [r["mults"] for r in d]
    y = [r["bytes_per_cycle"] * cav.CLOCK_GHZ for r in d]
    ax.plot(x, y, "o-", color="#d1242f", label="needed at 1 GHz")
    ax.axhline(DDR4_GBS, color="#8c959f", ls="--")
    ax.text(x[0], DDR4_GBS * 1.12, f"one DDR4-3200 channel = {DDR4_GBS} GB/s", fontsize=8, color="#57606a")
    for r, yy in zip(d, y):
        ax.annotate(f"{r['icp']}x{r['ocp']}: {yy:.0f}", (r["mults"], yy), textcoords="offset points",
                    xytext=(5, -11), fontsize=8)
    ax.set_xscale("log", base=2); ax.set_yscale("log")
    ax.set_xlabel("multipliers"); ax.set_ylabel("memory bandwidth (GB/s)")
    ax.grid(alpha=.3); ax.legend(frameon=False, loc="lower right")
    fig.tight_layout(); fig.savefig(cav.FIGS / "bandwidth.png", dpi=130); plt.close(fig)


def main() -> None:
    cav.banner("3/7 performance model and ICP x OCP sweep")
    cav.FIGS.mkdir(parents=True, exist_ok=True)
    # ---- 先驗證模型：跟 RTL 實測比對 ----
    checks = check_against_rtl()
    print("model vs RTL counters:" if checks else "no full RTL run found, model not cross-checked")
    for c in checks:
        print("  " + c)

    # ---- 再用模型掃過所有設定，印成表 ----
    rows = [config_model(i, o) for i, o in CONFIGS]
    print(f"\n{'ICP x OCP':>9} {'mults':>6} {'cycles':>12} {'ms@1GHz':>8} {'speedup':>8} {'util':>6}"
          f" {'mem acc (M)':>11} {'GB/s':>6}")
    base = rows[0]["cycles"]
    for r in rows:
        tot = r["in"] + r["wgt"] + r["bias"] + r["prd"] + r["pwr"] + r["out"]
        print(f"{r['icp']:>4} x {r['ocp']:<3} {r['mults']:>6} {r['cycles']:>12,} {r['ms']:>8.2f}"
              f" {base / r['cycles']:>8.1f} {100*r['util']:>5.1f}% {tot/1e6:>11,.0f} {r['bytes_per_cycle']:>6.0f}")

    # ---- 畫圖、存結果 ----
    fig_speedup(rows)
    fig_traffic(rows)
    fig_reuse(config_model(4, 4))
    fig_bandwidth(rows)
    cav.save_json(cav.OUT / "analysis.json", {"checks": checks, "rows": rows})
    print(f"\nfigures in {cav.FIGS.relative_to(cav.ROOT)}/")


if __name__ == "__main__":
    main()
