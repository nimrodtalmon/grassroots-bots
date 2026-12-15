# The studio bot: runs servers/gbot of C:\claude\gbot\repo (update.ps1 lays this repository's overlay on GLP there),
# starting it again when it ends; its page on http://127.0.0.1:6001/, published by publish.ps1.  Started at login by
# start-gbot.cmd in the Startup folder:
#   start "" /min powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File C:\claude\gbot\bots\studio\run.ps1
$env:Path = "C:\claude\.tools\win\flutter\bin\cache\dart-sdk\bin;" + $env:Path
$env:LIBSODIUM_PATH = 'C:\claude\gbot\libsodium.dll'
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'Global\GrassrootsBot', [ref]$created)
if (-not $created) { exit }
Start-Process powershell -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','C:\claude\gbot\bots\studio\publish.ps1' -WindowStyle Hidden
while ($true) {
  Set-Location C:\claude\gbot\repo\servers\gbot
  & dart bin\gbot.dart --programs C:\claude\gbot\repo\programs --data C:\claude\gbot\data --port 6001 2>&1 | Out-File -Append -Encoding utf8 C:\claude\gbot\bot.log
  Start-Sleep -Seconds 20
}
