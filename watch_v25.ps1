$ErrorActionPreference = "Continue"
$run = 49843567052
for ($i = 0; $i -lt 150; $i++) {
  Start-Sleep -Seconds 20
  $j = gh run view $run --json status,conclusion | ConvertFrom-Json
  Write-Output ("[{0}] {1} {2}" -f (Get-Date -Format HH:mm:ss), $j.status, $j.conclusion)
  if ($j.status -eq "completed") { break }
}
if ($j.conclusion -eq "success") {
  New-Item -ItemType Directory -Force -Path dist-v25 | Out-Null
  gh run download $run -n HAIZERIPTV-tvOS-unsigned -D dist-v25 2>&1
  Get-ChildItem dist-v25 -Recurse -Filter *.ipa | Select-Object FullName,Length
} else {
  gh run view $run --log-failed 2>&1 | Select-String -Pattern "error:" | Select-Object -First 12
}
