$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)

$manifest = Join-Path $PWD 'android\app\src\main\AndroidManifest.xml'
if (Test-Path $manifest) {
    $content = [System.IO.File]::ReadAllText($manifest)
    $updated = [regex]::Replace($content, 'android:label="[^"]+"', 'android:label="Buxel"', 1)
    [System.IO.File]::WriteAllText($manifest, $updated, [System.Text.UTF8Encoding]::new($false))
}

Write-Host 'Buxel platform metadata patched where generated files were present.'
