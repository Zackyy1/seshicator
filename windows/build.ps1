# Builds windows\build\Seshicator.exe (which carries seshicator-hook.exe inside) with the C# compiler that ships in Windows, then runs the tests.
$ErrorActionPreference = 'Stop'
$out = Join-Path $PSScriptRoot 'build'
New-Item -ItemType Directory -Force $out | Out-Null
$framework = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"

function Invoke-Csc {
    & "$framework\csc.exe" /nologo /optimize+ /warnaserror+ /codepage:65001 /platform:x64 "/lib:$framework,$framework\WPF" /r:System.Web.Extensions.dll @args
    if ($LASTEXITCODE) { throw 'Build failed' }
}

Push-Location $PSScriptRoot
try {
    Invoke-Csc /target:exe "/out:$out\seshicator-tests.exe" Core.cs Tests.cs
    & "$out\seshicator-tests.exe"
    if ($LASTEXITCODE) { throw 'Tests failed' }
    Invoke-Csc /target:exe "/out:$out\seshicator-hook.exe" Core.cs Hook.cs
    Invoke-Csc /target:winexe "/out:$out\Seshicator.exe" /win32manifest:app.manifest /win32icon:Seshicator.ico `
        "/resource:$out\seshicator-hook.exe,seshicator-hook.exe" /r:Microsoft.CSharp.dll /r:System.Core.dll `
        /r:PresentationFramework.dll /r:PresentationCore.dll /r:WindowsBase.dll /r:System.Xaml.dll /r:System.Windows.Forms.dll /r:System.Drawing.dll `
        Core.cs App.cs Setup.cs Services.cs Island.cs Views.cs
} finally { Pop-Location }
Write-Host "Built $(Resolve-Path $out)"
