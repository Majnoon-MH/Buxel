$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
    throw 'Flutter was not found. Install Flutter and add flutter\bin to PATH.'
}

flutter config --enable-windows-desktop
flutter create --project-name buxel --org com.buxel --platforms=android,windows .
if ($LASTEXITCODE -ne 0) { throw 'Flutter platform generation failed.' }

$iconSource = Join-Path $PWD 'assets\branding\Buxel_Icon_02_Wallet.ico'
$iconTarget = Join-Path $PWD 'windows\runner\resources\app_icon.ico'
if (Test-Path (Split-Path -Parent $iconTarget)) {
    Copy-Item $iconSource $iconTarget -Force
}

& (Join-Path $PSScriptRoot 'patch_platforms.ps1')

flutter pub get
if ($LASTEXITCODE -ne 0) { throw 'Dependency resolution failed.' }

dart run flutter_launcher_icons
if ($LASTEXITCODE -ne 0) { throw 'Launcher icon generation failed.' }

Write-Host 'Buxel is prepared for Windows and Android builds.' -ForegroundColor Green
