# The studio bot brought up to date: GLP (Nimrod's fork, branch gpm-integration) in C:\claude\gbot\repo, this
# repository in C:\claude\gbot\bots, its overlay laid on GLP, and the apps compiled for the bot.  Run it, then
# restart the bot (stop its dart.exe and dartvm.exe; run.ps1 starts it again).
$ErrorActionPreference = 'Continue'
$env:Path = "C:\claude\.tools\win\flutter\bin\cache\dart-sdk\bin;" + $env:Path
$glp = 'C:\claude\gbot\repo'; $bots = 'C:\claude\gbot\bots'
git -C $glp fetch -q origin +gpm-integration:refs/remotes/origin/gpm-integration
git -C $glp checkout -q -f -B gpm-integration origin/gpm-integration
git -C $glp reset -q --hard origin/gpm-integration
if (Test-Path $bots) { git -C $bots pull -q } else { git clone -q https://github.com/nimrodtalmon/grassroots-bots $bots }
Copy-Item -Recurse -Force "$bots\overlay\*" $glp
Set-Location "$glp\glp_runtime"; dart pub get | Out-Null
foreach ($p in 'chess/chess', 'tictactoe/tictactoe') {
  ":artefact ../programs/gce/$p ../programs/social/graph/core`n:quit`n" | dart run bin/glp_repl.dart 2>&1 | Select-String 'Wrote'
}
Set-Location "$glp\servers\gbot"; dart pub get | Out-Null
"GLP $(git -C $glp log -1 --format=%h), bots $(git -C $bots log -1 --format=%h)"
