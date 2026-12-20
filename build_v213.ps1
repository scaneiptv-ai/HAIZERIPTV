# ============================================================================
#  HAIZER IPTV 2.13 - lecture, zapping, menus appui long, qualite d'image
#
#  Contenu de la mise a jour :
#    - lecture : l'adresse du flux est verifiee AVANT le lecteur, avec les
#      variantes .m3u8 / .ts (direct) et mp4/mkv/avi/m4v/mov (films, series)
#    - « Autre flux » supprime : un contenu = un flux
#    - zapping : correction du nettoyage differe qui coupait la chaine suivante
#    - menus appui long sur chaine, categorie, film et serie (favori, deplacer,
#      supprimer...)
#    - image : resolution jusqu'a l'UHD, debit non plafonne, meilleur tampon
#
#  Usage :  powershell -ExecutionPolicy Bypass -File .\build_v213.ps1
# ============================================================================
$ErrorActionPreference = "Continue"

$repo    = "C:\Users\ghitu\AccioWork\2026-12-16-13-09-05-232-d7b2d9d6\HAIZERIPTV"
$ghRepo  = "scaneiptv-ai/HAIZERIPTV"
$branch  = "main"
$version = "2.13"
$workflow = "456482539"
$device   = "113c862571fc715c24d17d38c2178144"
$outRoot  = Split-Path $repo

# Tous les fichiers touches (les deux derniers sont nouveaux).
$files = @(
  "project.yml",
  "HAIZERIPTV/App/RootView.swift",
  "HAIZERIPTV/Models/Models.swift",
  "HAIZERIPTV/Player/PlayerModel.swift",
  "HAIZERIPTV/Player/PlayerScreen.swift",
  "HAIZERIPTV/Services/AppModel.swift",
  "HAIZERIPTV/Services/StreamProbe.swift",
  "HAIZERIPTV/Storage/LibraryStore.swift",
  "HAIZERIPTV/Views/CatalogView.swift",
  "HAIZERIPTV/Views/ChannelBrowserView.swift",
  "HAIZERIPTV/Views/GeneralSettingsView.swift",
  "HAIZERIPTV/Views/TVContextMenu.swift"
)

# Fichiers qui n'existent pas encore sur le depot : creation sans sha.
$newFiles = @(
  "HAIZERIPTV/Services/StreamProbe.swift",
  "HAIZERIPTV/Views/TVContextMenu.swift"
)

$logFile = Join-Path $repo "build_v213.log"
Remove-Item $logFile -Force -ErrorAction SilentlyContinue

function Log($m) {
  $line = ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m)
  Write-Output $line
  try { Add-Content -Path $logFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
}

# ---------------------------------------------------------------- 0. gh
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  foreach ($candidate in @(
      "C:\Program Files\GitHub CLI",
      "C:\Program Files (x86)\GitHub CLI",
      "$env:LOCALAPPDATA\Programs\GitHub CLI")) {
    if (Test-Path (Join-Path $candidate "gh.exe")) {
      $env:Path = $candidate + ";" + $env:Path
      Log ("gh trouve dans " + $candidate)
      break
    }
  }
}
if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
  Log "gh absent : installe-le puis relance (winget install --id GitHub.cli -e)"
  Read-Host "Appuie sur Entree pour fermer"
  exit 1
}

gh auth status 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
  Log "Connexion GitHub necessaire : valide dans le navigateur."
  gh auth login --hostname github.com --git-protocol https --web 2>&1 | ForEach-Object { Log ("  " + $_) }
}
$me = (gh api user --jq ".login" 2>$null | Select-Object -First 1)
Log ("compte gh : " + $me)

# ---------------------------------------------------------------- 0bis. on vide la file
$pending = gh run list --workflow $workflow --limit 15 --json databaseId,status 2>$null |
  ConvertFrom-Json | Where-Object { $_.status -ne "completed" }
foreach ($p in $pending) {
  gh run cancel $p.databaseId 2>&1 | Out-Null
  Log ("run en attente annule : " + $p.databaseId)
}

gh workflow disable $workflow 2>&1 | Out-Null
Log "workflow mis en pause pendant l'envoi du code"

# ---------------------------------------------------------------- 1. envoi du code
$envoyes = 0
foreach ($f in $files) {
  $local = Join-Path $repo $f
  if (!(Test-Path $local)) { Log ("ABSENT en local : " + $f); continue }

  $text = [IO.File]::ReadAllText($local, [Text.Encoding]::UTF8)
  $b64  = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))

  $body = @{
    message = "v2.13 : lecture fiabilisee, zapping, menus appui long, qualite d'image"
    content = $b64
    branch  = $branch
  }

  $isNew = $newFiles -contains $f
  if (-not $isNew) {
    $existing = gh api "repos/$ghRepo/contents/${f}?ref=$branch" --jq ".sha" 2>$null
    $sha = $null
    if ($LASTEXITCODE -eq 0 -and $existing) { $sha = ($existing | Select-Object -First 1).Trim() }
    if (-not $sha) { Log ("chemin introuvable sur le depot, ignore : " + $f); continue }
    $body["sha"] = $sha
  }

  $tmp = Join-Path $env:TEMP ("ghput-" + [guid]::NewGuid().ToString("N") + ".json")
  [IO.File]::WriteAllText($tmp, ($body | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
  $out = gh api --method PUT "repos/$ghRepo/contents/$f" --input $tmp --jq ".content.path" 2>&1
  Remove-Item $tmp -Force -ErrorAction SilentlyContinue
  if ($LASTEXITCODE -eq 0) { $envoyes++ }
  Log ("envoi {0} -> {1}" -f $f, (($out | Out-String).Trim()))
}

if ($envoyes -lt 6) {
  Log ("ARRET : seulement $envoyes fichier(s) envoye(s).")
  gh workflow enable $workflow 2>&1 | Out-Null
  Read-Host "Appuie sur Entree pour fermer"
  exit 1
}

gh workflow enable $workflow 2>&1 | Out-Null
Log "workflow reactive"
Start-Sleep -Seconds 8

# ---------------------------------------------------------------- 2. build
$runners = @("macos-15-intel", "macos-14", "macos-latest")
$runId = $null

for ($attempt = 0; $attempt -lt 5; $attempt++) {
  $runner = $runners[$attempt % $runners.Count]
  Log ("tentative {0} sur {1}" -f ($attempt + 1), $runner)
  gh workflow run $workflow --ref $branch -f runner=$runner 2>&1 | Out-Null
  Start-Sleep -Seconds 20

  $id = (gh run list --limit 1 --json databaseId --jq ".[0].databaseId" 2>$null | Select-Object -First 1)
  if (-not $id) { Log "aucun run detecte"; Start-Sleep -Seconds 30; continue }
  Log ("run " + $id)

  $conclusion = ""
  for ($i = 0; $i -lt 120; $i++) {
    $j = gh run view $id --json status,conclusion 2>$null | ConvertFrom-Json
    if ($j.status -eq "completed") { $conclusion = $j.conclusion; break }
    Start-Sleep -Seconds 20
  }
  Log ("run {0} -> {1}" -f $id, $conclusion)

  if ($conclusion -eq "success") { $runId = $id; break }

  if ($conclusion -eq "timed_out" -or $conclusion -eq "cancelled") {
    Log "  job tue avant demarrage : on retente sur une autre machine"
  } else {
    gh run view $id --log-failed 2>&1 | Select-String "error:" | Select-Object -First 20 |
      ForEach-Object { Log ("  " + $_) }
  }
  Start-Sleep -Seconds 20
}

if (-not $runId) {
  Log "ABANDON : aucune compilation reussie (voir les erreurs ci-dessus)."
  Read-Host "Appuie sur Entree pour fermer"
  exit 1
}

# ---------------------------------------------------------------- 3. IPA
$dist = Join-Path $repo "dist-v213"
Remove-Item -Recurse -Force $dist -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $dist | Out-Null
gh run download $runId -n HAIZERIPTV-tvOS-unsigned -D $dist 2>&1 | Out-Null
$ipaItem = Get-ChildItem $dist -Recurse -Filter *.ipa | Select-Object -First 1
if (-not $ipaItem) { Log "aucun IPA dans l'artefact"; Read-Host "Entree"; exit 1 }
$ipa = $ipaItem.FullName
Log ("IPA : " + (Get-Item $ipa).Length + " octets")

# ---------------------------------------------------------------- 4. installation
$atvLog = "C:\Users\ghitu\AppData\Roaming\atvloadly\log\task_1.log"
$atvIpa = "C:\Users\ghitu\AppData\Roaming\atvloadly\ipa\1\app.ipa"

if (Test-Path (Split-Path $atvIpa)) {
  Copy-Item $ipa $atvIpa -Force
  Log "IPA copie dans ATV Loadly"

  try {
    python -c "import sqlite3,os; c=sqlite3.connect(os.path.expandvars(r'%APPDATA%\atvloadly\app.db')); c.execute('update installed_apps set version=? where id=1',('$version',)); c.commit(); c.close(); print('db ok')" 2>&1 | ForEach-Object { Log $_ }
  } catch { Log ("db erreur : " + $_.Exception.Message) }

  $posted = Get-Date
  $ok = $false
  for ($try = 1; $try -le 3; $try++) {
    try {
      Invoke-RestMethod -Method Post -Uri "http://127.0.0.1:5533/api/apps/1/reinstall" -ContentType "application/json" -Body '{"force":true}' -TimeoutSec 90 | Out-Null
      Log ("reinstall demande (essai $try)")
      $posted = Get-Date
      $ok = $true
      break
    } catch {
      Log ("reinstall erreur : " + $_.Exception.Message + " - ATV Loadly est-il ouvert ?")
      Start-Sleep -Seconds 15
    }
  }

  if ($ok) {
    $installed = $false
    for ($i = 0; $i -lt 90; $i++) {
      Start-Sleep -Seconds 5
      if (!(Test-Path $atvLog)) { continue }
      try {
        # ATV Loadly reecrit ce journal a chaque installation : on relit tout
        # et on compare la date du fichier avec celle de la demande.
        $info = Get-Item $atvLog
        if ($info.LastWriteTime -lt $posted.AddSeconds(-20)) { continue }
        $txt = Get-Content -Path $atvLog -Raw -ErrorAction Stop
        if ($txt -match "Installation complete") {
          Log "installation OK : 2.13 installee sur l'Apple TV"
          $installed = $true
          break
        }
      } catch { Log ("lecture log atv : " + $_.Exception.Message) }
    }
    if (-not $installed) { Log "installation non confirmee : regarde ATV Loadly." }
  }
} else {
  Log "dossier ATV Loadly introuvable : installe l'IPA a la main"
}

# ---------------------------------------------------------------- 5. captures
Start-Sleep -Seconds 25
foreach ($tag in @("a", "b", "c")) {
  $png = Join-Path $outRoot ("atv-v213-" + $tag + ".png")
  for ($i = 0; $i -lt 4; $i++) {
    try {
      $shot = Invoke-WebRequest -Method Post -Uri "http://127.0.0.1:5533/api/devices/$device/screenshot" -TimeoutSec 45
      $content = $shot.Content
      if ($content -is [byte[]] -and $content.Length -gt 500 -and $content[0] -eq 0x89) {
        [IO.File]::WriteAllBytes($png, $content)
        Log ("capture : " + $png + " (" + (Get-Item $png).Length + " octets)")
        break
      }
      $text = if ($content -is [byte[]]) { [Text.Encoding]::UTF8.GetString($content) } else { [string]$content }
      if ($text.Length -gt 40) {
        $json = $text | ConvertFrom-Json
        $b64 = $null
        if ($json.data.data) { $b64 = $json.data.data }
        elseif ($json.data) { $b64 = [string]$json.data }
        elseif ($json.image) { $b64 = [string]$json.image }
        if ($b64) {
          [IO.File]::WriteAllBytes($png, [Convert]::FromBase64String($b64))
          Log ("capture : " + $png + " (" + (Get-Item $png).Length + " octets)")
          break
        }
      }
      Log "reponse de capture inattendue"
    } catch { Log ("capture erreur : " + $_.Exception.Message) }
    Start-Sleep -Seconds 10
  }
  Start-Sleep -Seconds 12
}

gh workflow enable $workflow 2>&1 | Out-Null

Log "TERMINE"
Write-Output ""
Write-Output "Sur l'Apple TV : le journal doit afficher 2.13 (build 34)."
Write-Output "Teste : une chaine, un changement de chaine, un film, l'appui long sur une chaine puis sur une categorie."
Read-Host "Appuie sur Entree pour fermer"
