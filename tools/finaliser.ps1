# finaliser.ps1 - une seule commande : compiler, telecharger, installer.
#
# Concu pour etre lance sans discussion. Le code est valide, les correctifs
# sont pousses : il ne reste qu'a attendre GitHub et recuperer l'IPA.
#
#   .\tools\finaliser.ps1
#
# Options :
#   -PasDInstallation   telecharge seulement, ne touche pas a atvloadly
#   -DelaiMaxSecondes   900 par defaut

param(
    [switch] $PasDInstallation,
    [int] $DelaiMaxSecondes = 900
)

$ErrorActionPreference = 'Stop'
$racine = Split-Path -Parent $PSScriptRoot
$gh = 'C:\Users\ghitu\AppData\Roaming\Accio\external-tools\remote-tools\0.7.1\gh.exe'
if (-not (Test-Path $gh)) { $gh = 'gh' }
$depot = 'scaneiptv-ai/HAIZERIPTV'
$git = 'C:\Users\ghitu\tools\git\cmd\git.exe'
if (-not (Test-Path $git)) { $git = 'git' }

Write-Host "== Finalisation ==" -ForegroundColor Cyan

# 1. Etre a jour
& $git -C $racine pull --ff-only 2>&1 | ForEach-Object { Write-Host "  $_" }
$tete = (& $git -C $racine rev-parse HEAD).Trim().Substring(0, 7)
Write-Host "commit local : $tete"

# 2. Attendre le workflow principal
Start-Sleep -Seconds 6
$run = $null
for ($essai = 0; $essai -lt 6 -and -not $run; $essai++) {
    $liste = & $gh run list --repo $depot --limit 6 --json databaseId,name,headSha 2>$null | ConvertFrom-Json
    $run = $liste | Where-Object { $_.headSha -like "$tete*" -and $_.name -eq 'build-tvos-ipa' } | Select-Object -First 1
    if (-not $run) { Start-Sleep -Seconds 8 }
}
if (-not $run) { Write-Host "Aucun workflow trouve pour $tete." -ForegroundColor Red; exit 1 }
Write-Host "workflow : $($run.databaseId)"

$attente = 0
while ($attente -lt $DelaiMaxSecondes) {
    $etat = & $gh run view $run.databaseId --repo $depot --json status,conclusion 2>$null | ConvertFrom-Json
    if ($etat.status -eq 'completed') { break }
    Start-Sleep -Seconds 10
    $attente += 10
}

if ($etat.status -ne 'completed') { Write-Host "Delai depasse." -ForegroundColor Red; exit 1 }

if ($etat.conclusion -ne 'success') {
    Write-Host "BUILD EN ECHEC ($($etat.conclusion)). Erreurs exactes :" -ForegroundColor Red
    & $gh run view $run.databaseId --repo $depot --log-failed 2>&1 |
        Select-String -Pattern ': error:' |
        Select-Object -First 15 |
        ForEach-Object {
            $l = $_.Line
            $i = $l.IndexOf('error:')
            if ($i -gt 60) { $l = $l.Substring($i - 60) }
            Write-Host ("  " + $l.Trim())
        }
    exit 1
}

Write-Host "build reussi" -ForegroundColor Green

# 3. Telecharger tous les artefacts du run
$dest = Join-Path $racine ('dist-' + $tete)
New-Item -ItemType Directory -Force -Path $dest | Out-Null
& $gh run download $run.databaseId --repo $depot -D $dest 2>&1 | ForEach-Object { Write-Host "  $_" }

$ipa = Get-ChildItem $dest -Recurse -Filter *.ipa | Sort-Object Length -Descending | Select-Object -First 1
if (-not $ipa) { Write-Host "Aucun .ipa dans l'artefact." -ForegroundColor Red; exit 1 }

Write-Host ""
Write-Host "IPA : $($ipa.FullName)" -ForegroundColor Green
Write-Host ("taille : {0:N1} Mo" -f ($ipa.Length / 1MB))
Write-Host ("sha256 : " + (Get-FileHash $ipa -Algorithm SHA256).Hash)

if ($PasDInstallation) { exit 0 }

# 4. Installer via atvloadly
$cible = Join-Path $env:APPDATA 'atvloadly\ipa\1\app.ipa'
if (-not (Test-Path (Split-Path $cible -Parent))) {
    Write-Host "atvloadly introuvable : IPA seulement telechargee." -ForegroundColor Yellow
    exit 0
}
Copy-Item $ipa.FullName $cible -Force
Write-Host "copiee dans atvloadly"
try {
    $r = Invoke-WebRequest 'http://127.0.0.1:5533/api/apps/1/reinstall' -Method POST -TimeoutSec 60 -UseBasicParsing
    Write-Host "installation demandee : $($r.Content)"
} catch {
    Write-Host "installation refusee : $($_.Exception.Message)" -ForegroundColor Yellow
    Write-Host "cause connue : Anisette non provisionne sous Windows."
}
