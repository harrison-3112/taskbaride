$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$errs = $null; $tokens = $null
[void][System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $root 'taskbar_game.ps1'), [ref]$tokens, [ref]$errs)
if ($errs -and $errs.Count -gt 0) {
    $errs | ForEach-Object { Write-Host "SYNTAX ERROR: $($_.Message)" }
    exit 1
}
Write-Host 'SYNTAX OK'
foreach ($json in @('config.json', 'save.json')) {
    $p = Join-Path $root $json
    if (Test-Path $p) {
        try { Get-Content $p -Raw -Encoding UTF8 | ConvertFrom-Json | Out-Null; Write-Host "JSON OK: $json" }
        catch { Write-Host "JSON BROKEN: $json - $($_.Exception.Message)"; exit 1 }
    } else { Write-Host "JSON ABSENT: $json" }
}
