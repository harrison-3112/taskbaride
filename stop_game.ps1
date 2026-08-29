$ErrorActionPreference = 'SilentlyContinue'

$gamePath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'taskbar_game.ps1'))
$gameProcesses = @(Get-CimInstance Win32_Process |
    Where-Object {
        $_.Name -in @('powershell.exe', 'pwsh.exe') -and
        $_.CommandLine -and
        $_.CommandLine.IndexOf($gamePath, [StringComparison]::OrdinalIgnoreCase) -ge 0
    })

foreach ($process in $gameProcesses) {
    Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue
}
