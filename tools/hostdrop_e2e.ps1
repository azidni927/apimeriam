# Host-drop e2e: the host leaves the room at a chosen phase.
#   powershell -File tools\hostdrop_e2e.ps1 -Phase room      # spectator only: room closes
#   powershell -File tools\hostdrop_e2e.ps1 -Phase draft      # seated player takes over
#   powershell -File tools\hostdrop_e2e.ps1 -Phase match      # mid-duel takeover
#   powershell -File tools\hostdrop_e2e.ps1 -Phase result     # takeover from the result screen
#   powershell -File tools\hostdrop_e2e.ps1 -Phase result -GuestStay
#       # the guest STAYs first (room screen), THEN the host drops:
#       # the takeover happens while the guest sits in the waiting room
# PASS = the host logged TEST_DROP <phase> AND the survivor reported
# TAKEOVER_OK (player seat) / new room code, or CLOSED:Host left the room
# (spectator: never migrates, room dies with the host).
param(
    [ValidateSet("room", "draft", "match", "result")]
    [string]$Phase = "draft",
    [switch]$GuestStay
)

$ErrorActionPreference = "Stop"
$godot = "C:\Users\SUPER\AppData\Local\Microsoft\WinGet\Links\godot_console.exe"
$root  = Split-Path $PSScriptRoot -Parent
$sfx   = $Phase
if ($GuestStay) { $sfx += "_gstay" }
$out   = "D:\temp\opencode\drop_$sfx"
New-Item -ItemType Directory -Force -Path $out | Out-Null

# stale Godot processes would hold the room port and absorb the connection
# only reap stale HEADLESS test processes - never the user's open editor
Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" |
    Where-Object { $_.CommandLine -like '*--headless*' } |
    ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 600

if ($GuestStay -and $Phase -ne "result") {
    Write-Host "HOSTDROP FAIL: -GuestStay only makes sense with -Phase result"
    exit 1
}
# without a player in the seat only a viewer can be present: the room must die
$Spectator = ($Phase -eq "room")

$codeFile    = Join-Path $out "orig_code.txt"
$newCodeFile = Join-Path $out "new_code.txt"
$reportFile  = Join-Path $out "report.txt"
$hostLog     = Join-Path $out "host.log"
$survLog     = Join-Path $out "survivor.log"
Remove-Item $codeFile, $newCodeFile, $reportFile, $hostLog, $survLog `
    -ErrorAction SilentlyContinue

$env:IRONCLAD_ONLINE_TEST = "1"
$env:IRONCLAD_NO_UPNP = "1"
$env:IRONCLAD_CODE_OUT = $codeFile
$env:IRONCLAD_DROP_AT = $Phase

# ---- host (role env is read on the first frame)
$env:IRONCLAD_ONLINE_ROLE = "host"
$env:IRONCLAD_WATCH = ""
$env:IRONCLAD_STAY_OUT = ""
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
    Write-Host "HOSTDROP FAIL: host never wrote a code file"
    if (-not $hostP.HasExited) { Stop-Process -Id $hostP.Id -Force }
    exit 1
}
$code = (Get-Content $codeFile -Raw).Trim()
Write-Host "room code: $code"

# ---- survivor: a seated player must take over, a spectator must be kicked
$env:IRONCLAD_ROOM_CODE = $code
$env:IRONCLAD_CODE_OUT = $newCodeFile
$env:IRONCLAD_STAY_OUT = $reportFile
$env:IRONCLAD_RESULT_OUT = ""
$env:IRONCLAD_RESULT_ACT = ""
$env:IRONCLAD_RESULT_DELAY = ""
if ($Spectator) {
    $env:IRONCLAD_ONLINE_ROLE = "spectate"
    $env:IRONCLAD_WATCH = "closed"
} else {
    $env:IRONCLAD_ONLINE_ROLE = "guest"
    $env:IRONCLAD_WATCH = "takeover"
    if ($GuestStay) {
        # STAY first: sit in the waiting room, the host drops a moment later
        $env:IRONCLAD_RESULT_OUT = Join-Path $out "guest_result.txt"
        $env:IRONCLAD_RESULT_ACT = "stay"
        $env:IRONCLAD_RESULT_DELAY = "0.2"
    }
}
$survP = Start-Process -FilePath $godot `
    -ArgumentList @("--headless", "--path", $root, "res://scenes/main.tscn") `
    -PassThru -WindowStyle Hidden -RedirectStandardOutput $survLog

# ---- wait for the survivor (battle phases may take a few minutes)
$waitMs = if ($Phase -eq "room" -or $Phase -eq "draft") { 90000 } else { 300000 }
if (-not $survP.WaitForExit($waitMs)) {
    Write-Host "HOSTDROP FAIL: survivor timed out"
    Stop-Process -Id $hostP.Id -Force -ErrorAction SilentlyContinue
    Stop-Process -Id $survP.Id -Force -ErrorAction SilentlyContinue
    exit 1
}
if (-not $hostP.WaitForExit(30000)) {
    Write-Host "FAIL: host did not exit after dropping"
    Stop-Process -Id $hostP.Id -Force -ErrorAction SilentlyContinue
    exit 1
}

$hostTxt  = if (Test-Path $hostLog) { Get-Content $hostLog -Raw } else { "" }
$report   = if (Test-Path $reportFile) { (Get-Content $reportFile -Raw).Trim() } else { "<missing>" }
$fail = @()

if ($hostTxt -notmatch [regex]::Escape("TEST_DROP $Phase")) {
    $fail += "host never logged TEST_DROP $Phase"
}
if ($Spectator) {
    if ($report -ne "CLOSED:Host left the room") {
        $fail += "spectator report was '$report' (want CLOSED:Host left the room)"
    }
} else {
    if ($report -ne "TAKEOVER_OK") {
        $fail += "survivor report was '$report' (want TAKEOVER_OK)"
    }
    $newCode = if (Test-Path $newCodeFile) { (Get-Content $newCodeFile -Raw).Trim() } else { "<missing>" }
    if ($newCode -eq "<missing>" -or $newCode -eq "") {
        # the code is deterministic (ip:port), so it MAY equal the old one -
        # what matters is that the survivor opened a room at all
        $fail += "survivor never wrote a room code after the takeover"
    } else {
        Write-Host "room code after takeover: $newCode"
    }
}

if ($fail.Count -eq 0) {
    Write-Host "HOSTDROP($sfx) PASS"
    exit 0
}
$fail | ForEach-Object { Write-Host "HOSTDROP FAIL: $_" }
Write-Host "HOSTDROP($sfx) FAIL"
exit 1
