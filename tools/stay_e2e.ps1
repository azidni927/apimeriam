# STAY IN ROOM / LEAVE ROOM e2e on the online result screen.
#   powershell -File tools\stay_e2e.ps1 -Mode hostfirst
#       host presses STAY first (button), the guest answers with the R key
#   powershell -File tools\stay_e2e.ps1 -Mode guestfirst
#       guest presses STAY first, the host answers a moment later
#   powershell -File tools\stay_e2e.ps1 -Mode hostleave
#       guest presses STAY first (sits in the waiting room), host presses
#       LEAVE a moment later -> guest takes the room over
#   powershell -File tools\stay_e2e.ps1 -Mode guestleave
#       guest presses LEAVE, host pressed STAY -> host keeps the room alone
# PASS = both finished the duel (complementary WIN/LOSE), both logged the
# expected TEST_ACT, and the handshake ended REMATCH / TAKEOVER_OK / ALONE.
param(
    [ValidateSet("hostfirst", "guestfirst", "hostleave", "guestleave")]
    [string]$Mode = "hostfirst"
)

$ErrorActionPreference = "Stop"
$godot = "C:\Users\SUPER\AppData\Local\Microsoft\WinGet\Links\godot_console.exe"
$root  = Split-Path $PSScriptRoot -Parent
$out   = "D:\temp\opencode\stay_$Mode"
New-Item -ItemType Directory -Force -Path $out | Out-Null

# stale Godot processes would hold the room port and absorb the connection
# only reap stale HEADLESS test processes - never the user's open editor
Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" |
    Where-Object { $_.CommandLine -like '*--headless*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 600

$codeFile   = Join-Path $out "code.txt"
$hostRes    = Join-Path $out "host_result.txt"
$joinRes    = Join-Path $out "guest_result.txt"
$hostReport = Join-Path $out "host_report.txt"
$joinReport = Join-Path $out "guest_report.txt"
$hostLog    = Join-Path $out "host.log"
$joinLog    = Join-Path $out "guest.log"
Remove-Item $codeFile, $hostRes, $joinRes, $hostReport, $joinReport, $hostLog, $joinLog `
    -ErrorAction SilentlyContinue

$env:IRONCLAD_ONLINE_TEST = "1"
$env:IRONCLAD_NO_UPNP = "1"
$env:IRONCLAD_CODE_OUT = $codeFile

# per-mode automation: [host act, host delay, host watch, guest act, guest delay, guest watch]
$plan = switch ($Mode) {
    "hostfirst"  { @("stay",  "0.5", "stayer", "stay_r", "1.5", "stayer") }
    "guestfirst" { @("stay",  "1.5", "stayer", "stay",   "0.5", "stayer") }
    "hostleave"  { @("leave", "1.0", "",       "stay",   "0.3", "takeover") }
    "guestleave" { @("stay",  "0.5", "stayer", "leave",  "0.5", "") }
}

# ---- host (role env is read on the first frame)
$env:IRONCLAD_ONLINE_ROLE = "host"
$env:IRONCLAD_RESULT_OUT = $hostRes
$env:IRONCLAD_RESULT_ACT = $plan[0]
$env:IRONCLAD_RESULT_DELAY = $plan[1]
$env:IRONCLAD_WATCH = $plan[2]
$hostStayOut = if ($plan[2] -ne "") { $hostReport } else { "" }
$env:IRONCLAD_STAY_OUT = $hostStayOut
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
    Write-Host "STAY FAIL: host never wrote a code file"
    if (-not $hostP.HasExited) { Stop-Process -Id $hostP.Id -Force }
    exit 1
}
$code = (Get-Content $codeFile -Raw).Trim()
Write-Host "room code: $code"

# ---- guest
$env:IRONCLAD_ONLINE_ROLE = "guest"
$env:IRONCLAD_ROOM_CODE = $code
$env:IRONCLAD_RESULT_OUT = $joinRes
$env:IRONCLAD_RESULT_ACT = $plan[3]
$env:IRONCLAD_RESULT_DELAY = $plan[4]
$env:IRONCLAD_WATCH = $plan[5]
$guestStayOut = if ($plan[5] -ne "") { $joinReport } else { "" }
$env:IRONCLAD_STAY_OUT = $guestStayOut
$joinP = Start-Process -FilePath $godot `
    -ArgumentList @("--headless", "--path", $root, "res://scenes/main.tscn") `
    -PassThru -WindowStyle Hidden -RedirectStandardOutput $joinLog

# ---- wait for the duel to finish + the handshake (auto-play: ~1 min worst case)
if (-not $hostP.WaitForExit(300000)) {
    Write-Host "STAY FAIL: host timed out"
    Stop-Process -Id $hostP.Id -Force -ErrorAction SilentlyContinue
    Stop-Process -Id $joinP.Id -Force -ErrorAction SilentlyContinue
    exit 1
}
if (-not $joinP.WaitForExit(60000)) {
    Write-Host "STAY FAIL: guest timed out"
    Stop-Process -Id $joinP.Id -Force -ErrorAction SilentlyContinue
    exit 1
}

$fail = @()
$hostTxt = if (Test-Path $hostLog) { Get-Content $hostLog -Raw } else { "" }
$joinTxt = if (Test-Path $joinLog) { Get-Content $joinLog -Raw } else { "" }
$hostMsg = if (Test-Path $hostRes) { (Get-Content $hostRes -Raw).Trim() } else { "<missing>" }
$joinMsg = if (Test-Path $joinRes) { (Get-Content $joinRes -Raw).Trim() } else { "<missing>" }
Write-Host "host: $hostMsg / guest: $joinMsg"

# both must have seen the complementary end of the duel
$valid = ($hostMsg -eq "WIN" -or $hostMsg -eq "LOSE") -and
         ($joinMsg -eq "WIN" -or $joinMsg -eq "LOSE")
$opposite = ($hostMsg -eq "WIN" -and $joinMsg -eq "LOSE") -or
            ($hostMsg -eq "LOSE" -and $joinMsg -eq "WIN")
if (-not ($valid -and $opposite)) { $fail += "results not complementary" }

if ($hostTxt -notmatch [regex]::Escape("TEST_ACT $($plan[0])")) {
    $fail += "host never logged TEST_ACT $($plan[0])"
}
if ($joinTxt -notmatch [regex]::Escape("TEST_ACT $($plan[3])")) {
    $fail += "guest never logged TEST_ACT $($plan[3])"
}

$hostReportTxt = if (Test-Path $hostReport) { (Get-Content $hostReport -Raw).Trim() } else { "<missing>" }
$joinReportTxt = if (Test-Path $joinReport) { (Get-Content $joinReport -Raw).Trim() } else { "<missing>" }

switch ($Mode) {
    { $_ -in "hostfirst", "guestfirst" } {
        if ($hostReportTxt -ne "REMATCH") { $fail += "host report '$hostReportTxt' (want REMATCH)" }
        if ($joinReportTxt -ne "REMATCH") { $fail += "guest report '$joinReportTxt' (want REMATCH)" }
    }
    "hostleave" {
        if ($joinReportTxt -ne "TAKEOVER_OK") { $fail += "guest report '$joinReportTxt' (want TAKEOVER_OK)" }
    }
    "guestleave" {
        if ($hostReportTxt -ne "ALONE") { $fail += "host report '$hostReportTxt' (want ALONE)" }
    }
}

if ($fail.Count -eq 0) {
    Write-Host "STAY($Mode) PASS"
    exit 0
}
$fail | ForEach-Object { Write-Host "STAY FAIL: $_" }
Write-Host "STAY($Mode) FAIL"
exit 1
