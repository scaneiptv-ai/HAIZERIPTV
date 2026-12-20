# ============================================================================
#  diag2-stalker.ps1 - regarde ce que le portail repond VRAIMENT
#
#  Le premier essai a montre « HTTP 200 + corps vide » sur les quatre routes.
#  Un portail Stalker qui refuse une MAC renvoie du JSON (« blocked », « access
#  denied »), pas du vide. Le vide vient donc d'autre chose : une redirection,
#  une session deja prise, une route differente, ou un en-tete manquant.
#
#  Ce script affiche les EN-TETES complets, les redirections, et essaie les
#  variantes une par une. Aucune lecture de flux : uniquement les requetes
#  d'API de ton abonnement.
#
#  IMPORTANT avant de lancer : ferme l'application IPTV sur l'Apple TV.
#  Beaucoup de portails n'autorisent qu'une seule session par MAC, et une
#  session ouverte renvoie justement des reponses vides.
#
#  Usage :
#    powershell -NoProfile -ExecutionPolicy Bypass -File .\diag2-stalker.ps1
#    ... -Mac "00:1A:79:XX:XX:XX"     (la MAC affichee dans IPTV Expert)
# ============================================================================

param(
  [string]$Portal = "http://1.888000.eu/c/",
  [string]$Mac    = "00:1A:79:00:21:31"
)

$ErrorActionPreference = "Continue"

$logFile = Join-Path $PSScriptRoot "diag2-stalker.log"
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

$uaMag = "Mozilla/5.0 (QtEmbedded; U; Linux; C) AppleWebKit/533.3 (KHTML, like Gecko) MAG200 stbapp ver: 2 rev: 250 Safari/533.3"
$uaNav = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"

Log "============================================================"
Log ("Date   : " + (Get-Date).ToString("yyyy-MM-dd HH:mm:ss"))
Log ("Portail: " + $Portal)
Log ("MAC    : " + $Mac)
Log "============================================================"

function Sonde($titre, $u, $entetes, $ua, $methode) {
  Log ""
  Log ("=== " + $titre)
  Log ("    " + $methode + " " + $u)
  if ($ua) { Log ("    UA : " + $ua.Substring(0, [Math]::Min(45, $ua.Length)) + "...") }
  try {
    $req = [System.Net.HttpWebRequest]::Create($u)
    $req.Method = $methode
    $req.Timeout = 25000
    $req.ReadWriteTimeout = 25000
    $req.AllowAutoRedirect = $false
    if ($ua) { $req.UserAgent = $ua }
    foreach ($k in $entetes.Keys) {
      if ($k -eq "User-Agent") { continue }
      if ($k -eq "Referer") { $req.Referer = $entetes[$k]; continue }
      if ($k -eq "Accept") { $req.Accept = $entetes[$k]; continue }
      $req.Headers[$k] = $entetes[$k]
    }
    $rep = $req.GetResponse()
    Log ("    >> HTTP " + [int]$rep.StatusCode + " " + $rep.StatusDescription)
    foreach ($k in $rep.Headers.AllKeys) {
      Log ("       " + $k + " : " + $rep.Headers[$k])
    }
    $sr = New-Object System.IO.StreamReader($rep.GetResponseStream())
    $txt = $sr.ReadToEnd()
    $sr.Close()
    $rep.Close()
    Log ("    corps : " + $txt.Length + " octets")
    if ($txt.Length -gt 600) { $txt = $txt.Substring(0, 600) + "   [...]" }
    Log ("    " + ($txt -replace "`r", ""))
    return $txt
  } catch {
    $e = $_.Exception
    $rep = $null
    if ($e -is [System.Net.WebException]) { $rep = $e.Response }
    if ($rep) {
      Log ("    >> HTTP " + [int]$rep.StatusCode + " " + $rep.StatusDescription)
      foreach ($k in $rep.Headers.AllKeys) {
        Log ("       " + $k + " : " + $rep.Headers[$k])
      }
      try {
        $sr = New-Object System.IO.StreamReader($rep.GetResponseStream())
        $txt = $sr.ReadToEnd()
        $sr.Close()
        Log ("    corps : " + $txt.Length + " octets")
        Log ("    " + ($txt -replace "`r", ""))
        return $txt
      } catch { }
      return ""
    }
    Log ("    !! ERREUR : " + $e.Message)
    return ""
  }
}

$entetesMag = @{
  "X-User-Agent" = "Model: MAG250; Link: WiFi"
  "Referer"      = "$url/c/"
  "Accept"       = "*/*"
  "Cookie"       = "mac=$Mac; stb_lang=fr; timezone=Europe/Paris"
}

# ---------------------------------------------------------- 1. le portail existe ?
Sonde "le portail repond-il a un navigateur ?" "$url/c/" @{} $uaNav "GET"
Sonde "la page d'accueil du portail" "$url/c/portal.php" @{ "Accept" = "text/html" } $uaNav "GET"

# ---------------------------------------------------------- 2. handshake varie
Sonde "handshake classique (portal.php)" "$url/portal.php?type=stb&action=handshake&JsHttpRequest=1-xml" $entetesMag $uaMag "GET"
Sonde "handshake avec token vide" "$url/portal.php?type=stb&action=handshake&token=&JsHttpRequest=1-xml" $entetesMag $uaMag "GET"
Sonde "handshake sans JsHttpRequest" "$url/portal.php?type=stb&action=handshake" $entetesMag $uaMag "GET"
Sonde "handshake server/load.php" "$url/server/load.php?type=stb&action=handshake&JsHttpRequest=1-xml" $entetesMag $uaMag "GET"
Sonde "handshake sans cookie" "$url/portal.php?type=stb&action=handshake&JsHttpRequest=1-xml" @{ "X-User-Agent" = "Model: MAG250; Link: WiFi"; "Accept" = "*/*" } $uaMag "GET"
Sonde "handshake en HTTPS" ("https://" + ($url -replace "^https?://", "") + "/portal.php?type=stb&action=handshake&JsHttpRequest=1-xml") $entetesMag $uaMag "GET"
Sonde "handshake en POST" "$url/portal.php" $entetesMag $uaMag "POST"

# ---------------------------------------------------------- 3. autres routes connues
Sonde "route /c/load.php" "$url/c/load.php?type=stb&action=handshake&JsHttpRequest=1-xml" $entetesMag $uaMag "GET"
Sonde "route /stalker_portal/c/portal.php" "$url/stalker_portal/c/portal.php?type=stb&action=handshake&JsHttpRequest=1-xml" $entetesMag $uaMag "GET"

# ---------------------------------------------------------- 4. chaine complete si jeton
Log ""
Log "============================================================"
Log "Lecture du journal : chaque bloc montre les en-tetes du portail."
Log "C'est la ligne >> HTTP et Location: qui dit pourquoi le corps est vide."
Log "Envoie diag2-stalker.log."
Log "============================================================"
