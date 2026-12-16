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
    $SecondHash = (Get-FileHash -LiteralPath $Second -Algorithm SHA256).Hash
    $ThirdHash = (Get-FileHash -LiteralPath $Third -Algorithm SHA256).Hash
    if ($SecondHash -ne $ThirdHash) {
        throw "Self-hosting did not converge: bitc1.exe SHA256=$SecondHash; bitc2.exe SHA256=$ThirdHash"
    }
    Copy-Item $Third (Join-Path $PSScriptRoot 'bitc.exe') -Force
    Write-Output '3/3 done: bitc.exe (self-hosting converged)'
} catch {
    # Preserve the available self-build stages before finally removes the work dir.
    if ($env:BIT_BOOTSTRAP_DIAGNOSTICS) {
        try {
            $Diagnostics = (New-Item -ItemType Directory -Force -Path $env:BIT_BOOTSTRAP_DIAGNOSTICS).FullName
            $Summary = @("Commit: $env:GITHUB_SHA", "Failure: $($_.Exception.Message)")
            foreach ($Stage in @($Second, $Third)) {
                if ($Stage -and (Test-Path -LiteralPath $Stage -PathType Leaf)) {
                    $File = Get-Item -LiteralPath $Stage
                    $Hash = (Get-FileHash -LiteralPath $Stage -Algorithm SHA256).Hash
                    $Summary += "$Hash  $($File.Name) ($($File.Length) bytes)"
                    Copy-Item -LiteralPath $Stage -Destination $Diagnostics
                }
            }
            $Summary | Set-Content -LiteralPath (Join-Path $Diagnostics 'summary.txt') -Encoding UTF8
            Write-Output "Windows bootstrap diagnostics: $Diagnostics"
        } catch {
            Write-Warning "Could not save Windows bootstrap diagnostics: $($_.Exception.Message)"
        }
    }
    throw
} finally {
    Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
    Pop-Location
}
