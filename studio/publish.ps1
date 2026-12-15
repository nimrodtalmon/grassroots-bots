# Publishes the studio bot's key and link on this repository's branch studio (bot.txt) as they change, and fetches
# the test persons' keys of the branch accept into the bot's data (accept.txt), which the bot accepts.  The token
# (C:\claude\.tools\github-token.txt) never leaves the studio.
$tok = (Get-Content C:\claude\.tools\github-token.txt -Raw).Trim()
$repo = 'nimrodtalmon/grassroots-bots'
$hj = @{ Authorization = "token $tok"; 'User-Agent' = 'studio'; Accept = 'application/vnd.github+json' }
$hr = @{ Authorization = "token $tok"; 'User-Agent' = 'studio'; Accept = 'application/vnd.github.raw' }
$last = ''
while ($true) {
  Start-Sleep -Seconds 20
  try {
    $s = Invoke-RestMethod http://127.0.0.1:6001/status.json -TimeoutSec 5
    if ($s.link -and $s.link -ne $last) {
      $t = "The Grassroots Bot, on Nimrod's studio PC ($((Get-Date).ToUniversalTime().ToString('HH:mm')) UTC)`n`nIts key (Settings, Accept a device):`n$($s.key)`n`nIts invitation link (Add someone, Open a link you got); a link lasts an hour and admits one person:`n$($s.link)`n"
      $sha = $null
      try { $sha = (Invoke-RestMethod -Headers $hj "https://api.github.com/repos/$repo/contents/bot.txt?ref=studio").sha } catch {}
      $body = @{ message = "The studio bot's key and link"; content = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($t)); branch = 'studio' }
      if ($sha) { $body.sha = $sha }
      Invoke-RestMethod -Method Put -Headers $hj "https://api.github.com/repos/$repo/contents/bot.txt" -Body ($body | ConvertTo-Json) -ContentType 'application/json' | Out-Null
      $last = $s.link
    }
  } catch {}
  try {
    $a = Invoke-WebRequest -UseBasicParsing -Headers $hr "https://api.github.com/repos/$repo/contents/accept.txt?ref=accept" -TimeoutSec 10
    [IO.File]::WriteAllText('C:\claude\gbot\data\accept.txt', [Text.Encoding]::UTF8.GetString($a.Content))
  } catch {}
}
