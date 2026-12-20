# ============================================================================
#  snap.ps1 - capture de l'ecran de l'Apple TV, toujours dans un fichier lisible
#
#  L'API d'ATV Loadly renvoie du JSON contenant l'image en base64 (et non une
#  image brute). Un simple « curl -o atv.jpg » ecrit donc du texte JSON dans un
#  fichier .jpg, que rien ne peut ouvrir.
#
#  Ce script :
#    - demande la capture,
#    - si la reponse est deja une image (JPEG FF D8 ou PNG 89 50), la garde,
#    - sinon decode le base64 qu'elle contient,
#    - ecrit un vrai fichier image et affiche sa taille.
#
#  Usage :
#    powershell -NoProfile -ExecutionPolicy Bypass -File .\snap.ps1
#    powershell -NoProfile -ExecutionPolicy Bypass -File .\snap.ps1 -Out "C:\chemin\photo.jpg"
# ============================================================================
param(
  [string]$Device = "113c862571fc715c24d17d38c2178144",
  [string]$Out = "$env:USERPROFILE\Desktop\atv.jpg"
)

$ErrorActionPreference = "Stop"
$uri = "http://127.0.0.1:5533/api/devices/$Device/screenshot"

try {
  $req = [System.Net.WebRequest]::Create($uri)
  $req.Method = "POST"
  $req.ContentLength = 0
  $req.Timeout = 30000
  $resp = $req.GetResponse()
  $ms = New-Object System.IO.MemoryStream
  $resp.GetResponseStream().CopyTo($ms)
  $bytes = $ms.ToArray()
  $resp.Close()
  $ms.Dispose()
} catch {
  Write-Output ("ECHEC requete : " + $_.Exception.Message)
  Write-Output "ATV Loadly est-il ouvert et l'Apple TV appairee ?"
  exit 1
}

# Deja une image ? JPEG commence par FF D8, PNG par 89 50.
$ok = $bytes.Length -gt 500 -and (
  ($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xD8) -or
  ($bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50)
)

if (-not $ok) {
  $text = [Text.Encoding]::UTF8.GetString($bytes)
  $m = [regex]::Match($text, '[A-Za-z0-9+/]{4000,}={0,2}')
  if ($m.Success) {
    $bytes = [Convert]::FromBase64String($m.Value)
    $ok = $bytes.Length -gt 500 -and (
      ($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xD8) -or
      ($bytes[0] -eq 0x89 -and $bytes[1] -eq 0x50)
    )
  }
}

if ($ok) {
  # Extension reelle du contenu, pour que la visionneuse l'ouvre sans broncher.
  if ($bytes[0] -eq 0x89) { $Out = [IO.Path]::ChangeExtension($Out, ".png") }
  else { $Out = [IO.Path]::ChangeExtension($Out, ".jpg") }
  [IO.File]::WriteAllBytes($Out, $bytes)
  Write-Output ("capture OK -> " + $Out + " (" + $bytes.Length + " octets)")
} else {
  Write-Output ("capture impossible : reponse inattendue de " + $bytes.Length + " octets")
  Write-Output "Debut de la reponse :"
  Write-Output ([Text.Encoding]::UTF8.GetString($bytes[0..([Math]::Min(300, $bytes.Length - 1))]))
  exit 1
}
