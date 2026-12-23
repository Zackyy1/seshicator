# Builds from source, then lets Seshicator.exe install and start itself (see Setup.cs).
$ErrorActionPreference = 'Stop'
& "$PSScriptRoot\build.ps1"
# Not -Wait: that would also wait for the app the installer starts.
$setup = Start-Process "$PSScriptRoot\build\Seshicator.exe" -PassThru
$null = $setup.Handle # Without this, ExitCode stays empty.
$setup.WaitForExit()
if ($setup.ExitCode) { throw 'Install failed' }
Write-Host 'Seshicator is running. New and existing Claude Code sessions will report to it.'
