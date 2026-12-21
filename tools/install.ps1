$src = Join-Path $PSScriptRoot '..\dist-154b66a\HAIZERIPTVPLUS-tvOS-unsigned\HAIZERIPTVPLUS-tvOS-unsigned.ipa'
$dst = Join-Path $env:APPDATA 'atvloadly\ipa\1\app.ipa'
if (-not (Test-Path (Split-Path $dst -Parent))) {
    New-Item -ItemType Directory -Force -Path (Split-Path $dst -Parent) | Out-Null
}
Copy-Item $src $dst -Force
Write-Host "IPA copiee dans atvloadly : $dst"
try {
    $r = Invoke-WebRequest 'http://127.0.0.1:5533/api/apps/1/reinstall' -Method POST -TimeoutSec 60 -UseBasicParsing
    Write-Host "Installation demandee : $($r.Content)"
} catch {
    Write-Host "Installation refusee : $($_.Exception.Message)"
    Write-Host "Cause connue : Anisette non provisionne sous Windows."
}
