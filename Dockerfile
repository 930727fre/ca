# Ubuntu 24.04 + Verilator + Yosys + uv。用 ./run_docker.sh 建立並執行。
FROM ubuntu:24.04

# 安裝時不要跳出互動問題；uv 用系統的 Python 3.12，不另外下載
ENV DEBIAN_FRONTEND=noninteractive \
    UV_LINK_MODE=copy \
    UV_PYTHON_DOWNLOADS=never \
    MPLCONFIGDIR=/tmp/matplotlib

# Verilator（模擬）、Yosys（合成）、g++ 和 make（Verilator 要用來編譯 C++）
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
        verilator yosys g++ make python3 ca-certificates \
 && rm -rf /var/lib/apt/lists/*

# uv：Python 套件管理工具，固定版本
COPY --from=ghcr.io/astral-sh/uv:0.11.32 /uv /uvx /bin/

WORKDIR /app
# 先只複製套件清單並安裝，之後只改程式碼時這一層會用快取，不用重裝
COPY pyproject.toml uv.lock .python-version ./
RUN uv sync --frozen

# 再複製全部程式碼
COPY . .
# 用 bash 呼叫：從 Windows 建立 image 時，檔案不一定保有 Linux 的執行權限
CMD ["bash", "demo.sh"]
