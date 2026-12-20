# ============================================================================
#  HAIZER IPTV 2.12 - envoi du code, build GitHub, installation Apple TV, captures
#  Nouveautes :
#    - bandeau d'infos plein ecran (EPG, programme suivant, horaires) auto-masque
#    - zapping sans ecran noir (double lecteur, bascule quand le flux est pret)
#    - films : plus d'erreur de lecture (variantes de conteneur en secours)
#    - reprise des films deja commences + "Depuis le debut"
#    - avance / recul de 30 s avec la telecommande
#    - option "Ajouter aux favoris" partout (plein ecran, liste, fiches)
#    - filtre d'import : chaines arabes et francaises uniquement
#  Usage :  powershell -ExecutionPolicy Bypass -File .\build_v212.ps1
# ============================================================================
$ErrorActionPreference = "Continue"

$repo    = "C:\Users\ghitu\AccioWork\2026-12-16-13-09-05-232-d7b2d9d6\HAIZERIPTV"
$ghRepo  = "scaneiptv-ai/HAIZERIPTV"
$branch  = "main"
$version = "2.12"
$workflow = "456482539"
$device   = "113c862571fc715c24d17d38c2178144"
$outRoot  = Split-Path $repo

$files = @(
  "project.yml",
  "HAIZERIPTV/App/RootView.swift",
  "HAIZERIPTV/Services/AppModel.swift",
  "HAIZERIPTV/Services/ContentFilter.swift",
  "HAIZERIPTV/Storage/LibraryStore.swift",
  "HAIZERIPTV/Player/PreviewPlayer.swift",
  "HAIZERIPTV/Player/PlayerModel.swift",
  "HAIZERIPTV/Player/PlayerScreen.swift",
  "HAIZERIPTV/Views/VodSeriesViews.swift",
  "HAIZERIPTV/Views/ChannelBrowserView.swift"
)

$logFile = Join-Path $repo "build_v212.log"
Remove-Item $logFile -Force -ErrorAction SilentlyContinue

function Log($m) {
  $line = ("[{0}] {1}" -f (Get-Date -Format "HH:mm:ss"), $m)
  Write-Output $line
  try { Add-Content -Path $logFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue } catch { }
}

# ---------------------------------------------------------------- 0. controle gh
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

# ---------------------------------------------------------------- 0bis. pas de build au fil de l'eau
# Le workflow se declenche aussi sur "push" : sans cette pause, chaque fichier
# envoye lancerait une compilation complete. On le desactive pendant l'envoi.
gh workflow disable $workflow 2>&1 | Out-Null
Log "workflow mis en pause pendant l'envoi du code"

# ---------------------------------------------------------------- 1. envoi du code
$envoyes = 0
$manquants = 0
foreach ($f in $files) {
  $local = Join-Path $repo $f
  if (!(Test-Path $local)) { Log ("ABSENT en local : " + $f); $manquants++; continue }

  $text = [IO.File]::ReadAllText($local, [Text.Encoding]::UTF8)
  $b64  = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))

  $sha = $null
  $existing = gh api "repos/$ghRepo/contents/${f}?ref=$branch" --jq ".sha" 2>$null
  if ($LASTEXITCODE -eq 0 -and $existing) { $sha = ($existing | Select-Object -First 1).Trim() }

  # Un fichier deja present sur le depot doit avoir un sha : sinon le chemin est
  # faux et l'envoi creerait un doublon (deux fois le meme type = build casse).
  if (-not $sha) {
    Log ("ATTENTION chemin introuvable sur le depot, ignore : " + $f)
    $manquants++
    continue
  }

  $body = @{
    message = "v$version : bandeau infos + EPG, zapping sans ecran noir, films fiables, reprise, +-30s, favoris, filtre arabe/francais"
    content = $b64
    branch  = $branch
  }
  if ($sha) { $body.sha = $sha }

  $tmp = Join-Path $env:TEMP ("ghput-" + [guid]::NewGuid().ToString("N") + ".json")
  [IO.File]::WriteAllText($tmp, ($body | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
  $out = gh api --method PUT "repos/$ghRepo/contents/$f" --input $tmp --jq ".content.path" 2>&1
  Remove-Item $tmp -Force -ErrorAction SilentlyContinue
  if ($LASTEXITCODE -eq 0) { $envoyes++ }
  Log ("envoi {0} -> {1}" -f $f, (($out | Out-String).Trim()))
}

if ($envoyes -eq 0 -or $manquants -gt 0) {
  Log ("ARRET : {0} fichier(s) envoye(s), {1} probleme(s). Rien n'a ete compile." -f $envoyes, $manquants)
  gh workflow enable $workflow 2>&1 | Out-Null
  Read-Host "Appuie sur Entree pour fermer"
  exit 1
}

gh workflow enable $workflow 2>&1 | Out-Null
Log "workflow reactive"
Start-Sleep -Seconds 8

# ---------------------------------------------------------------- 2. build
$runners  = @("macos-15-intel", "macos-latest", "macos-14")
$runId    = $null

for ($attempt = 0; $attempt -lt $runners.Count; $attempt++) {
  $runner = $runners[$attempt]
  Log ("tentative {0} sur {1}" -f ($attempt + 1), $runner)
  gh workflow run $workflow --ref $branch -f runner=$runner 2>&1 | Out-Null
  Start-Sleep -Seconds 20

  $id = (gh run list --limit 1 --json databaseId --jq ".[0].databaseId" 2>$null | Select-Object -First 1)
  if (-not $id) { Log "aucun run detecte"; Start-Sleep -Seconds 30; continue }
  Log ("run " + $id)

  $conclusion = ""
  for ($i = 0; $i -lt 90; $i++) {
    $j = gh run view $id --json status,conclusion 2>$null | ConvertFrom-Json
    if ($j.status -eq "completed") { $conclusion = $j.conclusion; break }
    Start-Sleep -Seconds 20
  }
  Log ("run {0} -> {1}" -f $id, $conclusion)

  if ($conclusion -eq "success") { $runId = $id; break }

  gh run view $id --log-failed 2>&1 | Select-String "error:" | Select-Object -First 15 | ForEach-Object { Log ("  " + $_) }
  Start-Sleep -Seconds 25
}

if (-not $runId) {
  Log "ABANDON : aucune compilation reussie (voir les erreurs ci-dessus)."
  Read-Host "Appuie sur Entree pour fermer"
  exit 1
}

# ---------------------------------------------------------------- 3. IPA
$dist = Join-Path $repo "dist-v212"
Remove-Item -Recurse -Force $dist -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $dist | Out-Null
gh run download $runId -n HAIZERIPTV-tvOS-unsigned -D $dist 2>&1 | Out-Null
$ipaItem = Get-ChildItem $dist -Recurse -Filter *.ipa | Select-Object -First 1
if (-not $ipaItem) { Log "aucun IPA dans l'artefact"; Read-Host "Entree"; exit 1 }
$ipa = $ipaItem.FullName
Log ("IPA : " + (Get-Item $ipa).Length + " octets")

# ---------------------------------------------------------------- 4. installation
$atvLog = "C:\Users\ghitu\AppData\Roaming\atvloadly\log\task_1.log"
$offset = 0
if (Test-Path $atvLog) { $offset = (Get-Item $atvLog).Length }

$atvIpa = "C:\Users\ghitu\AppData\Roaming\atvloadly\ipa\1\app.ipa"
if (Test-Path (Split-Path $atvIpa)) {
  Copy-Item $ipa $atvIpa -Force
  Log "IPA copie dans ATV Loadly"

  try {
    python -c "import sqlite3,os; c=sqlite3.connect(os.path.expandvars(r'%APPDATA%\atvloadly\app.db')); c.execute('update installed_apps set version=? where id=1',('$version',)); c.commit(); c.close(); print('db ok')" 2>&1 | ForEach-Object { Log $_ }
  } catch { Log ("db erreur : " + $_.Exception.Message) }

  $ok = $false
  for ($try = 1; $try -le 3; $try++) {
    try {
      $r = Invoke-RestMethod -Method Post -Uri "http://127.0.0.1:5533/api/apps/1/reinstall" -ContentType "application/json" -Body '{"force":true}' -TimeoutSec 90
      Log ("reinstall demande (essai $try)")
      $ok = $true
      break
    } catch {
      Log ("reinstall erreur : " + $_.Exception.Message + " - ATV Loadly est-il ouvert ?")
      Start-Sleep -Seconds 15
    }
  }

  if ($ok) {
    $installed = $false
    for ($i = 0; $i -lt 60; $i++) {
      Start-Sleep -Seconds 5
      if (!(Test-Path $atvLog)) { continue }
      try {
        $fs = [IO.File]::Open($atvLog, 'Open', 'Read', 'ReadWrite')
        $len = $fs.Length - $offset
        if ($len -le 0) { $fs.Close(); continue }
        $fs.Seek($offset, 'Begin') | Out-Null
        $buf = New-Object byte[] $len
        $fs.Read($buf, 0, $len) | Out-Null
        $fs.Close()
        $txt = [Text.Encoding]::UTF8.GetString($buf)
        if ($txt -match "Installation complete" -or $txt -match "Installation progress: 100") {
          Log "installation OK (2.12 installee sur l'Apple TV)"
          $installed = $true
          break
        }
      } catch { Log ("lecture log atv : " + $_.Exception.Message) }
    }
    if (-not $installed) { Log "installation non confirmee : regarde ATV Loadly (l'app a peut-etre deja redemarre)." }
  }
} else {
  Log "dossier ATV Loadly introuvable : installe l'IPA a la main"
}

# ---------------------------------------------------------------- 5. captures
Start-Sleep -Seconds 20
foreach ($tag in @("a", "b", "c")) {
  $png = Join-Path $outRoot ("atv-v212-" + $tag + ".png")
  for ($i = 0; $i -lt 4; $i++) {
    try {
      $shot = Invoke-WebRequest -Method Post -Uri "http://127.0.0.1:5533/api/devices/$device/screenshot" -TimeoutSec 45
      if ($shot.RawContentLength -gt 500) {
        $b64 = ($shot.Content | ConvertFrom-Json).data.data
        [IO.File]::WriteAllBytes($png, [Convert]::FromBase64String($b64))
        Log ("capture : " + $png + " (" + (Get-Item $png).Length + " octets)")
        break
      }
    } catch { Log ("capture erreur : " + $_.Exception.Message) }
    Start-Sleep -Seconds 10
  }
  Start-Sleep -Seconds 12
}

gh workflow enable $workflow 2>&1 | Out-Null

Log "TERMINE"
Write-Output ""
Write-Output "Ouvre HAIZER IPTV sur l'Apple TV, lance une chaine puis un film, et dis-moi."
Read-Host "Appuie sur Entree pour fermer"
