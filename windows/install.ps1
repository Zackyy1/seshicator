# Builds, installs both programs to ~\.seshicator\bin, wires the Claude Code hooks + statusline
# (backing up ~\.claude\settings.json), adds a Start menu shortcut, and launches the app.
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\build.ps1"

$bin = "$HOME\.seshicator\bin"
New-Item -ItemType Directory -Force $bin | Out-Null
Get-Process Seshicator -ErrorAction SilentlyContinue | Stop-Process -Force -PassThru | Wait-Process
# Windows can hold the old exe for a moment after the app exits.
for ($try = 1; ; $try++) {
    try { Copy-Item "$PSScriptRoot\..\build\windows\Seshicator.exe", "$PSScriptRoot\..\build\windows\seshicator-hook.exe" $bin -Force; break }
    catch [IO.IOException] { if ($try -eq 20) { throw }; Start-Sleep -Milliseconds 250 }
}

& "$bin\seshicator-hook.exe" install
if ($LASTEXITCODE) { throw 'Could not install the hooks' }

$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut("$([Environment]::GetFolderPath('Programs'))\Seshicator.lnk")
$shortcut.TargetPath = "$bin\Seshicator.exe"
$shortcut.Save()
Start-Process "$bin\Seshicator.exe"
Write-Host 'Seshicator is running. New and existing Claude Code sessions will report to it.'
