# ============================================================================
#  HAIZER IPTV 2.24 - apercu du direct, zapping gauche/droite, films importes
#
#  Contenu de la mise a jour :
#    - Icone : jeu d'images en couches (.brandassets) pour l'ecran d'accueil
#      tvOS, la ou un AppIcon.appiconset donnait un carre blanc.
#    - Liste complete : plus de plafond a 30 000 contenus ni de limite de
#      pages Stalker ; films et series sont importes en entier.
#    - Jaquettes : plusieurs champs d'image lus (screenshot, cover, poster,
#      movie_image...) et adresses relatives completees par celle du portail.
#    - Zone : contenu France + monde arabe seulement (Allemagne, Albanie,
#      pays de l'Est... ecartes), direct, films et series.
#    - Stalker : films et series charges en parallele (import plus court).
#    - 2.19 : pages Stalker demandees huit par huit (import divise).
#    - 2.19 : la derniere playlist choisie gagne tout de suite ; l'import
#      precedent s'arrete au lieu d'afficher « Mise a jour en attente... ».
#    - 2.20 : chaque famille (direct, films, series) s'affiche des qu'elle est
#      arrivee. Fini le « 0 films - 0 series » qui restait plusieurs minutes
#      alors que les films etaient deja la (methode de l'APK Android de
#      reference : un type de media = une ecriture, sans attendre les autres).
#    - 2.21 : une seule porte avant le lecteur. La reponse du portail est
#      nettoyee (commande ffmpeg, -i, guillemets, &amp;, espaces, chemin
#      relatif) et validee : http(s) part vers AVPlayer, udp/rtsp/rtmp part
#      vers libVLC. Plus aucune valeur brute ne peut sortir en -1002, et le
#      journal note le lien retenu ou le refus exact du portail.
#    - 2.22 : session « watchdog » du portail, comme une box MAG. Envoi de
#      watchdog init=1 juste avant create_link sur le direct, puis init=0
#      toutes les 25 s pendant la lecture (arrete a la sortie du lecteur).
#      Sans cette session, plusieurs CDN refusent le flux (403 / Operation
#      Stopped) alors que le lien rendu par le portail est valide.
#    - 2.23 : le direct publie eteint tout de suite l'indicateur de chargement,
#      sans attendre la fin des films et des series.
#    - 2.24 : apercu du direct Stalker dans la liste. Le petit ecran restait noir
#      au survol d'une chaine et ne s'allumait qu'en plein ecran : l'apercu
#      passait par AVPlayer alors que le direct MAG est du MPEG-TS derriere une
#      redirection 302, lisible seulement par libVLC. L'apercu a desormais son
#      propre moteur libVLC (et sa propre surface), avec les en-tetes du portail.
#    - 2.24 : zapping. Fleches gauche/droite changent de chaine en plein ecran (haut
#      et bas ne zappent plus), la session du portail n'est plus attendue avant
#      create_link quand elle vient d'etre ouverte, et le tampon libVLC du direct
#      passe de 1,5 s a 700 ms.
#    - 2.24 : films et series. Le portail ne rend rien avec genre=*, donc le
#      catalogue VOD sortait vide et rien n'etait enregistre. Chaque genre est
#      maintenant demande separement et fusionne sans doublon.
#    - 2.24 : fluidite. Retrouver un contenu par son identifiant se fait par
#      table (index) au lieu de parcourir 16 000 elements a chaque ligne
#      affichee : c'est ce qui provoquait les figues pendant la navigation.
#    - 2.24 : playlist. Le catalogue enregistre juste apres le direct est marque
#      « incomplet » : il s'affiche tout de suite au lancement et les films se
#      resynchronisent derriere, au lieu d'attendre 12 h.
# ----------------------------------------------------------------------------
#    - NOUVEAU : libVLC (TVVLCKit) embarque dans l'application. AVFoundation ne
#      decode que MP4/MOV, HLS et MPEG-TS ; libVLC lit le fichier lui-meme, avec
#      ses propres decodeurs. Les MKV du fournisseur se lisent donc sur l'Apple
#      TV, sans conversion ni serveur intermediaire.
#    - AppModel : un MKV n'est plus refuse. L'adresse est transmise au lecteur
#      avec le drapeau useVLC, et le moteur change tout seul.
#    - Lecteur : VLCEngine + VLCSurface (libVLC), OSD, barre de progression,
#      pause, sauts de 30 s et reprise la ou on s'etait arrete.
#    - Workflow : pod install (TVVLCKit) et compilation du .xcworkspace.
#    - Catalogue sur disque : la playlist (direct + films + series) est ecrite
#      lors de l'ajout, puis relue en local. Changer de source est instantane,
#      meme apres une relance, et la synchro se fait derriere.
#    - Stalker : catalogue complet (direct + films + series), anti-cache proxy,
#      create_link/get_link par identifiant, saisons et episodes.
#
#  Usage :  powershell -ExecutionPolicy Bypass -File .\build_v214.ps1
# ============================================================================
$ErrorActionPreference = "Continue"

$repo    = "C:\Users\ghitu\AccioWork\2026-12-16-13-09-05-232-d7b2d9d6\HAIZERIPTV"
$ghRepo  = "scaneiptv-ai/HAIZERIPTV"
$branch  = "main"
$version = "2.24"
$workflow = "456482539"
$device   = "113c862571fc715c24d17d38c2178144"
$outRoot  = Split-Path $repo

# Les commandes « gh run ... » ont besoin d'un depot courant : lancees depuis
# C:\WINDOWS\system32 elles repondent vide (« aucun run detecte ») alors que la
# compilation tourne tres bien sur GitHub. On se place donc dans le depot.
Set-Location -LiteralPath $repo

# Fichiers modifies dans cette version.
$files = @(
  "project.yml",
  "HAIZERIPTV/App/RootView.swift",
  "HAIZERIPTV/Models/Models.swift",
  "HAIZERIPTV/Views/VodSeriesViews.swift",
  "HAIZERIPTV/Player/PlayerModel.swift",
  "HAIZERIPTV/Player/PlayerScreen.swift",
  "HAIZERIPTV/Player/VLCEngine.swift",
  "HAIZERIPTV/Player/PreviewPlayer.swift",
  "HAIZERIPTV/Services/AppModel.swift",
  "HAIZERIPTV/Services/CatalogCache.swift",
  "HAIZERIPTV/Services/ContentFilter.swift",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/HomeScreen.imagestack/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/HomeScreen.imagestack/Front.imagestacklayer/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/HomeScreen.imagestack/Middle.imagestacklayer/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/HomeScreen.imagestack/Back.imagestacklayer/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/AppStore.imagestack/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/AppStore.imagestack/AppStore.imagestacklayer/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/AppStore.imagestack/AppStore.imagestacklayer/Content.imageset/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/AppStore.imagestack/AppStoreBack.imagestacklayer/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/AppStore.imagestack/AppStoreBack.imagestacklayer/Content.imageset/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/HomeScreen.imagestack/Front.imagestacklayer/Content.imageset/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/HomeScreen.imagestack/Middle.imagestacklayer/Content.imageset/Contents.json",
  "HAIZERIPTV/Assets.xcassets/BrandAssets.brandassets/HomeScreen.imagestack/Back.imagestacklayer/Content.imageset/Contents.json",
  "HAIZERIPTV/Services/StreamProbe.swift",
  "HAIZERIPTV/Services/StreamAddress.swift",
  "HAIZERIPTV/Services/StalkerService.swift",
  "HAIZERIPTV/Storage/SettingsStore.swift",
  "HAIZERIPTV/Views/GeneralSettingsView.swift",
  "HAIZERIPTV/Views/CatalogView.swift",
  "HAIZERIPTV/Views/ChannelBrowserView.swift",
  "HAIZERIPTV/Views/SourcesView.swift",
  "Podfile",
  ".github/workflows/build-ipa.yml"
)

# Fichiers qui n'existent pas encore sur le depot : crees au premier envoi.
$newFiles = @(
  "HAIZERIPTV/Player/VLCEngine.swift",
  "HAIZERIPTV/Services/CatalogCache.swift",
  "Podfile"
)

$logFile = Join-Path $repo "build_v216.log"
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
$echecs  = 0
foreach ($f in $files) {
  $local = Join-Path $repo $f
  if (!(Test-Path $local)) { Log ("ABSENT en local : " + $f); continue }

  $text = [IO.File]::ReadAllText($local, [Text.Encoding]::UTF8)
  $b64  = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($text))

  $body = @{
    message = "v2.24 : apercu du direct par libVLC + zapping gauche/droite sans attente + films et series demandes genre par genre"
    content = $b64
    branch  = $branch
  }

  # Le fichier existe-t-il deja sur le depot ? Si oui son sha est obligatoire
  # pour le mettre a jour ; sinon on le cree. Les fichiers livres une premiere
  # fois (VLCEngine, CatalogCache, Podfile) existent desormais : les traiter
  # comme « nouveaux » faisait echouer l'envoi en 422 « sha wasn't supplied ».
  $existing = gh api "repos/$ghRepo/contents/${f}?ref=$branch" --jq ".sha" 2>$null
  $sha = $null
  if ($LASTEXITCODE -eq 0 -and $existing) { $sha = ($existing | Select-Object -First 1).Trim() }
  if ($sha) {
    $body["sha"] = $sha
  } else {
    Log ("creation sur le depot : " + $f)
    $body.Remove("sha")
  }

  $tmp = Join-Path $env:TEMP ("ghput-" + [guid]::NewGuid().ToString("N") + ".json")
  [IO.File]::WriteAllText($tmp, ($body | ConvertTo-Json -Compress), (New-Object Text.UTF8Encoding($false)))
  $out = gh api --method PUT "repos/$ghRepo/contents/$f" --input $tmp --jq ".content.path" 2>&1
  Remove-Item $tmp -Force -ErrorAction SilentlyContinue
  if ($LASTEXITCODE -eq 0) { $envoyes++ } else { $echecs++ }
  Log ("envoi {0} -> {1}" -f $f, (($out | Out-String).Trim()))
}

# Un envoi partiel produisait une compilation sur du code incomplet : on
# s'arrete ici plutot que de perdre quinze minutes pour rien.
if ($echecs -gt 0) {
  Log ("ARRET : $echecs fichier(s) n'ont pas pu etre envoyes. Aucune compilation lancee.")
  gh workflow enable $workflow 2>&1 | Out-Null
  Read-Host "Appuie sur Entree pour fermer"
  exit 1
}

if ($envoyes -lt 5) {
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
$dist = Join-Path $repo "dist-v215"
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
          Log "installation OK : $version installee sur l'Apple TV"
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

# ---------------------------------------------------------------- 5. captures (best effort)
Start-Sleep -Seconds 20
foreach ($tag in @("a", "b")) {
  # ATV Loadly renvoie du JPEG (FF D8), pas du PNG : on garde l'extension qui
  # correspond au contenu, sinon l'image parait corrompue quand on l'ouvre.
  $png = Join-Path $outRoot ("atv-v216-" + $tag + ".jpg")
  if (Test-Path $png) { Remove-Item $png -Force -ErrorAction SilentlyContinue }
  for ($i = 0; $i -lt 2; $i++) {
    try {
      # Requete .NET : Invoke-WebRequest de PowerShell 5.1 passe par le moteur
      # Internet Explorer et refuse de lire du binaire sans -UseBasicParsing
      # (« Operation annulee pour des raisons de securite »).
      $req = [System.Net.WebRequest]::Create("http://127.0.0.1:5533/api/devices/$device/screenshot")
      $req.Method = "POST"
      $req.ContentLength = 0
      $req.Timeout = 30000
      $resp = $req.GetResponse()
      $ms = New-Object System.IO.MemoryStream
      $resp.GetResponseStream().CopyTo($ms)
      $content = $ms.ToArray()
      $resp.Close()
      $ms.Dispose()
      $isPng = $content -is [byte[]] -and $content.Length -gt 500 -and $content[0] -eq 0x89
      $isJpeg = $content -is [byte[]] -and $content.Length -gt 500 -and $content[0] -eq 0xFF -and $content[1] -eq 0xD8
      if ($isPng -or $isJpeg) {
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
      Log "capture indisponible (l'Apple TV ne repond pas a la capture)"
    } catch { Log ("capture erreur : " + $_.Exception.Message) }
    Start-Sleep -Seconds 8
  }
}

gh workflow enable $workflow 2>&1 | Out-Null

Log "TERMINE"
Write-Output ""
Write-Output "Sur l'Apple TV : Reglages doit afficher 2.24 (build 46), et l'icone HAIZER reste en place."
Write-Output "Teste : 1) LISTE DU DIRECT - en passant le curseur sur une chaine, le petit ecran doit s'allumer"
Write-Output "           avec le son, sans passer en plein ecran."
Write-Output "        2) PLEIN ECRAN - fleches GAUCHE / DROITE changent de chaine (haut / bas ne zappent plus)."
Write-Output "        3) FILMS / SERIES - les compteurs ne doivent plus rester a 0."
Write-Output "        4) PLAYLISTS - bascule instantanee, et relance de l'app = contenu direct, sans reimport."
Write-Output "Si un point ne marche pas, ouvre Reglages > Journal technique et envoie-moi les lignes SOURCE et LECTURE."
Read-Host "Appuie sur Entree pour fermer"
