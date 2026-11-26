# Builds Quest Table in release mode and installs it to
# %LOCALAPPDATA%\Programs\QuestTable, with a desktop shortcut.
# Run it again after updates to replace the installed copy.
#   powershell -ExecutionPolicy Bypass -File tool\install.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$target = Join-Path $env:LOCALAPPDATA 'Programs\QuestTable'
$built = Join-Path $root 'build\windows\x64\runner\Release'

if (Get-Process quest_table -ErrorAction SilentlyContinue) {
  throw 'Quest Table is running. Close it first, then run this again.'
}

Push-Location $root
try {
  flutter build windows --release
  if ($LASTEXITCODE -ne 0) { throw "flutter build failed ($LASTEXITCODE)" }
} finally {
  Pop-Location
}

# The exe needs its DLLs and data folder next to it: copy the whole folder,
# and drop files an older build had that this one doesn't.
New-Item -ItemType Directory -Force $target | Out-Null
robocopy $built $target /MIR /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "copy failed (robocopy $LASTEXITCODE)" }

$exe = Join-Path $target 'quest_table.exe'
$link = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Quest Table.lnk'
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($link)
$shortcut.TargetPath = $exe
$shortcut.WorkingDirectory = $target
$shortcut.IconLocation = "$exe,0"
$shortcut.Save()
# Windows caches icons per path, so a new app icon wouldn't show without this.
ie4uinit.exe -show

Write-Host "Installed: $exe"
Write-Host "Shortcut:  $link"
