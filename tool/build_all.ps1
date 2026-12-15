$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

& (Join-Path $PSScriptRoot 'prepare.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Preparation failed.' }

flutter build windows --release
if ($LASTEXITCODE -ne 0) { throw 'Windows build failed.' }
$exe = Get-ChildItem -Path 'build\windows' -Filter 'buxel.exe' -Recurse -File | Select-Object -First 1
if (-not $exe) { throw 'The Buxel executable was not found.' }
$releaseDir = $exe.Directory.FullName
Rename-Item -Path $exe.FullName -NewName 'Buxel.exe' -Force
New-Item -ItemType Directory -Force -Path 'dist' | Out-Null
$windowsZip = Join-Path $PWD 'dist\Buxel-Windows-x64.zip'
if (Test-Path $windowsZip) { Remove-Item $windowsZip -Force }
Compress-Archive -Path (Join-Path $releaseDir '*') -DestinationPath $windowsZip -CompressionLevel Optimal

flutter build apk --release
if ($LASTEXITCODE -ne 0) { throw 'Android build failed.' }
Copy-Item 'build\app\outputs\flutter-apk\app-release.apk' 'dist\Buxel-Android.apk' -Force

Write-Host 'Buxel Windows and Android builds are ready in the dist folder.' -ForegroundColor Green
