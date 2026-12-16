$ErrorActionPreference = "Continue"
$run = 49846662202
for ($i = 0; $i -lt 150; $i++) {
  Start-Sleep -Seconds 20
  $j = gh run view $run --json status,conclusion | ConvertFrom-Json
  Write-Output ("[{0}] {1} {2}" -f (Get-Date -Format HH:mm:ss), $j.status, $j.conclusion)
  if ($j.status -eq "completed") { break }
}
if ($j.conclusion -ne "success") {
  gh run view $run --log-failed 2>&1 | Select-String -Pattern "error:" | Select-Object -First 12
  exit 1
}
New-Item -ItemType Directory -Force -Path dist-v26 | Out-Null
gh run download $run -n HAIZERIPTV-tvOS-unsigned -D dist-v26 2>&1 | Out-Null
$ipa = (Get-ChildItem dist-v26 -Recurse -Filter *.ipa | Select-Object -First 1).FullName
Write-Output ("IPA: " + $ipa + " " + (Get-Item $ipa).Length)
Copy-Item $ipa "C:\Users\ghitu\AppData\Roaming\atvloadly\ipa\1\app.ipa" -Force
python -c "import sqlite3,os;c=sqlite3.connect(os.path.expandvars(r'%APPDATA%\atvloadly\app.db'));c.execute(\"update installed_apps set version='2.6' where id=1\");c.commit();print('db ok')"
Invoke-RestMethod -Method Post -Uri "http://127.0.0.1:5533/api/apps/1/reinstall" -ContentType "application/json" -Body '{"force":true}' -TimeoutSec 30 | ConvertTo-Json -Compress
$log = "C:\Users\ghitu\AppData\Roaming\atvloadly\log\task_1.log"
for ($i=0; $i -lt 24; $i++) {
  Start-Sleep -Seconds 12
  $t = Get-Content $log -Tail 3 | Out-String
  if ($t -match "Installation complete") { Write-Output "installation terminee"; break }
}
Start-Sleep -Seconds 6
$dev = "113c862571fc715c24d17d38c2178144"
for ($i=0; $i -lt 6; $i++) {
  try {
    $r = Invoke-WebRequest -Method Post -Uri "http://127.0.0.1:5533/api/devices/$dev/screenshot" -TimeoutSec 40
    if ($r.RawContentLength -gt 500) {
      $b64 = ($r.Content | ConvertFrom-Json).data.data
      [IO.File]::WriteAllBytes("C:\Users\ghitu\AccioWork\2026-12-16-13-09-05-232-d7b2d9d6\atv-v26.png", [Convert]::FromBase64String($b64))
      Write-Output ("capture: " + (Get-Item "C:\Users\ghitu\AccioWork\2026-12-16-13-09-05-232-d7b2d9d6\atv-v26.png").Length)
      break
    }
  } catch { Write-Output ("capture err: " + $_.Exception.Message) }
  Start-Sleep -Seconds 15
}
