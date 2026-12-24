#!/usr/bin/env bash
# 建立 Docker image，並在裡面執行；結果會出現在主機的 ./out 資料夾。
#   ./run_docker.sh                                   完整流程（7 個步驟）
#   ./run_docker.sh scripts/02_rtl_sim.py --icp 2 --ocp 2   只跑某一個腳本（可以加參數）
#   QUICK=1   ./run_docker.sh     pre-sim 只跑一部分
#   SYNTH=0   ./run_docker.sh     跳過合成和 post-sim
#   GATE=0    ./run_docker.sh     只跳過 post-sim
#   THREADS=4 ./run_docker.sh     post-sim 指定執行緒數（預設自動）
set -euo pipefail
cd "$(dirname "$0")"
docker build -t conv-accel .            # 第一次要下載和安裝，之後會用快取（幾秒）
mkdir -p out
# -v：把主機的 ./out 掛到容器的 /app/out，結果才會留在主機上
# HOST_UID / HOST_GID：最後把檔案擁有者改回目前的使用者（容器裡是 root 建立的）
OPTS=(--rm -v "$PWD/out:/app/out" -e HOST_UID="$(id -u)" -e HOST_GID="$(id -g)")
if [ $# -gt 0 ]; then
    # 有給參數：只跑指定的腳本，跑完一樣把擁有者改回來
    docker run "${OPTS[@]}" conv-accel bash -c \
        'uv run --frozen --quiet "$@"; rc=$?; chown -R "$HOST_UID:$HOST_GID" out; exit $rc' bash "$@"
else
    docker run "${OPTS[@]}" \
        -e QUICK="${QUICK:-0}" -e SYNTH="${SYNTH:-1}" -e GATE="${GATE:-1}" -e THREADS="${THREADS:-0}" \
        conv-accel
fi
