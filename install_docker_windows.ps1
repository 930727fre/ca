# install_docker_windows.ps1：在 Windows 上安裝 Docker Desktop
# 依照 Docker 官方文件的指令列安裝方式，用「個人安裝模式」（per-user，不需要系統管理員權限）。
# 官方文件：https://docs.docker.com/desktop/setup/install/windows-install/
# 用法：雙擊 install_docker_windows.bat（它會用正確的參數呼叫這個腳本）

$ProgressPreference = 'SilentlyContinue'    # 關掉下載進度條：PowerShell 5 的進度條會讓下載慢很多倍

function Pause-Exit([int]$code) {
    Write-Host ""
    Read-Host "按 Enter 關閉視窗"
    exit $code
}

# ---- 1. 已經裝過 Docker 就不用再裝 ----
Write-Host "=== 1/3 檢查 Docker 是否已安裝 ==="
if (Get-Command docker -ErrorAction SilentlyContinue) {
    docker --version
    Write-Host "Docker 已經安裝好了，不需要再安裝。"
    Write-Host "請確認 Docker Desktop 已經開啟（工作列有鯨魚圖示），接著執行 run_docker.bat。"
    Pause-Exit 0
}

# ---- 2. Docker Desktop 需要 WSL 2（Windows 內建的 Linux 子系統）----
Write-Host "=== 2/3 檢查 WSL 2 ==="
$wslOk = $false
try {
    wsl --version *> $null                  # 新版 WSL 才有 --version；沒有或太舊會失敗
    if ($LASTEXITCODE -eq 0) { $wslOk = $true }
} catch { $wslOk = $false }
if (-not $wslOk) {
    Write-Host ""
    Write-Host "這台電腦還沒有 WSL 2（或版本太舊）。請照下面做，完成後再雙擊一次 install_docker_windows.bat："
    Write-Host "  1. 在開始選單搜尋 PowerShell，按右鍵選「以系統管理員身分執行」"
    Write-Host "  2. 輸入： wsl --install --no-distribution"
    Write-Host "     （如果已經有舊版 WSL，改輸入： wsl --update）"
    Write-Host "  3. 完成後重新開機"
    Pause-Exit 1
}
wsl --version

# ---- 3. 下載官方安裝檔並以個人模式安裝 ----
Write-Host "=== 3/3 下載並安裝 Docker Desktop（安裝檔約 500 MB，請稍候）==="
if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') {
    $url = 'https://desktop.docker.com/win/main/arm64/Docker%20Desktop%20Installer.exe'
} else {
    $url = 'https://desktop.docker.com/win/main/amd64/Docker%20Desktop%20Installer.exe'
}
$exe = Join-Path $env:TEMP 'Docker Desktop Installer.exe'
try {
    Write-Host "下載中：$url"
    Invoke-WebRequest -Uri $url -OutFile $exe -UseBasicParsing
} catch {
    Write-Host "下載失敗：$($_.Exception.Message)"
    Write-Host "也可以手動到 https://docs.docker.com/desktop/setup/install/windows-install/ 下載安裝檔，雙擊安裝。"
    Pause-Exit 1
}

Write-Host "安裝中（幾分鐘，安裝視窗可能會跳出來）..."
# 官方文件的指令：個人安裝模式
$p = Start-Process $exe -Wait -PassThru -ArgumentList 'install', '--user', '--accept-license'
Remove-Item $exe -ErrorAction SilentlyContinue
if ($p.ExitCode -ne 0) {
    Write-Host "安裝程式結束代碼 $($p.ExitCode)，可能沒有安裝成功。請改用手動安裝（見上面的網址）。"
    Pause-Exit 1
}

Write-Host ""
Write-Host "安裝完成！接下來："
Write-Host "  1. 登出再登入 Windows（或重新開機）"
Write-Host "  2. 從開始選單打開 Docker Desktop，第一次會要求同意使用條款，按 Accept"
Write-Host "  3. 等工作列的鯨魚圖示不再轉動（代表 Docker 已啟動），再雙擊 run_docker.bat"
Pause-Exit 0
