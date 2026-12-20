# ============================================================================
#  HAIZER IPTV 2.10 - envoi du code, build GitHub, installation Apple TV
#  Usage :  powershell -ExecutionPolicy Bypass -File .\build_v210.ps1
#  (gh doit etre authentifie, ATV Loadly doit tourner sur 127.0.0.1:5533)
# ============================================================================
$ErrorActionPreference = "Continue"

$repo    = "C:\Users\ghitu\AccioWork\2026-12-16-13-09-05-232-d7b2d9d6\HAIZERIPTV"
$ghRepo  = "scaneiptv-ai/HAIZERIPTV"
$branch  = "main"
$version = "2.10"
$workflow = "456482539"
$device   = "113c862571fc715c24d17d38c2178144"

$files = @(
  "project.yml",
  "HAIZERIPTV/App/RootView.swift",
  "HAIZERIPTV/Player/PreviewPlayer.swift",
  "HAIZERIPTV/Player/PlayerScreen.swift",
  "HAIZERIPTV/Views/ChannelBrowserView.swift",
  "HAIZERIPTV/Views/SourcesView.swift",
  "HAIZERIPTV/Views/HomeView.swift"
)

$logFile = Join-Path $repo "build_v210.log"
try { Start-Transcript -Path $logFile -Append -Force | Out-Null } catch { }

function Log($m) {
  $line = ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m)
  Write-Output $line
  # Trace lisible meme si la fenetre est fermee : l'assistant peut relire ce fichier.
  try { Add-Content -Path $logFile -Value $line -Encoding UTF8 } catch { }
}

# ---------------------------------------------------------------- 0. controle
# gh n'est pas toujours dans le PATH de PowerShell : on tente les emplacements
# d'installation habituels avant de conclure qu'il manque.
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  foreach ($candidate in @(
      "C:\Program Files\GitHub CLI",
      "C:\Program Files (x86)\GitHub CLI",
      "$env:LOCALAPPDATA\Programs\GitHub CLI",
      "$env:LOCALAPPDATA\GitHubCLI\bin")) {
    if (Test-Path (Join-Path $candidate "gh.exe")) {
      $env:Path = $candidate + ";" + $env:Path
      Log ("gh trouve dans " + $candidate)
      break
    }
  }
}

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  Log "gh absent : installation automatique via winget (1 a 2 minutes)..."
  winget install --id GitHub.cli -e --accept-source-agreements --accept-package-agreements --disable-interactivity 2>&1 |
    Select-Object -Last 3 | ForEach-Object { Log ("  " + $_) }

  foreach ($candidate in @(
      "C:\Program Files\GitHub CLI",
      "C:\Program Files (x86)\GitHub CLI",
      "$env:LOCALAPPDATA\Programs\GitHub CLI",
      "$env:LOCALAPPDATA\Microsoft\WinGet\Links")) {
    if (Test-Path (Join-Path $candidate "gh.exe")) {
      $env:Path = $candidate + ";" + $env:Path
      Log ("gh installe dans " + $candidate)
      break
    }
  }
}

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  Log "Installation de gh impossible automatiquement."
  Log "Fais-le a la main :  winget install --id GitHub.cli -e   puis relance ce script."
  exit 1
}

Log "verification du compte GitHub"
gh auth status 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
  Log "Connexion GitHub necessaire : ouvre le navigateur, colle le code affiche, valide."
  gh auth login --hostname github.com --git-protocol https --web 2>&1 | ForEach-Object { Log ("  " + $_) }
  gh auth status 2>&1 | Out-Null
  if ($LASTEXITCODE -ne 0) { Log "connexion GitHub non aboutie : relance le script apres 'gh auth login'."; exit 1 }
}

$me = (gh api user --jq ".login" 2>$null | Select-Object -First 1)
Log ("compte gh : " + $me)

# ---------------------------------------------------------------- 1. envoi du code
$envoyes = 0
$refuses = 0
foreach ($f in $files) {
  $local = Join-Path $repo $f
  if (!(Test-Path $local)) { Log ("ABSENT : " + $f); continue }

  $text = [IO.File]::ReadAllText($local, [Text.Encoding]::UTF8)
  $b64  = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))

  $sha = $null
  $existing = gh api "repos/$ghRepo/contents/${f}?ref=$branch" --jq ".sha" 2>$null
  if ($LASTEXITCODE -eq 0 -and $existing) { $sha = ($existing | Select-Object -First 1).Trim() }

  $body = @{
    message = "v$version : accueil maquette, son de l'apercu, bouton ajout de source"
    content = $b64
    branch  = $branch
  }
  if ($sha) { $body.sha = $sha }

  $tmp = Join-Path $env:TEMP ("ghput-" + [guid]::NewGuid().ToString("N") + ".json")
  [IO.File]::WriteAllText($tmp, ($body | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
  $out = gh api --method PUT "repos/$ghRepo/contents/$f" --input $tmp --jq ".content.path" 2>&1
  Remove-Item $tmp -Force -ErrorAction SilentlyContinue
  if ($LASTEXITCODE -eq 0) { $envoyes++ } else { $refuses++ }
  Log ("envoi {0} -> {1}" -f $f, (($out | Out-String).Trim()))
}

if ($envoyes -eq 0) {
  Log "AUCUN fichier envoye."
  Log "Cause probable : gh n'est pas connecte au compte qui possede scaneiptv-ai/HAIZERIPTV."
  Log "Correctif : gh auth login   puis choisir le compte scaneiptv-ai (ou un compte collaborateur du depot)."
  exit 1
}

Start-Sleep -Seconds 5

# ---------------------------------------------------------------- 2. build
$runners = @("macos-15-intel", "macos-latest", "macos-15-intel", "macos-14", "macos-15-intel", "macos-latest")
$runId = $null

for ($attempt = 0; $attempt -lt $runners.Count; $attempt++) {
  $runner = $runners[$attempt]
  Log ("tentative {0} sur {1}" -f ($attempt + 1), $runner)
  gh workflow run $workflow --ref $branch -f runner=$runner 2>&1 | Out-Null
  Start-Sleep -Seconds 18

  $id = (gh run list --limit 1 --json databaseId --jq ".[0].databaseId" 2>$null | Select-Object -First 1)
  if (-not $id) { Log "aucun run detecte"; Start-Sleep -Seconds 30; continue }
  Log ("run " + $id)

  for ($i = 0; $i -lt 90; $i++) {
    $j = gh run view $id --json status,conclusion 2>$null | ConvertFrom-Json
    if ($j.status -eq "completed") { break }
    Start-Sleep -Seconds 20
  }
  Log ("run {0} -> {1}" -f $id, $j.conclusion)

  if ($j.conclusion -eq "success") { $runId = $id; break }

  gh run view $id --log-failed 2>&1 | Select-String "error:" | Select-Object -First 12 | ForEach-Object { Log ("  " + $_) }
  Start-Sleep -Seconds 30
}

if (-not $runId) { Log "ABANDON : aucune compilation reussie"; exit 1 }

# ---------------------------------------------------------------- 3. recuperation IPA
$dist = Join-Path $repo "dist-v210"
Remove-Item -Recurse -Force $dist -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $dist | Out-Null
gh run download $runId -n HAIZERIPTV-tvOS-unsigned -D $dist 2>&1 | Out-Null
$ipa = (Get-ChildItem $dist -Recurse -Filter *.ipa | Select-Object -First 1).FullName
if (-not $ipa) { Log "aucun IPA dans l'artefact"; exit 1 }
Log ("IPA : " + (Get-Item $ipa).Length + " octets")

# ---------------------------------------------------------------- 4. installation
$atvIpa = "C:\Users\ghitu\AppData\Roaming\atvloadly\ipa\1\app.ipa"
if (Test-Path (Split-Path $atvIpa)) {
  Copy-Item $ipa $atvIpa -Force
  Log "IPA copie dans ATV Loadly"

  python -c "import sqlite3,os; c=sqlite3.connect(os.path.expandvars(r'%APPDATA%\atvloadly\app.db')); c.execute('update installed_apps set version=? where id=1',('$version',)); c.commit(); print('db', c.execute('select version from installed_apps').fetchall()); c.close()" 2>&1 | ForEach-Object { Log $_ }

  try {
    $r = Invoke-RestMethod -Method Post -Uri "http://127.0.0.1:5533/api/apps/1/reinstall" -ContentType "application/json" -Body '{"force":true}' -TimeoutSec 60
    Log ("reinstall : " + ($r | ConvertTo-Json -Compress))
  } catch { Log ("reinstall erreur : " + $_.Exception.Message) }

  $log = "C:\Users\ghitu\AppData\Roaming\atvloadly\log\task_1.log"
  for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Seconds 12
    if (Test-Path $log) {
      if ((Get-Content $log -Tail 5 | Out-String) -match "Installation complete") { Log "installation OK"; break }
    }
  }
} else {
  Log "dossier ATV Loadly introuvable : installe l'IPA a la main depuis l'interface"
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
      Log ("capture : " + $png + " (" + (Get-Item $png).Length + " octets)")
      break
    }
  } catch { Log ("capture erreur : " + $_.Exception.Message) }
  Start-Sleep -Seconds 15
}

Log "TERMINE"
