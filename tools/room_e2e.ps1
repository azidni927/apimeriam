# Two-process room e2e: host creates a room, guest joins with the code.
#   powershell -File tools\room_e2e.ps1
# Pass = both processes report JOINED and exit 0.

$ErrorActionPreference = "Stop"
$godot = "C:\Users\SUPER\AppData\Local\Microsoft\WinGet\Links\godot_console.exe"
$root  = Split-Path $PSScriptRoot -Parent
$out   = "D:\temp\opencode\v5"
New-Item -ItemType Directory -Force -Path $out | Out-Null

# stale Godot processes from earlier runs would keep the room port and
# silently absorb the guest's connection -> always start from a clean slate
# only reap stale HEADLESS test processes - never the user's open editor
Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" |
    Where-Object { $_.CommandLine -like '*--headless*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 600

$codeFile = Join-Path $out "room_code.txt"
$hostRes  = Join-Path $out "room_host_result.txt"
$joinRes  = Join-Path $out "room_join_result.txt"
Remove-Item $codeFile, $hostRes, $joinRes -ErrorAction SilentlyContinue

$env:IRONCLAD_NO_UPNP = "1"
$env:IRONCLAD_CONNECT_TIMEOUT = "8"

$hostP = Start-Process -FilePath $godot `
    -ArgumentList @("--headless", "--path", $root, "--script", "res://tools/room_host.gd") `
    -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $out "room_host.log")

# give the host a moment to open the port + write the code
$deadline = (Get-Date).AddSeconds(10)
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

$joinP = Start-Process -FilePath $godot `
    -ArgumentList @("--headless", "--path", $root, "--script", "res://tools/room_join.gd") `
    -PassThru -WindowStyle Hidden -RedirectStandardOutput (Join-Path $out "room_join.log")

if (-not $hostP.WaitForExit(30000)) {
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
# ExitCode can read as $null on this PowerShell even after WaitForExit;
# refresh the handle, and fall back to the result files if still unknown.
$hostP.Refresh()
$joinP.Refresh()
$hostExit = $hostP.ExitCode
$joinExit = $joinP.ExitCode
$exitOk = (($null -eq $hostExit -or $hostExit -eq 0) -and ($null -eq $joinExit -or $joinExit -eq 0))
Write-Host "host: $hostMsg (exit $hostExit)"
Write-Host "guest: $joinMsg (exit $joinExit)"

if ($exitOk -and $hostMsg -eq "JOINED" -and $joinMsg -eq "JOINED") {
    Write-Host "ROOM_E2E PASS"
    exit 0
}
Write-Host "ROOM_E2E FAIL"
exit 1
