# ============================================================================
#  diag3-stalker.ps1 - va jusqu'au bout : chaine live + URL VOD reelle
#
#  Ce que le deuxieme essai a appris :
#    - le portail ACCEPTE cette MAC (handshake -> jeton),
#    - il est derriere un proxy cache (Server: PremiumProxy,
#      Cache-Control: public, max-age=1200),
#    - une requete sans cookie a recu 0 octet : une reponse vide MISE EN CACHE
#      est servie a la place de la vraie.
#
#  Ce script enchaine donc : handshake -> profil -> chaines -> create_link ->
#  get_link, puis la meme demande VOD, et il compare une demande normale avec
#  une demande forcee a ne pas utiliser le cache. C'est cette comparaison qui
#  dira si le « lien vide » de l'application vient de la.
#
#  Lecture seule sur ton abonnement : aucune chaine n'est lue.
#
#  Usage :
#    powershell -NoProfile -ExecutionPolicy Bypass -File .\diag3-stalker.ps1
# ============================================================================

param(
  [string]$Portal = "http://1.888000.eu/c/",
  [string]$Mac    = "00:1A:79:00:21:31"
)

$ErrorActionPreference = "Continue"

$logFile = Join-Path $PSScriptRoot "diag3-stalker.log"
Set-Content -Path $logFile -Value "" -Encoding UTF8

function Log($m) {
  Write-Host $m
  Add-Content -Path $logFile -Value $m -Encoding UTF8
}

$Mac = $Mac.Trim().ToUpper()

$url = $Portal.Trim()
if ($url -notmatch "^https?://") { $url = "http://" + $url }
while ($url.EndsWith("/")) { $url = $url.Substring(0, $url.Length - 1) }
foreach ($tail in @("/portal.php", "/load.php", "/c")) {
  if ($url.ToLower().EndsWith($tail)) {
    $url = $url.Substring(0, $url.Length - $tail.Length)
    while ($url.EndsWith("/")) { $url = $url.Substring(0, $url.Length - 1) }
    break
  }
}
$ep = "$url/portal.php"
$ua = "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3"

Log "============================================================"
Log ("Date   : " + (Get-Date).ToString("yyyy-MM-dd HH:mm:ss"))
Log ("Portail: " + $ep)
Log ("MAC    : " + $Mac)
Log "============================================================"

$script:jeton = ""

function Demande($u, $sansCache) {
  $h = @{
    "X-User-Agent" = "Model: MAG250; Link: WiFi"
    "Referer"      = "$url/c/"
    "Accept"       = "*/*"
    "Cookie"       = "mac=$Mac; stb_lang=fr; timezone=Europe/Paris"
  }
  if ($script:jeton) {
    $h["Authorization"] = "Bearer " + $script:jeton
    $h["Cookie"] = "mac=$Mac; stb_lang=fr; timezone=Europe/Paris; token=" + $script:jeton
  }
  if ($sansCache) {
    $h["Cache-Control"] = "no-cache, no-store, max-age=0"
    $h["Pragma"] = "no-cache"
    $sep = "&"
    if ($u -notmatch "\?") { $sep = "?" }
    $u = $u + $sep + "_=" + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
  }
  try {
    $req = [System.Net.HttpWebRequest]::Create($u)
    $req.Method = "GET"
    $req.Timeout = 25000
    $req.ReadWriteTimeout = 25000
    $req.AllowAutoRedirect = $true
    $req.UserAgent = $ua
    foreach ($k in $h.Keys) {
      if ($k -eq "Referer") { $req.Referer = $h[$k]; continue }
      if ($k -eq "Accept")  { $req.Accept  = $h[$k]; continue }
      $req.Headers[$k] = $h[$k]
    }
    $rep = $req.GetResponse()
    $code = [int]$rep.StatusCode
    $sr = New-Object System.IO.StreamReader($rep.GetResponseStream())
    $txt = $sr.ReadToEnd()
    $sr.Close()
    $rep.Close()
    return @{ code = $code; body = $txt }
  } catch {
    $e = $_.Exception
    $rep = $null
    if ($e -is [System.Net.WebException]) { $rep = $e.Response }
    if ($rep) {
      try {
        $sr = New-Object System.IO.StreamReader($rep.GetResponseStream())
        $txt = $sr.ReadToEnd()
        $sr.Close()
        return @{ code = [int]$rep.StatusCode; body = $txt }
      } catch { }
    }
    return @{ code = 0; body = ("ERREUR : " + $e.Message) }
  }
}

function Montre($titre, $r) {
  Log ""
  Log ("--- " + $titre)
  $b = $r.body
  if ($null -eq $b) { $b = "" }
  $b = $b -replace "`r", ""
  if ($b.Length -gt 700) { $b = $b.Substring(0, 700) + "   [...]" }
  Log ("    HTTP " + $r.code + " / " + $b.Length + " octets")
  Log ("    " + $b)
}

function Champ($t, $c) {
  $m = [regex]::Match($t, '"' + $c + '"\s*:\s*"([^"]*)"')
  if ($m.Success) { return ($m.Groups[1].Value -replace '\\/', '/') }
  $m = [regex]::Match($t, '"' + $c + '"\s*:\s*(-?\d+)')
  if ($m.Success) { return $m.Groups[1].Value }
  return ""
}

function Adresse($t) {
  foreach ($c in @("cmd", "link", "url")) {
    $v = Champ $t $c
    if ($v -and $v -match "^https?://") { return ($v -replace "^ffmpeg\s+", "").Trim() }
  }
  return ""
}

function Format($u) {
  if (-not $u) { return "aucune" }
  $clean = $u
  $q = $clean.IndexOf("?")
  if ($q -gt 0) { $clean = $clean.Substring(0, $q) }
  $ext = ""
  $i = $clean.LastIndexOf(".")
  if ($i -gt 0) { $ext = $clean.Substring($i + 1).ToLower() }
  if ($ext -eq "m3u8") { return "HLS (m3u8) - lisible par AVPlayer" }
  if ($ext -eq "mp4" -or $ext -eq "m4v") { return "MP4 - lisible par AVPlayer" }
  if ($ext -eq "ts")  { return "MPEG-TS - souvent lisible par AVPlayer" }
  if ($ext -eq "mkv") { return "MKV - NON lisible par AVPlayer (pas de decodeur Matroska sur tvOS)" }
  if (-not $ext) { return "sans extension - a verifier" }
  return ("." + $ext + " - a verifier")
}

function Jeton {
  $r = Demande ($ep + "?type=stb&action=handshake&JsHttpRequest=1-xml") $true
  Montre "handshake" $r
  $t = Champ $r.body "token"
  if ($t) {
    $script:jeton = $t
    Log ("    JETON : " + $t)
    $p = Demande ($ep + "?type=stb&action=get_profile&hd=1&ver=ImageDescription%3A%200.2.18-r23-250&num_banks=2&sn=0123456789ABCDEF&stb_type=MAG250&client_type=STB&image_version=218&video_out=hdmi&device_id=&device_id2=&signature=&auth_second_step=1&hw_version=1.7-BD-00&JsHttpRequest=1-xml") $true
    Montre "get_profile" $p
  }
  return $t
}

# ------------------------------------------------------------- 1. session
if (-not (Jeton)) {
  Log ""
  Log "VERDICT : pas de jeton meme sans cache. La MAC n'est pas autorisee."
  exit 1
}

# ------------------------------------------------------------- 2. chaines
$g = Demande ($ep + "?type=itv&action=get_genres&JsHttpRequest=1-xml&token=" + $script:jeton) $true
Montre "get_genres" $g

$ch = Demande ($ep + "?type=itv&action=get_all_channels&JsHttpRequest=1-xml&token=" + $script:jeton) $true
$aChamp = $false
if ($ch.body -match '"cmd"\s*:\s*"') { $aChamp = $true } else { Montre "get_all_channels" $ch }
if (-not $aChamp) {
  $ch = Demande ($ep + "?type=itv&action=get_ordered_list&genre=*&p=1&JsHttpRequest=1-xml&token=" + $script:jeton) $true
  Montre "get_ordered_list p=1" $ch
}

$nbChaines = 0
$cmd = ""
if ($ch.body -match '"cmd"\s*:\s*"([^"]+)"') {
  $cmd = $Matches[1] -replace '\\/', '/'
  $nbChaines = ([regex]::Matches($ch.body, '"cmd"\s*:\s*"')).Count
}
Log ""
Log ("CHAINES : " + $nbChaines + " commande(s) dans la reponse")

if (-not $cmd) {
  Log ""
  Log "VERDICT : le portail ne renvoie aucune chaine pour cette MAC."
  exit 1
}

$propre = ($cmd -replace "^ffmpeg\s+", "").Trim()
Log ("PREMIERE CHAINE : " + $cmd)

# ------------------------------------------------------------- 3. le lien live
$suf = "&series=0&forced_storage=&disable_ad=0&download=0&force_ch_link_check=0"

$l1 = Demande ($ep + "?type=itv&action=create_link&cmd=" + [uri]::EscapeDataString($cmd) + $suf + "&JsHttpRequest=1-xml&token=" + $script:jeton) $true
Montre "create_link (cmd complet, sans cache)" $l1

$l2 = Demande ($ep + "?type=itv&action=create_link&cmd=" + [uri]::EscapeDataString($propre) + $suf + "&JsHttpRequest=1-xml&token=" + $script:jeton) $true
Montre "create_link (adresse seule, sans cache)" $l2

$id = Champ $l1.body "id"
if (-not $id) { $id = Champ $l2.body "id" }
$urlLive = Adresse $l1.body
if (-not $urlLive) { $urlLive = Adresse $l2.body }

if (-not $urlLive -and $id) {
  $l3 = Demande ($ep + "?type=itv&action=get_link&id=" + [uri]::EscapeDataString($id) + "&cat_id=&series=&forced_storage=&disable_ad=0&download=0&JsHttpRequest=1-xml&token=" + $script:jeton) $true
  Montre ("get_link&id=" + $id) $l3
  $urlLive = Adresse $l3.body
}

# la meme demande AVEC cache autorise : c'est la comparaison qui prouve le probleme
$l4 = Demande ($ep + "?type=itv&action=create_link&cmd=" + [uri]::EscapeDataString($cmd) + $suf + "&JsHttpRequest=1-xml&token=" + $script:jeton) $false
Montre "create_link (avec cache autorise, pour comparaison)" $l4

# ------------------------------------------------------------- 4. la VOD
$vod = Demande ($ep + "?type=vod&action=get_ordered_list&genre=*&p=1&JsHttpRequest=1-xml&token=" + $script:jeton) $true
$b = $vod.body
if ($b.Length -gt 500) { $b = $b.Substring(0, 500) + "   [...]" }
Log ""
Log "--- VOD : liste"
Log ("    HTTP " + $vod.code + " / " + $vod.body.Length + " octets")
Log ("    " + ($b -replace "`r", ""))

$cmdVod = ""
if ($vod.body -match '"cmd"\s*:\s*"([^"]+)"') { $cmdVod = $Matches[1] -replace '\\/', '/' }
$idVod = ""
$mVod = [regex]::Match($vod.body, '"(?:id|video_id)"\s*:\s*"?(\d+)"?')
if ($mVod.Success) { $idVod = $mVod.Groups[1].Value }

$urlVod = ""
if ($cmdVod) {
  Log ("PREMIER FILM : " + $cmdVod)
  $v1 = Demande ($ep + "?type=vod&action=create_link&cmd=" + [uri]::EscapeDataString($cmdVod) + "&series=&forced_storage=&disable_ad=0&download=0&JsHttpRequest=1-xml&token=" + $script:jeton) $true
  Montre "VOD create_link (cmd)" $v1
  $urlVod = Adresse $v1.body
  $idV = Champ $v1.body "id"
  if (-not $urlVod -and $idV) {
    $v2 = Demande ($ep + "?type=vod&action=get_link&id=" + $idV + "&cat_id=&series=&forced_storage=&disable_ad=0&download=0&JsHttpRequest=1-xml&token=" + $script:jeton) $true
    Montre ("VOD get_link&id=" + $idV) $v2
    $urlVod = Adresse $v2.body
  }
}
if (-not $urlVod -and $idVod) {
  $v3 = Demande ($ep + "?type=vod&action=create_link&id=" + $idVod + "&series=&forced_storage=&disable_ad=0&download=0&JsHttpRequest=1-xml&token=" + $script:jeton) $true
  Montre ("VOD create_link (id=" + $idVod + ")") $v3
  $urlVod = Adresse $v3.body
}

# ------------------------------------------------------------- 5. verdict
Log ""
Log "============================================================"
Log "VERDICT"
Log "============================================================"
Log ("Jetons acceptes      : oui")
Log ("Chaines vues         : " + $nbChaines)
if ($urlLive) {
  Log ("Adresse live         : " + $urlLive)
  Log ("Format live          : " + (Format $urlLive))
} else {
  Log "Adresse live         : AUCUNE - c'est le bug a corriger"
}
if ($urlVod) {
  Log ("Adresse VOD          : " + $urlVod)
  Log ("Format VOD           : " + (Format $urlVod))
} else {
  Log "Adresse VOD          : AUCUNE dans cette reponse"
}
Log ""
Log "Envoie diag3-stalker.log : il contient les adresses et les refus exacts."
