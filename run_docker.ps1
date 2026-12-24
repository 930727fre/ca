# run_docker.ps1：Windows 版的一鍵執行（和 run_docker.sh 做一樣的事）
# 建立 Docker image，並在裡面執行 demo.sh；結果會出現在這個資料夾的 out\ 裡。
#   .\run_docker.ps1                                          完整流程（7 個步驟）
#   .\run_docker.ps1 scripts/02_rtl_sim.py --icp 2 --ocp 2    只跑某一個腳本（可以加參數）
#   $env:GATE = "0"; .\run_docker.ps1                         跳過 post-sim（QUICK / SYNTH / THREADS 同理）
# 一般使用者直接雙擊 run_docker.bat 即可。

Set-Location $PSScriptRoot                  # 不管從哪裡執行，都切到專案資料夾

# 先確認 Docker 有在跑：Docker Desktop 沒開的話，後面的指令都會失敗
docker info *> $null
if ($LASTEXITCODE -ne 0) {
    Write-Host "找不到正在執行的 Docker。請先從開始選單打開 Docker Desktop，等鯨魚圖示不再轉動後再試一次。"
    Write-Host "還沒安裝 Docker 的話，請先雙擊 install_docker_windows.bat。"
    exit 1
}

# 建立 image：第一次要下載和安裝（幾分鐘），之後會用快取（幾秒）
docker build -t conv-accel .
if ($LASTEXITCODE -ne 0) { Write-Host "docker build 失敗"; exit 1 }

# 把這個資料夾的 out\ 掛到容器的 /app/out，結果才會留在 Windows 上
New-Item -ItemType Directory -Force -Path out | Out-Null
$out = (Resolve-Path out).Path
$opts = @('--rm', '-v', "${out}:/app/out")

# 沒設定的選項用和 Linux 版相同的預設值
function Get-Opt([string]$name, [string]$default) {
    $v = [Environment]::GetEnvironmentVariable($name)
    if ([string]::IsNullOrEmpty($v)) { return $default } else { return $v }
}

if ($args.Count -gt 0) {
    # 有給參數：只跑指定的腳本（Windows 不需要改檔案擁有者，直接用 uv run）
    docker run @opts conv-accel uv run --frozen --quiet @args
} else {
    docker run @opts `
        -e "QUICK=$(Get-Opt 'QUICK' '0')" -e "SYNTH=$(Get-Opt 'SYNTH' '1')" `
        -e "GATE=$(Get-Opt 'GATE' '1')" -e "THREADS=$(Get-Opt 'THREADS' '0')" `
        conv-accel
}
exit $LASTEXITCODE
