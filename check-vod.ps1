# ============================================================================
#  check-vod.ps1 - quels conteneurs ton panneau sert-il vraiment pour les films ?
#
#  Pour quelques films au hasard, on demande l'adresse annoncee puis les
#  variantes MP4 / M4V / TS / MKV, et on lit la reponse reelle :
#    - code HTTP (200 = existe, 404 = n'existe pas)
#    - les premiers octets, pour savoir si c'est du MP4, du MKV ou du TS
#
#  Conclusion possible :
#    - au moins une variante MP4  -> les films peuvent marcher sur Apple TV,
#                                    il faut les demander dans ce conteneur
#    - uniquement du MKV          -> Apple TV ne pourra pas les lire, il faut
#                                    une autre ligne / version chez le fournisseur
#
#  Usage (identifiants = ceux de la playlist dans l'app) :
#    powershell -NoProfile -ExecutionPolicy Bypass -File .\check-vod.ps1 `
#        -Server "http://mon-serveur.com:8080" -User "monuser" -Pass "monpass" -Count 5
# ============================================================================
param(
  [Parameter(Mandatory = $true)][string]$Server,
  [Parameter(Mandatory = $true)][string]$User,
  [Parameter(Mandatory = $true)][string]$Pass,
  [int]$Count = 5
)

$ErrorActionPreference = "Continue"
$Server = $Server.Trim().TrimEnd('/')
if ($Server -notmatch '^https?://') { $Server = "http://" + $Server }

$api = $Server + "/player_api.php?username=" + [uri]::EscapeDataString($User) +
       "&password=" + [uri]::EscapeDataString($Pass) + "&action=get_vod_streams"

try {
  $raw = (New-Object System.Net.WebClient).DownloadString($api)
} catch {
  Write-Output ("Impossible de joindre l'API du panneau : " + $_.Exception.Message)
  exit 1
}

try {
  $films = $raw | ConvertFrom-Json
} catch {
  Write-Output "Reponse illisible : ce panneau n'est peut-etre pas en Xtream Codes."
  Write-Output ($raw.Substring(0, [Math]::Min(200, $raw.Length)))
  exit 1
}

if (-not $films -or $films.Count -eq 0) {
  Write-Output "Aucun film renvoye par le panneau (abonnement sans VOD ?)."
  exit 1
}

function Get-FirstBytes([string]$url) {
  try {
    $req = [System.Net.WebRequest]::Create($url)
    $req.Method = "GET"
    $req.Timeout = 15000
    $req.UserAgent = "VLC/3.0.20 LibVLC/3.0.20"
    $req.AddRange(0, 1023)
    $resp = $req.GetResponse()
    $code = [int]$resp.StatusCode
    $type = [string]$resp.ContentType
    $stream = $resp.GetResponseStream()
    $buf = New-Object byte[] 16
    $n = $stream.Read($buf, 0, 16)
    $resp.Close()

    $fmt = "inconnu"
    if ($n -ge 4 -and $buf[0] -eq 0x1A -and $buf[1] -eq 0x45 -and $buf[2] -eq 0xDF -and $buf[3] -eq 0xA3) {
      $fmt = "MKV"
    } elseif ($n -ge 8 -and [Text.Encoding]::ASCII.GetString($buf, 4, 4) -eq "ftyp") {
      $fmt = "MP4"
    } elseif ($n -ge 1 -and $buf[0] -eq 0x47) {
      $fmt = "TS"
    } elseif ($n -ge 7 -and [Text.Encoding]::ASCII.GetString($buf, 0, 7) -eq "#EXTM3U") {
      $fmt = "HLS"
    }
    return ("code " + $code + " / " + $fmt + " / " + $type)
  } catch {
    $r = $_.Exception.Response
    if ($r) { return ("code " + [int]$r.StatusCode + " / absent") }
    return ("erreur " + $_.Exception.Message)
  }
}

$u = [uri]::EscapeDataString($User)
$p = [uri]::EscapeDataString($Pass)
$selection = $films | Select-Object -First $Count
$trouveMp4 = $false

foreach ($f in $selection) {
  $announced = [string]$f.container_extension
  if ([string]::IsNullOrWhiteSpace($announced)) { $announced = "mp4" }
  Write-Output ""
  Write-Output ("=== " + $f.name + "   (id " + $f.stream_id + ", annonce : " + $announced + ")")

  $essais = @($announced, "mp4", "m4v", "ts", "mkv")
  $faits = @()
  foreach ($ext in $essais) {
    if ($faits -contains $ext) { continue }
    $faits += $ext
    $url = $Server + "/movie/" + $u + "/" + $p + "/" + $f.stream_id + "." + $ext
    $verdict = Get-FirstBytes $url
    Write-Output ("   ." + $ext.PadRight(4) + " -> " + $verdict)
    if ($verdict -like "*MP4*" -or $verdict -like "*HLS*") { $trouveMp4 = $true }
  }
}

Write-Output ""
if ($trouveMp4) {
  Write-Output "CONCLUSION : au moins une variante lisible par Apple TV existe (MP4 ou HLS)."
  Write-Output "Ces films peuvent marcher : il faut que l'app demande cette extension."
} else {
  Write-Output "CONCLUSION : aucune variante MP4/TS/HLS n'est servie pour ces films."
  Write-Output "Apple TV ne peut pas les lire en MKV : demande une version MP4 au fournisseur."
}
