$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

& (Join-Path $PSScriptRoot 'prepare.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Preparation failed.' }

flutter build windows --release
if ($LASTEXITCODE -ne 0) { throw 'Windows build failed.' }

$exe = Get-ChildItem -Path 'build\windows' -Filter 'buxel.exe' -Recurse -File | Select-Object -First 1
if (-not $exe) { throw 'The Buxel executable was not found in the build output.' }
$releaseDir = $exe.Directory.FullName
Rename-Item -Path $exe.FullName -NewName 'Buxel.exe' -Force

New-Item -ItemType Directory -Force -Path 'dist' | Out-Null
$zipPath = Join-Path $PWD 'dist\Buxel-Windows-x64.zip'
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Compress-Archive -Path (Join-Path $releaseDir '*') -DestinationPath $zipPath -CompressionLevel Optimal
Write-Host "Windows build created: $zipPath" -ForegroundColor Green
