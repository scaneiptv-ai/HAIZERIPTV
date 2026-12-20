# build-ipa.ps1 - compile l'app tvOS sur les serveurs GitHub, puis recupere l'IPA.
#
# Pourquoi ce script : il n'y a pas de chaine Swift sous Windows. La compilation
# passe donc par GitHub Actions (runner macOS), comme pour toutes les versions
# precedentes. Ce script fait tout ce qu'un humain ferait a la main :
#   git add -> commit -> push -> attente du workflow -> telechargement de l'IPA
#
# Usage :
#   .\tools\build-ipa.ps1 -Message "Corrige les jaquettes VOD"
#   .\tools\build-ipa.ps1 -Message "Test" -Fichiers "HAIZERIPTV/Views/Components.swift"
#   .\tools\build-ipa.ps1 -Message "Test" -Attendre:$false     # pousse sans attendre
#
# Sortie : dist-<AAAAMMJJ-HHmm>\HAIZERIPTV-tvOS-unsigned.ipa

param(
    [Parameter(Mandatory = $true)][string] $Message,
    [string[]] $Fichiers,
    [switch] $Attendre = $true,
    [int] $DelaiMaxSecondes = 900
)

$ErrorActionPreference = 'Stop'

$racine = Split-Path -Parent $PSScriptRoot
$git = 'C:\Users\ghitu\tools\git\cmd\git.exe'
if (-not (Test-Path $git)) { $git = 'git' }
$gh = 'C:\Users\ghitu\AppData\Roaming\Accio\external-tools\remote-tools\0.7.1\gh.exe'
if (-not (Test-Path $gh)) { $gh = 'gh' }
$depot = 'scaneiptv-ai/HAIZERIPTV'

Write-Host "== Build IPA ==" -ForegroundColor Cyan
Write-Host "depot local : $racine"

# 1. Qu'y a-t-il a committer ?
$modifies = & $git -C $racine status --porcelain 2>$null
if (-not $modifies) {
    Write-Host "Aucun fichier modifie : rien a compiler." -ForegroundColor Yellow
    exit 0
}

if ($Fichiers) {
    foreach ($f in $Fichiers) { & $git -C $racine add -- $f 2>&1 | Out-Null }
} else {
    & $git -C $racine add -A 2>&1 | Out-Null
}

$pret = & $git -C $racine diff --cached --name-only 2>$null
if (-not $pret) {
    Write-Host "Rien dans l'index apres 'git add'." -ForegroundColor Yellow
    exit 0
}
Write-Host "fichiers :" -ForegroundColor Green
$pret | ForEach-Object { Write-Host "  $_" }

# 2. Commit
& $git -C $racine -c user.name='scaneiptv-ai' -c user.email='scaneiptv-ai@users.noreply.github.com' commit -m $Message 2>&1 | Select-Object -Last 2 | ForEach-Object { Write-Host "  $_" }
if ($LASTEXITCODE -ne 0) { Write-Host "Echec du commit." -ForegroundColor Red; exit 1 }

# 3. Push : c'est lui qui declenche les workflows
Write-Host "push vers origin/main..." -ForegroundColor Cyan
& $git -C $racine push origin main 2>&1 | ForEach-Object { Write-Host "  $_" }
if ($LASTEXITCODE -ne 0) { Write-Host "Echec du push." -ForegroundColor Red; exit 1 }

if (-not $Attendre) {
    Write-Host "Pousse. Les workflows tournent sur GitHub." -ForegroundColor Green
    exit 0
}

# 4. Attente des workflows declenches par ce push
Start-Sleep -Seconds 6
$runs = & $gh run list --repo $depot --limit 2 --json databaseId,name,status,conclusion 2>$null | ConvertFrom-Json
if (-not $runs) { Write-Host "Aucun run trouve." -ForegroundColor Red; exit 1 }

$principal = $null
foreach ($r in $runs) {
    Write-Host "attente de $($r.name)..." -ForegroundColor Cyan
    $attente = 0
    while ($attente -lt $DelaiMaxSecondes) {
        $etat = & $gh run view $r.databaseId --repo $depot --json status,conclusion 2>$null | ConvertFrom-Json
        if ($etat.status -eq 'completed') {
            $couleur = if ($etat.conclusion -eq 'success') { 'Green' } else { 'Red' }
            Write-Host "  $($r.name) : $($etat.conclusion)" -ForegroundColor $couleur
            if ($etat.conclusion -eq 'success' -and $r.name -notmatch 'v2') { $principal = $r.databaseId }
            break
        }
        Start-Sleep -Seconds 10
        $attente += 10
    }
    if ($attente -ge $DelaiMaxSecondes) { Write-Host "  delai depasse pour $($r.name)" -ForegroundColor Yellow }
}

if (-not $principal) {
    Write-Host "Aucun build principal reussi : pas de telechargement." -ForegroundColor Red
    exit 1
}

# 5. Recuperation de l'IPA
$dest = Join-Path $racine ('dist-' + (Get-Date -Format 'yyyyMMdd-HHmm'))
New-Item -ItemType Directory -Force -Path $dest | Out-Null
Write-Host "telechargement de l'artefact..." -ForegroundColor Cyan
& $gh run download $principal --repo $depot -n HAIZERIPTV-tvOS-unsigned -D $dest 2>&1 | ForEach-Object { Write-Host "  $_" }

$ipa = Get-ChildItem $dest -Filter *.ipa -Recurse | Select-Object -First 1
if ($ipa) {
    Write-Host ""
    Write-Host "IPA : $($ipa.FullName)" -ForegroundColor Green
    Write-Host ("taille : {0:N1} Mo" -f ($ipa.Length / 1MB))
    Write-Host ("sha256 : " + (Get-FileHash $ipa -Algorithm SHA256).Hash)
} else {
    Write-Host "Artefact telecharge mais aucun .ipa dedans." -ForegroundColor Red
    exit 1
}
