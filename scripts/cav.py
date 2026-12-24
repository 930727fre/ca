"""所有腳本共用的設定與小工具：路徑、常數、讀資料、讀寫 BMP、checksum 比對。"""
from __future__ import annotations

import json
import shutil
import subprocess
from pathlib import Path

import numpy as np

# ---- 路徑：全部以專案根目錄為基準，所以在哪個資料夾執行腳本都可以 ----
ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "data"        # 輸入圖片、weight、bias、golden checksum
OUT = ROOT / "out"          # 所有產出
FIGS = OUT / "figs"         # 所有圖
BUILD = ROOT / "build"      # Verilator 編譯出來的執行檔

# ---- 問題的大小 ----
W = 224                     # 影像寬高
PADW = W + 2                # 外圍補一圈 0 之後的寬高
NPIX = W * W                # 每個 channel 50176 個輸出像素
NPAD = PADW * PADW          # 每個 pass 要推入 51076 個像素
OCH = 64                    # conv1_1 和 conv1_2 都有 64 個輸出 channel
LAYER_ICH = {1: 3, 2: 64}   # 每層的輸入 channel 數
LAYER_SHIFT = {1: 4, 2: 7}  # 8-bit 輸出 = dout[shift+7 : shift]（作業規定的量化方式）

# RTL 實測（testbench 的 STAT 行）：一個 pass = 推入 NPAD 個像素 + pipeline 填滿與收尾
CYCLES_PER_PASS = 51083
CLOCK_GHZ = 1.0             # 原本 HW5 合成後的 netlist 在 1.0 ns 下通過 post-sim


def read_hex16(path: Path) -> np.ndarray:
    """讀 16-bit 十六進位文字檔（一行一個數），轉成有號整數。"""
    v = np.array([int(x, 16) for x in path.read_text().split()], dtype=np.int64)
    return np.where(v >= 0x8000, v - 0x10000, v)        # 二補數：>= 0x8000 的是負數


def load_weights(layer: int) -> tuple[np.ndarray, np.ndarray]:
    """回傳 kernel [輸出ch, 輸入ch, 3, 3] 和 bias [輸出ch]，都是 int64。"""
    ich = LAYER_ICH[layer]
    k = read_hex16(DATA / f"conv{layer}_kernel_hex.txt").reshape(OCH, ich, 3, 3)
    b = read_hex16(DATA / f"conv{layer}_bias_hex.txt")
    return k, b


def bmp_header() -> bytes:
    """輸入圖片的 54 byte BMP 檔頭；輸出的圖沿用同一個檔頭（和 testbench 一樣）。"""
    return (DATA / "cat224.bmp").read_bytes()[:54]


def load_input() -> np.ndarray:
    """讀 cat224.bmp，回傳 [3, 224, 224] uint8；channel 0 = B（和 testbench 同順序），第一列在最上面。"""
    raw = np.frombuffer((DATA / "cat224.bmp").read_bytes()[54:], dtype=np.uint8)
    img = raw.reshape(W, W, 3)[::-1]          # BMP 的列是由下往上存的，翻回來
    return np.ascontiguousarray(img.transpose(2, 0, 1))


def write_gray_bmp(path: Path, img: np.ndarray, header: bytes) -> None:
    """寫 24-bit 灰階 BMP，byte 排列和 testbench 寫的完全一樣（所以 checksum 可以直接比）。"""
    rgb = np.repeat(img[::-1, :, None], 3, axis=2).astype(np.uint8)   # 由下往上、R=G=B
    path.write_bytes(header + rgb.tobytes())


def read_gray_bmp(path: Path) -> np.ndarray:
    """讀灰階 BMP，回傳 [224, 224] uint8。"""
    raw = np.frombuffer(path.read_bytes()[54:], dtype=np.uint8)
    return raw.reshape(W, W, 3)[::-1, :, 0].copy()


def bmp_name(layer: int, ch: int) -> str:
    """輸出圖片的檔名，和原本作業的命名相同。"""
    return f"layer1/cat_VGG{ch}.bmp" if layer == 1 else f"layer2/conv2_cat_VGG{ch}.bmp"


# ---------------------------------------------------------------- POSIX cksum（和 cksum 指令的結果一樣）
def _crc_table() -> list[int]:
    """CRC-32（多項式 0x04C11DB7，不反轉）的查表。"""
    t = []
    for i in range(256):
        c = i << 24
        for _ in range(8):
            c = ((c << 1) ^ 0x04C11DB7) if c & 0x80000000 else (c << 1)
        t.append(c & 0xFFFFFFFF)
    return t


_TABLE = None


def cksum(path: Path) -> str:
    """回傳 '<crc> <檔案大小>'，跟 `cksum 檔案` 一樣。有系統的 cksum 指令就用它（比較快）。"""
    if shutil.which("cksum"):
        out = subprocess.run(["cksum", str(path)], capture_output=True, text=True, check=True).stdout
        a, b = out.split()[:2]
        return f"{a} {b}"
    # 沒有 cksum 指令時用 Python 自己算
    global _TABLE
    _TABLE = _TABLE or _crc_table()
    data = path.read_bytes()
    crc = 0
    for byte in data:
        crc = ((crc << 8) & 0xFFFFFFFF) ^ _TABLE[((crc >> 24) ^ byte) & 0xFF]
    n = len(data)
    while n:                                  # POSIX cksum 最後還要把檔案長度也算進去
        crc = ((crc << 8) & 0xFFFFFFFF) ^ _TABLE[((crc >> 24) ^ (n & 0xFF)) & 0xFF]
        n >>= 8
    return f"{(~crc) & 0xFFFFFFFF} {len(data)}"


def golden_cksums() -> dict[str, str]:
    """讀原本作業的 golden checksum：檔名 -> '<crc> <大小>'。"""
    d = {}
    for line in (DATA / "golden.cksum").read_text().split("\n"):
        if line.strip():
            a, b, name = line.split()
            d[name] = f"{a} {b}"
    return d


def compare_folder(folder: Path, names: list[str]) -> tuple[int, list[str]]:
    """比對資料夾裡的圖和 golden；回傳（相同的張數, 不同或缺少的檔名清單）。"""
    gold = golden_cksums()
    bad = [n for n in names if not (folder / n).exists() or cksum(folder / n) != gold[n]]
    return len(names) - len(bad), bad


def save_json(path: Path, obj) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(obj, indent=2))


def load_json(path: Path):
    """讀 JSON；檔案不存在就回傳 None（代表那個步驟還沒跑）。"""
    return json.loads(path.read_text()) if path.exists() else None


def banner(text: str) -> None:
    """印出每個步驟的標題列。"""
    print(f"\n==== {text} " + "=" * max(0, 60 - len(text)))
