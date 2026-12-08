# Three-process ONLINE e2e: host creates a room and auto-starts the duel,
# the guest joins and auto-plays, a spectator process finds the room through
# the LAN room list (no code given!) and watches the battle to the end.
#   powershell -File tools\spectate_e2e.ps1
# PASS = host/guest results are complementary AND the spectator wrote WATCH.

$ErrorActionPreference = "Stop"
$godot = "C:\Users\SUPER\AppData\Local\Microsoft\WinGet\Links\godot_console.exe"
$root  = Split-Path $PSScriptRoot -Parent
$out   = "D:\temp\opencode\v5"
New-Item -ItemType Directory -Force -Path $out | Out-Null

# stale Godot processes would hold the room + discovery ports
# only reap stale HEADLESS test processes - never the user's open editor
Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" |
    Where-Object { $_.CommandLine -like '*--headless*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 600

$codeFile   = Join-Path $out "spec_code.txt"
$hostRes    = Join-Path $out "spec_host_result.txt"
$joinRes    = Join-Path $out "spec_join_result.txt"
$spectRes   = Join-Path $out "spec_spect_result.txt"
$hostLog    = Join-Path $out "spec_host.log"
$joinLog    = Join-Path $out "spec_join.log"
$spectLog   = Join-Path $out "spec_spect.log"
Remove-Item $codeFile, $hostRes, $joinRes, $spectRes, $hostLog, $joinLog, $spectLog -ErrorAction SilentlyContinue

$env:IRONCLAD_ONLINE_TEST = "1"
$env:IRONCLAD_NO_UPNP = "1"
$env:IRONCLAD_CODE_OUT = $codeFile

# ---- host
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

Start-Sleep -Seconds 3   # let the host start the duel

# ---- spectator: deliberately NO room code -> discovers the room via LAN
$env:IRONCLAD_ONLINE_ROLE = "spectate"
Remove-Item Env:IRONCLAD_ROOM_CODE -ErrorAction SilentlyContinue
$env:IRONCLAD_RESULT_OUT = $spectRes
$spectP = Start-Process -FilePath $godot `
    -ArgumentList @("--headless", "--path", $root, "res://scenes/main.tscn") `
    -PassThru -WindowStyle Hidden -RedirectStandardOutput $spectLog

# ---- wait for all three to finish
if (-not $hostP.WaitForExit(240000)) {
    Write-Host "E2E FAIL: host timed out"
    # only reap stale HEADLESS test processes - never the user's open editor
Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" |
    Where-Object { $_.CommandLine -like '*--headless*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    exit 1
}
if (-not $joinP.WaitForExit(60000)) {
    Write-Host "E2E FAIL: guest timed out"
    # only reap stale HEADLESS test processes - never the user's open editor
Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" |
    Where-Object { $_.CommandLine -like '*--headless*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    exit 1
}
if (-not $spectP.WaitForExit(60000)) {
    Write-Host "E2E FAIL: spectator timed out"
    # only reap stale HEADLESS test processes - never the user's open editor
Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" |
    Where-Object { $_.CommandLine -like '*--headless*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    exit 1
}

$hostMsg = if (Test-Path $hostRes) { (Get-Content $hostRes -Raw).Trim() } else { "<missing>" }
$joinMsg = if (Test-Path $joinRes) { (Get-Content $joinRes -Raw).Trim() } else { "<missing>" }
$spectMsg = if (Test-Path $spectRes) { (Get-Content $spectRes -Raw).Trim() } else { "<missing>" }
Write-Host "host:     $hostMsg"
Write-Host "guest:    $joinMsg"
Write-Host "spectator: $spectMsg"

$valid = ($hostMsg -eq "WIN" -or $hostMsg -eq "LOSE") -and
         ($joinMsg -eq "WIN" -or $joinMsg -eq "LOSE")
$opposite = ($hostMsg -eq "WIN" -and $joinMsg -eq "LOSE") -or
            ($hostMsg -eq "LOSE" -and $joinMsg -eq "WIN")
if ($valid -and $opposite -and $spectMsg -eq "WATCH") {
    Write-Host "SPECTATE_E2E PASS"
    exit 0
}
Write-Host "SPECTATE_E2E FAIL"
exit 1
