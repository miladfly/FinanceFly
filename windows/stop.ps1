# Stops the FinanceFly background server.
param([switch]$Quiet)
$procs = Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like '*server\index.js*' -or $_.CommandLine -like '*server/index.js*' }
foreach ($p in $procs) { Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
if (-not $Quiet) {
  if ($procs) { Write-Host 'FinanceFly server stopped.' -ForegroundColor Yellow } else { Write-Host 'FinanceFly server was not running.' }
}
