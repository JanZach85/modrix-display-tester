$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $repoRoot

$releaseDir = Join-Path $repoRoot "build\windows\x64\runner\Release"
$distDir = Join-Path $repoRoot "build\dist\modrix_display_tester_windows"
if (Test-Path $releaseDir) {
    Remove-Item -LiteralPath $releaseDir -Recurse -Force
}
if (Test-Path $distDir) {
    Remove-Item -LiteralPath $distDir -Recurse -Force
}

flutter build windows --release @args

New-Item -ItemType Directory -Force -Path $distDir | Out-Null
Copy-Item -Path (Join-Path $releaseDir "*") -Destination $distDir -Recurse -Force

Write-Host "Display tester build staged in $distDir"
Write-Host "Copy the whole directory to the cash register and run modrix_display_tester.exe"
