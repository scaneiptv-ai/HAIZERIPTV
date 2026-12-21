# ============================================================================
#  diag-stalker.ps1 - interroge TON portail Stalker et montre ses reponses
#
#  A quoi ca sert : l'application tvOS affiche « aucune adresse de lecture ».
#  Ce message ne dit pas POURQUOI. Ce script pose les memes questions que
#  l'application, mais depuis ton PC, et affiche le texte brut du portail :
#     - le jeton est-il accepte ?
#     - la liste des chaines arrive-t-elle ?
#     - create_link renvoie-t-il un lien, un identifiant, ou un refus ?
#     - quelle est l'adresse finale, et dans quel format (ts, m3u8, mkv) ?
#     - et pour une VOD, quel conteneur est servi ?
#
#  Ce que ca ne fait pas : aucune lecture, aucun telechargement, aucun envoi.
#  C'est de la lecture seule sur ton abonnement.
#
#  Usage :
#    powershell -NoProfile -ExecutionPolicy Bypass -File .\diag-stalker.ps1
#    ... -Portal "http://monfournisseur.com/c/" -Mac "00:1A:79:12:34:56"
#
#  Tout est ecrit dans diag-stalker.log a cote de ce script.
# ============================================================================

param(
  [string]$Portal = "",
  [string]$Mac    = ""
)

$ErrorActionPreference = "Continue"

$logFile = Join-Path $PSScriptRoot "diag-stalker.log"
Set-Content -Path $logFile -Value "" -Encoding UTF8

function Log($m) {
  Write-Host $m
  Add-Content -Path $logFile -Value $m -Encoding UTF8
}

if (-not $Portal) { $Portal = Read-Host "Adresse du portail (ex: http://monfournisseur.com/c/)" }
if (-not $Mac)    { $Mac    = Read-Host "Adresse MAC Stalker (ex: 00:1A:79:12:34:56)" }
$Mac = $Mac.Trim().ToUpper()

# ---------------------------------------------------------------- la base
$url = $Portal.Trim()
if ($url -notmatch "^https?://") { $url = "http://" + $url }
while ($url.EndsWith("/")) { $url = $url.Substring(0, $url.Length - 1) }
$lower = $url.ToLower()
foreach ($tail in @("/portal.php", "/load.php", "/c")) {
  if ($lower.EndsWith($tail)) {
    $url = $url.Substring(0, $url.Length - $tail.Length)
    while ($url.EndsWith("/")) { $url = $url.Substring(0, $url.Length - 1) }
    break
  }
}

$endpoints = @(
  "$url/portal.php",
  "$url/server/load.php",
  "$url/stalker_portal/server/load.php",
  "$url/c/portal.php"
)

$ua = "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3"
$baseHeaders = @{
  "X-User-Agent" = "Model: MAG250; Link: WiFi"
  "Referer"      = "$url/c/"
  "Accept"       = "*/*"
  "Cookie"       = "mac=$Mac; stb_lang=fr; timezone=Europe/Paris"
}

Log "============================================================"
Log ("Date      : " + (Get-Date).ToString("yyyy-MM-dd HH:mm:ss"))
Log ("Portail   : " + $Portal)
Log ("MAC       : " + $Mac)
Log ("Base      : " + $url)
Log "============================================================"

function Demande($u, $token) {
  $h = @{}
  foreach ($k in $baseHeaders.Keys) { $h[$k] = $baseHeaders[$k] }
  if ($token) {
    $h["Authorization"] = "Bearer $token"
    $h["Cookie"] = "mac=$Mac; stb_lang=fr; timezone=Europe/Paris; token=$token"
  }
  try {
    $r = Invoke-WebRequest -Uri $u -Headers $h -UserAgent $ua -UseBasicParsing -TimeoutSec 25
    return @{ code = [int]$r.StatusCode; body = [string]$r.Content }
  } catch {
    $resp = $_.Exception.Response
    if ($resp) {
      try {
        $flux = $resp.GetResponseStream()
        $sr = New-Object System.IO.StreamReader($flux)
        $txt = $sr.ReadToEnd()
        return @{ code = [int]$resp.StatusCode; body = $txt }
      } catch { }
    }
    return @{ code = 0; body = ("ERREUR RESEAU : " + $_.Exception.Message) }
  }
}

function Montre($titre, $res) {
  Log ""
  Log ("=== " + $titre)
  Log ("    HTTP " + $res.code)
  $b = $res.body
  if ($null -eq $b) { $b = "" }
  $b = $b -replace "\r", ""
  if ($b.Length -gt 900) { $b = $b.Substring(0, 900) + "   [...]" }
  Log ("    " + $b)
}

function Champ($texte, $cle) {
  $m = [regex]::Match($texte, '"' + $cle + '"\s*:\s*"([^"]*)"')
  if ($m.Success) { return ($m.Groups[1].Value -replace '\\/', '/') }
  $m = [regex]::Match($texte, '"' + $cle + '"\s*:\s*(-?\d+)')
  if ($m.Success) { return $m.Groups[1].Value }
  return ""
}

# ---------------------------------------------------------------- 1. endpoints
$endpoint = ""
$token = ""
foreach ($ep in $endpoints) {
  $r = Demande ($ep + "?type=stb&action=handshake&JsHttpRequest=1-xml") $null
  Montre ("handshake sur " + $ep) $r
  $t = Champ $r.body "token"
  if ($t) { $endpoint = $ep; $token = $t; break }
}

if (-not $token) {
  Log ""
  Log "VERDICT : aucun jeton. Le portail refuse cette MAC, ou la session est deja"
  Log "ouverte ailleurs (une seule connexion a la fois sur beaucoup de portails)."
  Log "Essaie en fermant l'application sur l'Apple TV, puis relance ce script."
  exit 1
}

Log ""
Log ("JETON OK sur " + $endpoint)
Log ("Jeton : " + $token)

# ---------------------------------------------------------------- 2. profil
$r = Demande ($endpoint + "?type=stb&action=get_profile&hd=1&ver=ImageDescription%3A%200.2.18-r23-250&num_banks=2&sn=0123456789ABCDEF&stb_type=MAG250&client_type=STB&image_version=218&video_out=hdmi&device_id=&device_id2=&signature=&auth_second_step=1&hw_version=1.7-BD-00&JsHttpRequest=1-xml") $token
Montre "get_profile" $r

# ---------------------------------------------------------------- 3. chaines
$r = Demande ($endpoint + "?type=itv&action=get_genres&JsHttpRequest=1-xml&token=$token") $token
Montre "get_genres" $r

$liste = Demande ($endpoint + "?type=itv&action=get_all_channels&JsHttpRequest=1-xml&token=$token") $token
Montre "get_all_channels" $liste

$cmd = ""
if ($liste.body -match '"cmd"\s*:\s*"([^"]+)"') {
  $cmd = $Matches[1] -replace '\\/', '/'
}

if (-not $cmd) {
  $page = Demande ($endpoint + "?type=itv&action=get_ordered_list&genre=*&p=1&JsHttpRequest=1-xml&token=$token") $token
  Montre "get_ordered_list p=1" $page
  if ($page.body -match '"cmd"\s*:\s*"([^"]+)"') {
    $cmd = $Matches[1] -replace '\\/', '/'
  }
}

if (-not $cmd) {
  Log ""
  Log "VERDICT : le portail ne renvoie aucune chaine. La liste est fermee pour cette MAC."
  exit 1
}

$propre = ($cmd -replace "^ffmpeg\s+", "").Trim()
Log ""
Log ("PREMIERE CHAINE : " + $propre)

# ---------------------------------------------------------------- 4. le lien
$enc  = [uri]::EscapeDataString($cmd)
$enc2 = [uri]::EscapeDataString($propre)

$suffixe = "&series=0&forced_storage=&disable_ad=0&download=0&force_ch_link_check=0"

$a = Demande ($endpoint + "?type=itv&action=create_link&cmd=" + $enc + $suffixe + "&JsHttpRequest=1-xml&token=$token") $token
Montre "create_link (cmd complet)" $a

$b = Demande ($endpoint + "?type=itv&action=create_link&cmd=" + $enc2 + $suffixe + "&JsHttpRequest=1-xml&token=$token") $token
Montre "create_link (adresse seule)" $b

$id = Champ $a.body "id"
if (-not $id) { $id = Champ $b.body "id" }
if ($id) {
  $c = Demande ($endpoint + "?type=itv&action=get_link&id=" + [uri]::EscapeDataString($id) + "&cat_id=&series=&forced_storage=&disable_ad=0&download=0&JsHttpRequest=1-xml&token=$token") $token
  Montre ("get_link&id=" + $id) $c
}

# ---------------------------------------------------------------- 5. la VOD
$vod = Demande ($endpoint + "?type=vod&action=get_ordered_list&genre=*&p=1&JsHttpRequest=1-xml&token=$token") $token
Montre "VOD : get_ordered_list p=1" $vod

$cmdVod = ""
if ($vod.body -match '"cmd"\s*:\s*"([^"]+)"') { $cmdVod = $Matches[1] -replace '\\/', '/' }
$idVod = ""
if ($vod.body -match '"(?:id|video_id)"\s*:\s*"?(\d+)"?') { $idVod = $Matches[1] }

if ($cmdVod) {
  Log ""
  Log ("PREMIER FILM : " + $cmdVod)
  $d = Demande ($endpoint + "?type=vod&action=create_link&cmd=" + [uri]::EscapeDataString($cmdVod) + "&series=&forced_storage=&disable_ad=0&download=0&JsHttpRequest=1-xml&token=$token") $token
  Montre "VOD : create_link (cmd)" $d
}

if ($idVod) {
  $e = Demande ($endpoint + "?type=vod&action=create_link&id=" + $idVod + "&series=&forced_storage=&disable_ad=0&download=0&JsHttpRequest=1-xml&token=$token") $token
  Montre ("VOD : create_link (id=" + $idVod + ")") $e
}

Log ""
Log "============================================================"
Log "Envoie le fichier diag-stalker.log (il est a cote de ce script)."
Log "Il contient la reponse exacte du portail : c'est avec ca que la"
Log "lecture sera corrigee, pas avec des suppositions."
Log "============================================================"
