$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

& (Join-Path $PSScriptRoot 'prepare.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Preparation failed.' }

flutter build apk --release
if ($LASTEXITCODE -ne 0) { throw 'Android APK build failed.' }

New-Item -ItemType Directory -Force -Path 'dist' | Out-Null
Copy-Item 'build\app\outputs\flutter-apk\app-release.apk' 'dist\Buxel-Android.apk' -Force
Write-Host 'Android build created: dist\Buxel-Android.apk' -ForegroundColor Green
