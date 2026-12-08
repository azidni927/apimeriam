# Two-process ONLINE BATTLE e2e: host creates a room, guest joins with the
# code, the host starts the duel, both peers auto-play until someone wins.
#   powershell -File tools\online_battle_e2e.ps1
# Pass = both processes write a result and they are complementary
# (one WIN, one LOSE).

$ErrorActionPreference = "Stop"
$godot = "C:\Users\SUPER\AppData\Local\Microsoft\WinGet\Links\godot_console.exe"
$root  = Split-Path $PSScriptRoot -Parent
$out   = "D:\temp\opencode\v5"
New-Item -ItemType Directory -Force -Path $out | Out-Null

# stale Godot processes would hold the room port and absorb the connection
# only reap stale HEADLESS test processes - never the user's open editor
Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" |
    Where-Object { $_.CommandLine -like '*--headless*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 600

$codeFile   = Join-Path $out "online_code.txt"
$hostRes    = Join-Path $out "online_host_result.txt"
$joinRes    = Join-Path $out "online_join_result.txt"
$hostLog    = Join-Path $out "online_host.log"
$joinLog    = Join-Path $out "online_join.log"
Remove-Item $codeFile, $hostRes, $joinRes, $hostLog, $joinLog -ErrorAction SilentlyContinue

$env:IRONCLAD_ONLINE_TEST = "1"
$env:IRONCLAD_NO_UPNP = "1"
$env:IRONCLAD_CODE_OUT = $codeFile

# ---- host (role env is read on the first frame, after the change below)
$env:IRONCLAD_ONLINE_ROLE = "host"
$env:IRONCLAD_RESULT_OUT = $hostRes
Remove-Item Env:IRONCLAD_ROOM_CODE -ErrorAction SilentlyContinue
$hostP = Start-Process -FilePath $godot `
    -ArgumentList @("--headless", "--path", $root, "res://scenes/main.tscn") `
    -PassThru -WindowStyle Hidden -RedirectStandardOutput $hostLog

# wait for the room code
$deadline = (Get-Date).AddSeconds(30)
while (-not (Test-Path $codeFile) -and (Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 200
}
if (-not (Test-Path $codeFile)) {
    Write-Host "E2E FAIL: host never wrote a code file"
    if (-not $hostP.HasExited) { Stop-Process -Id $hostP.Id -Force }
    exit 1
}
$code = (Get-Content $codeFile -Raw).Trim()
Write-Host "room code: $code"

# ---- guest
$env:IRONCLAD_ONLINE_ROLE = "guest"
$env:IRONCLAD_ROOM_CODE = $code
$env:IRONCLAD_RESULT_OUT = $joinRes
$joinP = Start-Process -FilePath $godot `
    -ArgumentList @("--headless", "--path", $root, "res://scenes/main.tscn") `
    -PassThru -WindowStyle Hidden -RedirectStandardOutput $joinLog

# ---- wait for the duel to finish (auto-play: ~1 min worst case)
if (-not $hostP.WaitForExit(180000)) {
    Write-Host "E2E FAIL: host timed out"
    Stop-Process -Id $hostP.Id -Force -ErrorAction SilentlyContinue
    Stop-Process -Id $joinP.Id -Force -ErrorAction SilentlyContinue
    exit 1
}
if (-not $joinP.WaitForExit(30000)) {
    Write-Host "E2E FAIL: guest timed out"
    Stop-Process -Id $joinP.Id -Force -ErrorAction SilentlyContinue
    exit 1
}

$hostMsg = if (Test-Path $hostRes) { (Get-Content $hostRes -Raw).Trim() } else { "<missing>" }
$joinMsg = if (Test-Path $joinRes) { (Get-Content $joinRes -Raw).Trim() } else { "<missing>" }
Write-Host "host: $hostMsg"
Write-Host "guest: $joinMsg"

$valid = ($hostMsg -eq "WIN" -or $hostMsg -eq "LOSE") -and
         ($joinMsg -eq "WIN" -or $joinMsg -eq "LOSE")
$opposite = ($hostMsg -eq "WIN" -and $joinMsg -eq "LOSE") -or
            ($hostMsg -eq "LOSE" -and $joinMsg -eq "WIN")
if ($valid -and $opposite) {
    Write-Host "ONLINE_BATTLE_E2E PASS"
    exit 0
}
Write-Host "ONLINE_BATTLE_E2E FAIL"
exit 1
