"""步驟 1：Python golden model，計算 conv1_1 + conv1_2（結果和硬體逐 bit 相同）。

用 numpy 跑完兩層，寫出 128 張輸出 BMP，跟原本作業 golden model 的 checksum 比對，
再畫輸入圖和 feature map 的圖。
  uv run scripts/01_golden.py
"""
import time

import matplotlib
matplotlib.use("Agg")                   # 不開視窗，直接存檔（Docker 裡沒有螢幕）
import matplotlib.pyplot as plt
import numpy as np

import cav


def conv_layer(x: np.ndarray, layer: int) -> np.ndarray:
    """x: [輸入ch, 224, 224] uint8 -> 8-bit 輸出 [64, 224, 224]，算法和 CONV_TOP 完全相同。

    乘加用 float64 的矩陣乘法來做：每個乘積和部分和都是整數，而且遠小於 2**53，
    所以 float64 可以精確表示，結果和整數運算一模一樣，速度卻快很多（可以用 BLAS）。
    """
    k, b = cav.load_weights(layer)
    ich = x.shape[0]
    p = np.pad(x.astype(np.float64), ((0, 0), (1, 1), (1, 1)))   # 外圍補一圈 0

    # im2col：把每個輸出像素需要的 ich*9 個輸入排成一列，卷積就變成一次矩陣乘法
    # 第 (c, i, j) 欄 = channel c 在視窗位置 (i, j) 的像素
    cols = np.empty((cav.NPIX, ich * 9))
    for c in range(ich):
        for i in range(3):
            for j in range(3):
                cols[:, (c * 3 + i) * 3 + j] = p[c, i:i + cav.W, j:j + cav.W].reshape(-1)

    acc = cols @ k.reshape(cav.OCH, -1).T.astype(np.float64)       # [NPIX, 64] 的乘加結果
    acc = np.rint(acc).astype(np.int64) + b[None, :]                # 轉回整數，加 bias
    acc = np.maximum(acc, 0)                                        # ReLU
    out = (acc >> cav.LAYER_SHIFT[layer]) & 0xFF                    # 取和 testbench 一樣的 8 個 bit
    return out.T.reshape(cav.OCH, cav.W, cav.W).astype(np.uint8)


def feature_grid(maps: np.ndarray, title: str, path) -> None:
    """把 64 張 feature map 排成 8x8 的縮圖牆。"""
    fig, axes = plt.subplots(8, 8, figsize=(9, 9.6))
    for i, ax in enumerate(axes.flat):
        ax.imshow(maps[i], cmap="gray", vmin=0, vmax=255)
        ax.set_xticks([]); ax.set_yticks([])
        ax.set_title(str(i), fontsize=7, pad=1.5)
    fig.suptitle(title, fontsize=13)
    fig.tight_layout(rect=(0, 0, 1, 0.97))
    fig.savefig(path, dpi=110)
    plt.close(fig)


def main() -> None:
    cav.banner("1/7 Python golden model")
    out = cav.OUT / "golden"
    for d in ("layer1", "layer2"):
        (out / d).mkdir(parents=True, exist_ok=True)
    cav.FIGS.mkdir(parents=True, exist_ok=True)
    hdr = cav.bmp_header()

    # ---- 計算兩層：layer 1 的 8-bit 輸出直接當 layer 2 的輸入 ----
    x = cav.load_input()
    t0 = time.time()
    l1 = conv_layer(x, 1)
    l2 = conv_layer(l1, 2)
    dt = time.time() - t0
    print(f"conv1_1 + conv1_2 in {dt:.1f} s  ({(64*3 + 64*64) * 9 * cav.NPIX / 1e9:.2f} G MAC)")

    # ---- 寫出 128 張 BMP，跟原本作業的 golden checksum 比對 ----
    names = []
    for layer, maps in ((1, l1), (2, l2)):
        for ch in range(cav.OCH):
            n = cav.bmp_name(layer, ch)
            cav.write_gray_bmp(out / n, maps[ch], hdr)
            names.append(n)
    ok, bad = cav.compare_folder(out, names)
    print(f"same as the original golden checksums: {ok}/{len(names)}")
    for n in bad[:5]:
        print("  DIFF", n)

    # ---- 畫圖：輸入、兩層的 feature map 縮圖牆、簡報用的三格對照 ----
    rgb = x[::-1].transpose(1, 2, 0)          # B,G,R -> R,G,B 才能正常顯示顏色
    fig, ax = plt.subplots(figsize=(3.2, 3.2))
    ax.imshow(rgb); ax.axis("off")
    fig.tight_layout(); fig.savefig(cav.FIGS / "input.png", dpi=120); plt.close(fig)
    feature_grid(l1, "conv1_1 output: 64 feature maps (8-bit)", cav.FIGS / "layer1_grid.png")
    feature_grid(l2, "conv1_2 output: 64 feature maps (8-bit)", cav.FIGS / "layer2_grid.png")

    fig, axes = plt.subplots(1, 3, figsize=(9.6, 3.4))
    axes[0].imshow(rgb); axes[0].set_title("input 224x224x3")
    axes[1].imshow(l1[3], cmap="gray"); axes[1].set_title("conv1_1, channel 3")
    axes[2].imshow(l2[10], cmap="gray"); axes[2].set_title("conv1_2, channel 10")
    for a in axes:
        a.axis("off")
    fig.tight_layout(pad=1.2); fig.savefig(cav.FIGS / "pipeline_io.png", dpi=120); plt.close(fig)

    cav.save_json(out / "result.json", {"images_ok": ok, "images": len(names), "seconds": dt})
    if bad:
        raise SystemExit("golden model does not match the original checksums")


if __name__ == "__main__":
    main()
