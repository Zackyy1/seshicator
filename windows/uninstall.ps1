# Removes the hooks/statusline from ~\.claude\settings.json (with backup), the startup entry, the shortcut, preferences and the app.
$ErrorActionPreference = 'Stop'
$hook = "$HOME\.seshicator\bin\seshicator-hook.exe"
if (Test-Path $hook) {
    & $hook uninstall
    if ($LASTEXITCODE) { throw 'Could not remove the hooks; nothing else was removed.' }
}
Get-Process Seshicator -ErrorAction SilentlyContinue | Stop-Process -Force -PassThru | Wait-Process
Remove-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run' Seshicator -ErrorAction SilentlyContinue
foreach ($path in 'HKCU:\Software\Seshicator', "$([Environment]::GetFolderPath('Programs'))\Seshicator.lnk", "$HOME\.seshicator") {
    if (Test-Path $path) { Remove-Item $path -Recurse -Force }
}
Write-Host 'Seshicator removed.'
