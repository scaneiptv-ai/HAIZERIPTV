# ============================================================================
#  HAIZER IPTV - export de TOUT le code source dans un seul fichier texte
#
#  Produit : haizer-iptv-code-complet.txt (a cote de ce script)
#  Contenu  : tous les .swift, project.yml, Podfile, Info.plist,
#             le workflow GitHub, les Contents.json des BrandAssets
#  Puis     : ouvre le dossier et le fichier texte.
#
#  Lancer : double-clic sur EXPORTER-CODE.cmd
# ============================================================================

$ErrorActionPreference = "Stop"

$root   = Split-Path -Parent $MyInvocation.MyCommand.Path
$projet = Join-Path $root "HAIZERIPTV"
if (!(Test-Path -LiteralPath $projet)) { $projet = $root }

$sortie = Join-Path $root "haizer-iptv-code-complet.txt"

# ---------------------------------------------------------------- 1. fichiers
$extensions = @(".swift", ".yml", ".plist", ".json")
$noms       = @("Podfile", "project.yml")

$fichiers = Get-ChildItem -LiteralPath $projet -Recurse -File |
  Where-Object {
    ($extensions -contains $_.Extension.ToLower()) -or ($noms -contains $_.Name)
  } |
  Sort-Object { $_.FullName.Substring($projet.Length) }

if ($fichiers.Count -eq 0) {
  Write-Host "Aucun fichier source trouve dans $projet" -ForegroundColor Red
  Read-Host "Entree pour fermer"
  exit 1
}

# Version lue dans project.yml, pour l'en-tete.
$version = "inconnue"
$pom = Join-Path $projet "project.yml"
if (Test-Path -LiteralPath $pom) {
  $yml = [IO.File]::ReadAllText($pom)
  $m = [regex]::Match($yml, 'CFBundleShortVersionString:\s*"([^"]+)"')
  if ($m.Success) {
    $build = [regex]::Match($yml, 'CFBundleVersion:\s*"([^"]+)"')
    $version = $m.Groups[1].Value
    if ($build.Success) { $version += " (build " + $build.Groups[1].Value + ")" }
  }
}

# ---------------------------------------------------------------- 2. contenu
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("HAIZER IPTV - CODE SOURCE COMPLET")
[void]$sb.AppendLine("Version    : $version")
[void]$sb.AppendLine("Exporte le : " + (Get-Date -Format "yyyy-MM-dd HH:mm"))
[void]$sb.AppendLine("Dossier    : $projet")
[void]$sb.AppendLine("Fichiers   : " + $fichiers.Count)
[void]$sb.AppendLine("")
[void]$sb.AppendLine("SOMMAIRE")
$index = 0
foreach ($f in $fichiers) {
  $index++
  [void]$sb.AppendLine(("  {0,3}. {1}" -f $index, $f.FullName.Substring($projet.Length + 1)))
}

$totalLignes = 0
$index = 0
foreach ($f in $fichiers) {
  $index++
  $rel   = $f.FullName.Substring($projet.Length + 1)
  $texte = [IO.File]::ReadAllText($f.FullName)
  $nb    = ($texte -split "`n").Count
  $totalLignes += $nb

  [void]$sb.AppendLine("")
  [void]$sb.AppendLine("")
  [void]$sb.AppendLine("=======================================================================")
  [void]$sb.AppendLine("FICHIER $index/$($fichiers.Count) : $rel   ($nb lignes)")
  [void]$sb.AppendLine("=======================================================================")
  [void]$sb.AppendLine($texte)
  Write-Host ("  ajoute : " + $rel) -ForegroundColor DarkGray
}

[void]$sb.AppendLine("")
[void]$sb.AppendLine("=======================================================================")
[void]$sb.AppendLine("FIN - $($fichiers.Count) fichiers, $totalLignes lignes")

# ---------------------------------------------------------------- 3. ecriture
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($sortie, $sb.ToString(), $utf8)

$taille = [math]::Round((Get-Item -LiteralPath $sortie).Length / 1KB, 0)
Write-Host ""
Write-Host "TERMINE" -ForegroundColor Green
Write-Host ("  fichier : " + $sortie)
Write-Host ("  taille  : $taille Ko - $($fichiers.Count) fichiers - $totalLignes lignes")
Write-Host ""

# ---------------------------------------------------------------- 4. ouverture
Start-Process explorer.exe -ArgumentList "/select,`"$sortie`""
Start-Process notepad.exe $sortie

Read-Host "Entree pour fermer"
