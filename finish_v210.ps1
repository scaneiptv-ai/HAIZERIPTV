# ============================================================================
#  HAIZER IPTV 2.10 - etape finale seulement
#  Le code est deja envoye : 7 commits ont ete pousses, ce qui declenche le
#  workflow "build-tvos-ipa" automatiquement (on: push).
#  Ce script attend la compilation, telecharge l'IPA, l'installe et capture.
#  Usage :  powershell -ExecutionPolicy Bypass -File .\finish_v210.ps1
# ============================================================================
$ErrorActionPreference = "Continue"

$repo    = "C:\Users\ghitu\AccioWork\2026-12-16-13-09-05-232-d7b2d9d6\HAIZERIPTV"
$ghRepo  = "scaneiptv-ai/HAIZERIPTV"
$version = "2.10"
$device  = "113c862571fc715c24d17d38c2178144"

$logFile = Join-Path $repo "finish_v210.log"
if (Test-Path $logFile) { Remove-Item $logFile -Force -ErrorAction SilentlyContinue }
function Log($m) {
  $line = ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m)
  Write-Output $line
  try { Add-Content -Path $logFile -Value $line -Encoding UTF8 } catch { }
}

# ---------------------------------------------------------------- 0. gh
$gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
if (-not $gh) {
  foreach ($c in @("C:\Program Files\GitHub CLI\gh.exe", "C:\Program Files (x86)\GitHub CLI\gh.exe", "$env:LOCALAPPDATA\Programs\GitHub CLI\gh.exe")) {
    if (Test-Path $c) { $gh = $c; break }
  }
}
if (-not $gh) { Log "gh introuvable : installe GitHub CLI puis relance."; exit 1 }
Log ("gh : " + $gh)

# ---------------------------------------------------------------- 1. run courant
$id = $null
for ($i = 0; $i -lt 10; $i++) {
  $id = (& $gh run list --repo $ghRepo --limit 1 --json databaseId --jq ".[0].databaseId") 2>$null
  if ($id) { break }
  Start-Sleep -Seconds 6
}
if (-not $id) { Log "aucun run trouve sur $ghRepo"; exit 1 }
Log ("run " + $id)

# ---------------------------------------------------------------- 2. attente
$conclusion = $null
for ($i = 0; $i -lt 120; $i++) {
  $j = (& $gh run view $id --repo $ghRepo --json status,conclusion | ConvertFrom-Json) 2>$null
  if ($j.status -eq "completed") { $conclusion = $j.conclusion; break }
  if ($i % 6 -eq 0) { Log ("en cours (" + $j.status + ")") }
  Start-Sleep -Seconds 20
}

if ($conclusion -ne "success") {
  Log ("build non reussi : " + $conclusion)
  & $gh run view $id --repo $ghRepo --log-failed 2>&1 | Select-String "error:" | Select-Object -First 15 | ForEach-Object { Log ("  " + $_) }
  exit 1
}
Log "build OK"

# ---------------------------------------------------------------- 3. IPA
$dist = Join-Path $repo "dist-v210"
Remove-Item -Recurse -Force $dist -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $dist | Out-Null
& $gh run download $id --repo $ghRepo -n HAIZERIPTV-tvOS-unsigned -D $dist 2>&1 | Out-Null
$ipa = (Get-ChildItem $dist -Recurse -Filter *.ipa | Select-Object -First 1).FullName
if (-not $ipa) { Log "aucun IPA dans l'artefact"; exit 1 }
Log ("IPA : " + (Get-Item $ipa).Length + " octets")

# ---------------------------------------------------------------- 4. installation
$atvIpa = "C:\Users\ghitu\AppData\Roaming\atvloadly\ipa\1\app.ipa"
if (Test-Path (Split-Path $atvIpa)) {
  Copy-Item $ipa $atvIpa -Force
  python -c "import sqlite3,os; c=sqlite3.connect(os.path.expandvars(r'%APPDATA%\atvloadly\app.db')); c.execute('update installed_apps set version=? where id=1',('$version',)); c.commit(); print('db ok'); c.close()" 2>&1 | ForEach-Object { Log $_ }

  try {
    Invoke-RestMethod -Method Post -Uri "http://127.0.0.1:5533/api/apps/1/reinstall" -ContentType "application/json" -Body '{"force":true}' -TimeoutSec 60 | Out-Null
    Log "reinstall demande"
  } catch { Log ("reinstall erreur : " + $_.Exception.Message) }

  $atvLog = "C:\Users\ghitu\AppData\Roaming\atvloadly\log\task_1.log"
  for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Seconds 12
    if ((Test-Path $atvLog) -and ((Get-Content $atvLog -Tail 5 | Out-String) -match "Installation complete")) { Log "installation OK"; break }
  }
} else {
  Log "ATV Loadly introuvable : installe l'IPA a la main"
}

# ---------------------------------------------------------------- 5. capture
Start-Sleep -Seconds 12
$png = Join-Path (Split-Path $repo) "atv-v210.png"
for ($i = 0; $i -lt 10; $i++) {
  try {
    $shot = Invoke-WebRequest -Method Post -Uri "http://127.0.0.1:5533/api/devices/$device/screenshot" -TimeoutSec 45
    if ($shot.RawContentLength -gt 500) {
      $b64 = ($shot.Content | ConvertFrom-Json).data.data
      [IO.File]::WriteAllBytes($png, [Convert]::FromBase64String($b64))
      Log ("capture : " + $png)
      break
    }
  } catch { Log ("capture erreur : " + $_.Exception.Message) }
  Start-Sleep -Seconds 15
}

Log "TERMINE"
