param([string]$Version = '0.3.0-preview.1')
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
if ($Version -notmatch '^\d+\.\d+\.\d+(?:-[a-zA-Z0-9.]+)?$') { throw 'Invalid version' }
$stage = Join-Path $PSScriptRoot "output/package/$Version"
New-Item -ItemType Directory -Force -Path $stage,'output/release' | Out-Null
Copy-Item -LiteralPath 'output/build/VPN-KillSwitch.exe','output/build/KillSwitch.Service.exe','LICENSE','README.md' -Destination $stage -Force
$zip = Join-Path $PSScriptRoot "output/release/KillSwitch-$Version-windows.zip"
Compress-Archive -Path "$stage/*" -DestinationPath $zip -Force
$hash = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLowerInvariant()
"$hash  $([IO.Path]::GetFileName($zip))" | Set-Content -LiteralPath "$zip.sha256" -Encoding ascii
Write-Output $zip
