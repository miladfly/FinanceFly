# Removes the shortcuts and stops the server. Your data folder is NOT deleted.
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
& "$here\stop.ps1" -Quiet
$files = @(
  (Join-Path ([Environment]::GetFolderPath('Startup')) 'FinanceFly Server.lnk'),
  (Join-Path ([Environment]::GetFolderPath('Desktop')) 'FinanceFly.lnk'),
  (Join-Path ([Environment]::GetFolderPath('Programs')) 'FinanceFly.lnk')
)
foreach ($f in $files) { if (Test-Path $f) { Remove-Item $f -Force } }
Write-Host 'FinanceFly shortcuts removed and server stopped. Your data folder was kept.' -ForegroundColor Yellow
