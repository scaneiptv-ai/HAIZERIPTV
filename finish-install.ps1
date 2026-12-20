# ============================================================================
#  finish-install.ps1 - nettoie la file, lance la compilation, installe l'IPA
#
#  Pourquoi ce script existe : lance depuis C:\WINDOWS\system32, les commandes
#  « gh run ... » n'ont aucun depot courant. Elles echouent alors en silence :
#      - les runs bloques ne sont pas annules,
#      - « gh workflow run » ne lance rien,
#      - les seuls runs crees sont ceux du push, qui restent « queued ».
#
#  Ce script fait tout avec --repo, donc le dossier courant n'a plus
#  d'importance :
#    1. annule les runs bloques,
#    2. demande une compilation sur un runner precis,
#    3. attend la fin (40 min maximum),
#    4. telecharge l'IPA,
#    5. la copie dans ATV Loadly et demande la reinstallation,
#    6. attend « Installation complete » puis prend une capture.
#
#  Usage :
#    powershell -NoProfile -ExecutionPolicy Bypass -File .\finish-install.ps1
#    ... -Runner macos-15-intel     (autre machine, si macos-14 ne demarre pas)
# ============================================================================
param(
  [string]$Repo     = "scaneiptv-ai/HAIZERIPTV",
  [string]$Workflow = "456482539",
  [string]$Branch   = "main",
  [string]$Runner   = "macos-14",
  [string]$Label    = "2.16",
  [switch]$NoBuild
)

$ErrorActionPreference = "Continue"

# Journal en clair : il permet de suivre l'avancement sans regarder l'ecran.
$logFile = Join-Path $PSScriptRoot "install.log"
Set-Content -Path $logFile -Value "" -Encoding UTF8
function Log($m) {
  $line = "[" + (Get-Date).ToString("HH:mm:ss") + "] " + $m
  Write-Host $line
  Add-Content -Path $logFile -Value $line -Encoding UTF8
}

Log ("compte gh : " + ((gh api user --jq .login 2>$null | Select-Object -First 1)))

# ---------------------------------------------------------- 0. workflow actif
# Un envoi de code met le workflow en pause pour eviter les compilations en
# rafale. S'il est reste en pause, aucun declenchement n'est possible : on le
# reactive avant tout le reste.
gh workflow enable $Workflow --repo $Repo 2>&1 | Out-Null
Start-Sleep -Seconds 3
$etat = (gh api "repos/$Repo/actions/workflows/$Workflow" --jq .state 2>$null | Select-Object -First 1)
Log ("etat du workflow : " + $etat)
if ($etat -ne "active") {
  Log "le workflow refuse de s'activer : va dans Actions > build-tvos-ipa > Enable workflow."
  exit 1
}

function RecupereRuns {
  $json = gh run list --repo $Repo --workflow $Workflow --limit 10 --json databaseId,status,conclusion,createdAt 2>$null
  if (-not $json) { return @() }
  return ($json | ConvertFrom-Json)
}

if (-not $NoBuild) {
  # ---------------------------------------------------------- 1. vider la file
  $runs = RecupereRuns
  if (-not $runs -or $runs.Count -eq 0) {
    Log "aucun run visible : gh est-il connecte a ce depot ?"
    Log "verifie avec :  gh auth status"
    exit 1
  }
  foreach ($r in ($runs | Where-Object { $_.status -ne "completed" })) {
    Log ("annulation du run bloque " + $r.databaseId + " (" + $r.status + ")")
    gh run cancel $r.databaseId --repo $Repo 2>&1 | Out-Null
  }
  Start-Sleep -Seconds 8

  # ---------------------------------------------------------- 2. compilation
  Log ("demande de compilation sur " + $Runner)
  gh workflow run $Workflow --repo $Repo --ref $Branch -f runner=$Runner 2>&1 | Out-Null
  Start-Sleep -Seconds 15

  $dejaVu = ($runs | Where-Object { $_.status -ne "completed" } | ForEach-Object { $_.databaseId })
  $run = $null
  for ($i = 0; $i -lt 24; $i++) {
    $candidats = RecupereRuns | Where-Object { $dejaVu -notcontains $_.databaseId }
    if ($candidats) {
      $run = $candidats | Sort-Object { [datetime]$_.createdAt } -Descending | Select-Object -First 1
      Log ("nouveau run " + $run.databaseId)
      break
    }
    Start-Sleep -Seconds 10
  }
  if (-not $run) {
    Log "aucun run cree : le workflow refuse le declenchement manuel,"
    Log "ou le quota Actions du compte est epuise (Settings > Billing)."
    exit 1
  }
} else {
  $runs = RecupereRuns
  if (-not $runs) { Log "aucun run visible"; exit 1 }
  $run = $runs | Sort-Object { [datetime]$_.createdAt } -Descending | Select-Object -First 1
  Log ("run " + $run.databaseId + " -> " + $run.status)
}

# ---------------------------------------------------------- 3. attente
$final = ""
for ($i = 0; $i -lt 120; $i++) {
  $json = gh run view $run.databaseId --repo $Repo --json status,conclusion 2>$null
  if ($json) {
    $j = $json | ConvertFrom-Json
    if ($j.status -eq "completed") { $final = $j.conclusion; break }
    if (-not $j.status) { Log ("etat illisible : " + ($json | Out-String).Trim()) }
  }
  Start-Sleep -Seconds 20
}

if (-not $final) { Log "toujours pas termine apres 40 min : compilation abandonnee."; exit 1 }
Log ("compilation terminee : " + $final)
if ($final -ne "success") {
  gh run view $run.databaseId --repo $Repo --log-failed 2>&1 |
    Select-String "error:" | Select-Object -First 15 | ForEach-Object { Log ("  " + $_) }
  exit 1
}

# ---------------------------------------------------------- 4. l'IPA
$dist = Join-Path $PSScriptRoot "dist-latest"
Remove-Item -Recurse -Force $dist -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $dist | Out-Null
Log "telechargement de l'IPA..."
gh run download $run.databaseId --repo $Repo -n HAIZERIPTV-tvOS-unsigned -D $dist 2>&1 | Out-Null
$ipa = Get-ChildItem $dist -Recurse -Filter *.ipa | Select-Object -First 1
if (-not $ipa) { Log "aucun IPA dans l'artefact."; exit 1 }
Log ("IPA : " + $ipa.Length + " octets")

# ---------------------------------------------------------- 5. ATV Loadly
$slotDir = Join-Path $env:APPDATA "atvloadly\ipa\1"
if (-not (Test-Path $slotDir)) {
  Log ("dossier ATV Loadly introuvable : " + $slotDir)
  Log "ouvre ATV Loadly une premiere fois, puis relance ce script."
  exit 1
}
Copy-Item $ipa.FullName (Join-Path $slotDir "app.ipa") -Force
Log "IPA copiee dans ATV Loadly"

$poste = $false
for ($i = 0; $i -lt 3; $i++) {
  try {
    $req = [System.Net.WebRequest]::Create("http://127.0.0.1:5533/api/apps/1/reinstall")
    $req.Method = "POST"
    $req.ContentType = "application/json"
    $corps = [Text.Encoding]::UTF8.GetBytes('{"force":true}')
    $req.ContentLength = $corps.Length
    $flux = $req.GetRequestStream()
    $flux.Write($corps, 0, $corps.Length)
    $flux.Close()
    $resp = $req.GetResponse()
    $resp.Close()
    Log ("reinstall demande (essai " + ($i + 1) + ")")
    $poste = $true
    break
  } catch {
    Log ("reinstall erreur : " + $_.Exception.Message)
    Start-Sleep -Seconds 10
  }
}
if (-not $poste) {
  Log "installation non lancee : ATV Loadly est-il ouvert et l'Apple TV appairee ?"
  exit 1
}

# ---------------------------------------------------------- 6. confirmation
$atvLog = Join-Path $env:APPDATA "atvloadly\log\task_1.log"
$installe = $false
for ($i = 0; $i -lt 60; $i++) {
  Start-Sleep -Seconds 10
  if (-not (Test-Path $atvLog)) { continue }
  try {
    $txt = Get-Content -Path $atvLog -Raw -ErrorAction Stop
    if ($txt -match "Installation complete") {
      Log ("installation OK : " + $Label + " installee sur l'Apple TV")
      $installe = $true
      break
    }
  } catch { }
}
if (-not $installe) { Log "installation non confirmee : regarde la fenetre ATV Loadly." }

# ---------------------------------------------------------- 7. capture
Start-Sleep -Seconds 15
$snap = Join-Path $PSScriptRoot "snap.ps1"
if (Test-Path $snap) { & $snap }
Log "TERMINE"
