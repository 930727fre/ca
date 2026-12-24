"""步驟 4：畫 datapath 的 pipeline 時序圖（課本 multi-cycle pipeline diagram 的畫法）。

照 rtl/Ctrl.v 的 valid chain 規則，一個 cycle 一個 cycle 重現換列前後的情況。
每列開頭的兩個像素組不出完整的 3x3 視窗，所以在 pipeline 裡是 bubble；
其他每推入一個像素，就會在 6 個 cycle 後輸出一個結果。
  uv run scripts/04_pipeline.py
"""
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import Rectangle

import cav

STAGES = ["WIN", "MUL", "CSUM", "TREE", "ACC", "OUT"]      # 6 級，對應 Ctrl 的 v[0]..v[5]
COLORS = ["#ddf4ff", "#b6e3ff", "#80ccff", "#54aeff", "#218bff", "#0969da"]


def main() -> None:
    cav.banner("4/7 pipeline diagram")
    cav.FIGS.mkdir(parents=True, exist_ok=True)
    # 取第 5 列最後 4 個像素 + 第 6 列前 5 個像素，剛好跨過一次換列
    row = 5
    pushes = [(row, c) for c in range(cav.PADW - 4, cav.PADW)] + [(row + 1, c) for c in range(0, 5)]

    fig, ax = plt.subplots(figsize=(11, 4.6))
    n = len(pushes)
    for i, (r, c) in enumerate(pushes):
        valid = r >= 2 and c >= 2                      # 和 Ctrl.v 相同：row>=2 且 col>=2 視窗才有效
        y = n - 1 - i
        for s, name in enumerate(STAGES):
            x = i + s                                  # 第 i 個像素在 cycle i+s 進入第 s 級
            if valid:
                ax.add_patch(Rectangle((x, y + .1), .96, .8, color=COLORS[s]))
                ax.text(x + .48, y + .5, name, ha="center", va="center", fontsize=7.5,
                        color="white" if s >= 3 else "#1f2328")
            else:
                ax.add_patch(Rectangle((x, y + .1), .96, .8, facecolor="#f6f8fa", edgecolor="#d1d9e0",
                                       hatch="//", lw=.6))
        label = f"push row {r} col {c}" + ("" if valid else "  (bubble)")
        ax.text(-.2, y + .5, label, ha="right", va="center", fontsize=8,
                color="#1f2328" if valid else "#8c959f")
    ax.set_xlim(-6.2, n + len(STAGES))
    ax.set_ylim(-.2, n + .2)
    ax.set_xticks([i + .48 for i in range(n + len(STAGES) - 1)])
    ax.set_xticklabels([f"t{i}" for i in range(n + len(STAGES) - 1)], fontsize=7)
    ax.set_yticks([])
    for sp in ("left", "right", "top"):
        ax.spines[sp].set_visible(False)
    ax.set_xlabel("clock cycle")
    eff = (cav.W * cav.W) / cav.NPAD
    ax.set_title(f"6-stage datapath: 1 output pixel / cycle, 2 bubbles per row  "
                 f"-> {cav.NPIX:,} outputs in {cav.NPAD:,} pushes ({100*eff:.1f}%)", fontsize=10)
    fig.tight_layout(); fig.savefig(cav.FIGS / "pipeline.png", dpi=130); plt.close(fig)
    print(f"wrote {(cav.FIGS / 'pipeline.png').relative_to(cav.ROOT)}")


if __name__ == "__main__":
    main()
