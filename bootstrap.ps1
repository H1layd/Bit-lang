# Native Windows self-hosting: no compiler, assembler or linker besides bitc.
$ErrorActionPreference = 'Stop'
Push-Location $PSScriptRoot
$Work = Join-Path ([IO.Path]::GetTempPath()) ('bit-bootstrap-' + [Guid]::NewGuid().ToString('N'))
try {
    New-Item -ItemType Directory -Path $Work | Out-Null
    $Seed = Join-Path $PSScriptRoot 'bootstrap/bitc_x86_64-windows.exe'
    if (-not (Test-Path $Seed)) { throw "Missing native Windows seed: $Seed" }
    $First = Join-Path $Work 'bitc0.exe'
    $Second = Join-Path $Work 'bitc1.exe'
    $Third = Join-Path $Work 'bitc2.exe'
    Copy-Item $Seed $First
    Write-Output '1/3 native PE seed -> bitc0'
    & $First build bitc.bit -o $Second
    if ($LASTEXITCODE -ne 0) { throw 'First self-build failed' }
    Write-Output '2/3 bitc1 builds itself'
    & $Second build bitc.bit -o $Third
    if ($LASTEXITCODE -ne 0) { throw 'Second self-build failed' }
    if ((Get-FileHash $Second -Algorithm SHA256).Hash -ne (Get-FileHash $Third -Algorithm SHA256).Hash) {
        throw 'Self-hosting did not converge'
    }
    Copy-Item $Third (Join-Path $PSScriptRoot 'bitc.exe') -Force
    Write-Output '3/3 done: bitc.exe (self-hosting converged)'
} finally {
    Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
    Pop-Location
}
