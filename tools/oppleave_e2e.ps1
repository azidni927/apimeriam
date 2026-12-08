# Opponent-leave e2e: the guest walks out in the middle of the live duel
# (the real LEAVE path); the host must land back in the waiting room with
# the room intact - "Opponent disconnected", seat freed, still the host.
#   powershell -File tools\oppleave_e2e.ps1
# PASS = guest logged TEST_QUIT match AND host reported BACK.

$ErrorActionPreference = "Stop"
$godot = "C:\Users\SUPER\AppData\Local\Microsoft\WinGet\Links\godot_console.exe"
$root  = Split-Path $PSScriptRoot -Parent
$out   = "D:\temp\opencode\oppleave"
New-Item -ItemType Directory -Force -Path $out | Out-Null

# stale Godot processes would hold the room port and absorb the connection
# only reap stale HEADLESS test processes - never the user's open editor
Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" |
    Where-Object { $_.CommandLine -like '*--headless*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 600

$codeFile    = Join-Path $out "code.txt"
$hostReport  = Join-Path $out "host_report.txt"
$hostLog     = Join-Path $out "host.log"
$guestLog    = Join-Path $out "guest.log"
Remove-Item $codeFile, $hostReport, $hostLog, $guestLog -ErrorAction SilentlyContinue

$env:IRONCLAD_ONLINE_TEST = "1"
$env:IRONCLAD_NO_UPNP = "1"
$env:IRONCLAD_CODE_OUT = $codeFile
$env:IRONCLAD_QUIT_AT = ""

# ---- host (role env is read on the first frame)
$env:IRONCLAD_ONLINE_ROLE = "host"
$env:IRONCLAD_WATCH = "roomback"
$env:IRONCLAD_STAY_OUT = $hostReport
Remove-Item Env:IRONCLAD_ROOM_CODE, Env:IRONCLAD_RESULT_OUT, Env:IRONCLAD_RESULT_ACT,
    Env:IRONCLAD_RESULT_DELAY -ErrorAction SilentlyContinue
$hostP = Start-Process -FilePath $godot `
    -ArgumentList @("--headless", "--path", $root, "res://scenes/main.tscn") `
    -PassThru -WindowStyle Hidden -RedirectStandardOutput $hostLog

# wait for the room code
$deadline = (Get-Date).AddSeconds(30)
while (-not (Test-Path $codeFile) -and (Get-Date) -lt $deadline) {
    Start-Sleep -Milliseconds 200
}
if (-not (Test-Path $codeFile)) {
    Write-Host "OPLEAVE FAIL: host never wrote a code file"
    if (-not $hostP.HasExited) { Stop-Process -Id $hostP.Id -Force }
    exit 1
}
$code = (Get-Content $codeFile -Raw).Trim()
Write-Host "room code: $code"

# ---- guest: auto-plays into the duel, then walks out mid-match
$env:IRONCLAD_ONLINE_ROLE = "guest"
$env:IRONCLAD_ROOM_CODE = $code
$env:IRONCLAD_QUIT_AT = "match"
$env:IRONCLAD_WATCH = ""
$env:IRONCLAD_STAY_OUT = ""
$guestP = Start-Process -FilePath $godot `
    -ArgumentList @("--headless", "--path", $root, "res://scenes/main.tscn") `
    -PassThru -WindowStyle Hidden -RedirectStandardOutput $guestLog

if (-not $hostP.WaitForExit(180000)) {
    Write-Host "OPLEAVE FAIL: host timed out"
    Stop-Process -Id $hostP.Id -Force -ErrorAction SilentlyContinue
    Stop-Process -Id $guestP.Id -Force -ErrorAction SilentlyContinue
    exit 1
}
if (-not $guestP.WaitForExit(30000)) {
    Write-Host "FAIL: guest did not exit after leaving"
    Stop-Process -Id $guestP.Id -Force -ErrorAction SilentlyContinue
    exit 1
}

$fail = @()
$hostTxt  = if (Test-Path $hostLog) { Get-Content $hostLog -Raw } else { "" }
$guestTxt = if (Test-Path $guestLog) { Get-Content $guestLog -Raw } else { "" }
$report   = if (Test-Path $hostReport) { (Get-Content $hostReport -Raw).Trim() } else { "<missing>" }

if ($guestTxt -notmatch [regex]::Escape("TEST_QUIT match")) {
    $fail += "guest never logged TEST_QUIT match"
}
if ($hostTxt -notmatch [regex]::Escape("TEST_BACK_TO_ROOM")) {
    $fail += "host never logged TEST_BACK_TO_ROOM"
}
if ($report -ne "BACK") {
    $fail += "host report was '$report' (want BACK)"
}

if ($fail.Count -eq 0) {
    Write-Host "OPLEAVE PASS"
    exit 0
}
$fail | ForEach-Object { Write-Host "OPLEAVE FAIL: $_" }
Write-Host "OPLEAVE FAIL"
exit 1
