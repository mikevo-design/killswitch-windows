$ErrorActionPreference = 'Stop'
Set-Location (Split-Path $PSScriptRoot -Parent)
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests/engine.tests.ps1
if ($LASTEXITCODE -ne 0) { throw 'Engine tests failed' }
New-Item -ItemType Directory -Force output/build | Out-Null
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
& $compiler /nologo /out:output\build\ArgsEcho.exe tests\ArgsEcho.cs
if ($LASTEXITCODE -ne 0) { throw 'Argument fixture compilation failed' }
$frames = @(Get-ChildItem 'src/mascot/*.png' | ForEach-Object { '/resource:' + $_.FullName + ',KillSwitch.Mascot.' + $_.BaseName })
$locales = @(Get-ChildItem 'src/locales/*.xml' | ForEach-Object { '/resource:' + $_.FullName + ',KillSwitch.Locale.' + $_.BaseName })
& $compiler /nologo /target:exe /main:ProtocolTests /reference:System.Drawing.dll /reference:System.Windows.Forms.dll /reference:System.ServiceProcess.dll /resource:tests\protocol.ps1,KillSwitch.Script /out:output\build\ProtocolTests.exe @locales @frames src\App.cs src\HelpPanel.cs src\MascotMotion.cs src\Localization.cs src\ServiceBridge.cs src\ServiceSetup.cs src\Diagnostics.cs tests\ProtocolTests.cs
if ($LASTEXITCODE -ne 0) { throw 'Protocol test compilation failed' }
& .\output\build\ProtocolTests.exe
if ($LASTEXITCODE -ne 0) { throw 'Protocol tests failed' }
& $compiler /nologo /target:exe /main:LocaleUiTests /reference:System.Drawing.dll /reference:System.Windows.Forms.dll /reference:System.ServiceProcess.dll /resource:tests\protocol.ps1,KillSwitch.Script /resource:src\logo.png,KillSwitch.Logo /out:output\build\LocaleUiTests.exe @locales @frames src\App.cs src\HelpPanel.cs src\MascotMotion.cs src\Localization.cs src\ServiceBridge.cs src\ServiceSetup.cs src\Diagnostics.cs tests\LocaleUiTests.cs
if ($LASTEXITCODE -ne 0) { throw 'UI test compilation failed' }
& .\output\build\LocaleUiTests.exe
if ($LASTEXITCODE -ne 0) { throw 'UI localization tests failed' }
& $compiler /nologo /target:exe /main:GuardTests /reference:System.Drawing.dll /reference:System.Windows.Forms.dll /reference:System.ServiceProcess.dll /resource:tests\protocol.ps1,KillSwitch.Script /out:output\build\GuardTests.exe @locales @frames src\App.cs src\HelpPanel.cs src\MascotMotion.cs src\Localization.cs src\ServiceBridge.cs src\ServiceSetup.cs src\Diagnostics.cs src\GuardService.cs tests\GuardTests.cs
if ($LASTEXITCODE -ne 0) { throw 'Guard test compilation failed' }
& .\output\build\GuardTests.exe
if ($LASTEXITCODE -ne 0) { throw 'Guard tests failed' }
& $compiler /nologo /out:output\build\MascotTests.exe src\MascotMotion.cs tests\MascotTests.cs
if ($LASTEXITCODE -ne 0) { throw 'Mascot test compilation failed' }
& .\output\build\MascotTests.exe
if ($LASTEXITCODE -ne 0) { throw 'Mascot tests failed' }
