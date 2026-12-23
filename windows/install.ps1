# FinanceFly - Windows installer: installs packages, builds the UI,
# starts the server hidden at every login and adds a desktop shortcut.
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$app = Split-Path -Parent $here
Set-Location $app

Write-Host ''
Write-Host '== FinanceFly setup ==' -ForegroundColor Cyan

try { $v = (& node -v) } catch { $v = $null }
if (-not $v) {
  Write-Host 'Node.js is not installed. Install the LTS version (22 or newer) from https://nodejs.org and run this again.' -ForegroundColor Red
  exit 1
}
Write-Host "Node.js $v found"

& "$here\stop.ps1" -Quiet

Write-Host 'Installing packages (first time can take a few minutes)...'
& npm.cmd install --no-audit --no-fund
if ($LASTEXITCODE -ne 0) { throw 'npm install failed' }

Write-Host 'Building the user interface...'
& npm.cmd run build
if ($LASTEXITCODE -ne 0) { throw 'build failed' }

$shell = New-Object -ComObject WScript.Shell
$icon = Join-Path $here 'financefly.ico'

# run the server hidden at every Windows login
$startup = [Environment]::GetFolderPath('Startup')
$s = $shell.CreateShortcut((Join-Path $startup 'FinanceFly Server.lnk'))
$s.TargetPath = "$env:WINDIR\System32\wscript.exe"
$s.Arguments = '"' + (Join-Path $here 'start-server.vbs') + '"'
$s.WorkingDirectory = $app
$s.IconLocation = $icon
$s.Description = 'FinanceFly background server'
$s.Save()

# desktop + start menu shortcuts that open the app window
$targets = @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))
foreach ($dir in $targets) {
  $l = $shell.CreateShortcut((Join-Path $dir 'FinanceFly.lnk'))
  $l.TargetPath = "$env:WINDIR\System32\wscript.exe"
  $l.Arguments = '"' + (Join-Path $here 'FinanceFly.vbs') + '"'
  $l.WorkingDirectory = $app
  $l.IconLocation = $icon
  $l.Description = 'FinanceFly'
  $l.Save()
}

Write-Host 'Starting FinanceFly...'
Start-Process "$env:WINDIR\System32\wscript.exe" -ArgumentList ('"' + (Join-Path $here 'FinanceFly.vbs') + '"')

Write-Host ''
Write-Host 'Done! Use the FinanceFly icon on your desktop. The server now starts by itself when Windows starts.' -ForegroundColor Green
Write-Host 'Address: http://localhost:3000    Data folder: ' (Join-Path $app 'data')
