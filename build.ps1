param([switch]$Preview)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
Add-Type -AssemblyName System.Drawing
New-Item -ItemType Directory -Force output/build, output/preview | Out-Null
$logo = Join-Path $PSScriptRoot 'src/logo.png'
# Package the selected artwork as a multi-resolution Windows icon.
$source = [Drawing.Image]::FromFile($logo)
$frames = @()
try {
    foreach ($size in @(16,32,48,64,128,256)) {
        $bitmap = New-Object Drawing.Bitmap $size,$size
        $graphics = [Drawing.Graphics]::FromImage($bitmap)
        $graphics.Clear([Drawing.Color]::Black)
        $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $graphics.DrawImage($source, (New-Object Drawing.Rectangle 0,0,$size,$size), 100,130,1080,940,[Drawing.GraphicsUnit]::Pixel)
        $stream = New-Object IO.MemoryStream
        $bitmap.Save($stream, [Drawing.Imaging.ImageFormat]::Png)
        $frames += ,@($size, $stream.ToArray())
        $stream.Dispose(); $graphics.Dispose(); $bitmap.Dispose()
    }
} finally { $source.Dispose() }
$iconStream = [IO.File]::Create((Join-Path $PSScriptRoot 'src/app.ico'))
$writer = New-Object IO.BinaryWriter $iconStream
try {
    $writer.Write([uint16]0); $writer.Write([uint16]1); $writer.Write([uint16]$frames.Count)
    $offset = 6 + 16 * $frames.Count
    foreach ($frame in $frames) {
        $dimension = if ($frame[0] -eq 256) { 0 } else { $frame[0] }
        $writer.Write([byte]$dimension); $writer.Write([byte]$dimension)
        $writer.Write([byte]0); $writer.Write([byte]0)
        $writer.Write([uint16]1); $writer.Write([uint16]32)
        $writer.Write([uint32]$frame[1].Length); $writer.Write([uint32]$offset)
        $offset += $frame[1].Length
    }
    foreach ($frame in $frames) { $writer.Write([byte[]]$frame[1]) }
} finally { $writer.Dispose(); $iconStream.Dispose() }
# Windows PowerShell 5.1 needs a BOM for Cyrillic source text.
$scriptPath = Join-Path $PSScriptRoot 'src/killswitch.ps1'
[IO.File]::WriteAllText($scriptPath, [IO.File]::ReadAllText($scriptPath), (New-Object Text.UTF8Encoding $true))
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$target = if ($Preview) { 'output/build/KillSwitch.Preview.exe' } else { 'output/build/VPN-KillSwitch.exe' }
$options = @('/nologo','/target:winexe','/optimize+','/reference:System.Drawing.dll','/reference:System.Windows.Forms.dll','/reference:System.ServiceProcess.dll',
    '/resource:src\killswitch.ps1,KillSwitch.Script','/resource:src\logo.png,KillSwitch.Logo','/win32icon:src\app.ico',('/out:' + $target.Replace('/','\')))
foreach ($locale in Get-ChildItem 'src/locales/*.xml') { $options += ('/resource:' + $locale.FullName + ',KillSwitch.Locale.' + $locale.BaseName) }
foreach ($frame in Get-ChildItem 'src/mascot/*.png') { $options += ('/resource:' + $frame.FullName + ',KillSwitch.Mascot.' + $frame.BaseName) }
if ($Preview) { $options += '/win32manifest:src\preview.manifest' } else { $options += '/win32manifest:src\app.manifest' }
& $compiler @options /main:KillSwitch.Program 'src\App.cs' 'src\HelpPanel.cs' 'src\MascotMotion.cs' 'src\Localization.cs' 'src\ServiceBridge.cs' 'src\ServiceSetup.cs' 'src\Diagnostics.cs' 'src\AssemblyInfo.cs'
if ($LASTEXITCODE -ne 0) { throw 'Compilation failed' }
Write-Output "Built $target"
if (-not $Preview) {
    $serviceOptions = @($options | Where-Object { $_ -notlike '/out:*' -and $_ -notlike '/win32manifest:*' })
    & $compiler @serviceOptions /main:KillSwitch.GuardService /out:output\build\KillSwitch.Service.exe /win32manifest:src\app.manifest src\App.cs src\HelpPanel.cs src\MascotMotion.cs src\Localization.cs src\ServiceBridge.cs src\ServiceSetup.cs src\Diagnostics.cs src\GuardService.cs src\AssemblyInfo.cs
    if ($LASTEXITCODE -ne 0) { throw 'Service compilation failed' }
}
