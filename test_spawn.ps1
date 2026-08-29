# test_spawn.ps1 - STANDALONE TDD harness for the level-accelerated spawn
# curve (Task 8). Never runs the game: it parses taskbar_game.ps1, extracts
# only the functions it needs, defines them via Invoke-Expression, stubs the
# rest, and asserts the spawn-interval contracts:
#
#   effective interval = max(spawn_interval_min,
#                            spawn_interval - (level-1) * spawn_shrink_per_level)
#
# Design note (deliberate improvement over the planned inline max() inside
# Update-World): the curve lives in a dedicated helper Get-SpawnInterval so it
# is unit-testable in isolation, mirroring the Get-HeroStats/Get-CfgNum style.
# Exit 0 = all pass, exit 1 = at least one FAIL (or parse error).
#
# Float note: spawn_shrink_per_level 0.05 is not binary-exact, so expected
# values are compared with a 1e-9 tolerance (Assert-Close) instead of -eq;
# e.g. level 30 really computes 1.5499999999999998 in double arithmetic,
# while the 1.2 floor boundary (level 37) lands exactly.

$ErrorActionPreference = 'Stop'
$script:FailCount = 0
$script:CheckCount = 0

function Assert-True([bool]$condition, [string]$message) {
    if (-not $condition) { throw $message }
}

function Assert-Close([double]$actual, [double]$expected, [string]$message, [double]$tol = 1e-9) {
    Assert-True ([math]::Abs($actual - $expected) -le $tol) "$message (expected ~$expected +/- $tol, got $actual)"
}

function Run-Check([string]$name, [scriptblock]$body) {
    $script:CheckCount++
    try {
        $detail = & $body
        if ($null -eq $detail) { $detail = 'ok' }
        Write-Host ("PASS: {0} ({1})" -f $name, $detail)
    } catch {
        $script:FailCount++
        Write-Host ("FAIL: {0} -- {1}" -f $name, $_.Exception.Message)
    }
}

$gamePath = Join-Path $PSScriptRoot 'taskbar_game.ps1'
if (-not (Test-Path -LiteralPath $gamePath -PathType Leaf)) {
    Write-Host "FATAL: game file not found: $gamePath"
    exit 1
}

$tokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($gamePath, [ref]$tokens, [ref]$parseErrors)
if ($null -ne $parseErrors -and $parseErrors.Count -gt 0) {
    foreach ($pe in $parseErrors) { Write-Host ("PARSE ERROR: {0}" -f $pe.Message) }
    exit 1
}

# --- Extract function definitions from the game file ---
$funcTexts = @{}
foreach ($fd in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
    $funcTexts[$fd.Name] = $fd.Extent.Text
}

# Functions under test + their dependency chain. Get-SpawnInterval calls
# Get-CfgNum (real) and reads $script:Cfg keys + $script:Hero.level.
$wanted = @('Get-CfgNum', 'Get-SpawnInterval')
$missingDefs = @()
foreach ($name in $wanted) {
    if ($funcTexts.ContainsKey($name)) { Invoke-Expression $funcTexts[$name] }
    else { $missingDefs += $name }
}

# --- Harness stubs / context expected by the extracted code ---
function Write-ErrLog { param($e) $script:TestErrs += $e }

$script:Root = $PSScriptRoot
$script:TestErrs = @()

# Task 8 keys: Get-SpawnInterval reads exactly these three config values plus
# $script:Hero.level; everything else falls back inside Get-CfgNum.
$script:Cfg = @{ spawn_interval = 3.0; spawn_interval_min = 1.2; spawn_shrink_per_level = 0.05 }
$script:Hero = @{ level = 1 }

function Copy-Hashtable([hashtable]$h) {
    $c = @{}
    foreach ($k in $h.Keys) { $c[$k] = $h[$k] }
    return $c
}

# =====================================================================
# 1. Linear acceleration: interval = 3 - (level-1) * 0.05, floor 1.2
# =====================================================================
Run-Check 'spawn-l1' {
    $script:Hero.level = 1
    $iv = Get-SpawnInterval
    Assert-Close $iv 3.0 "level 1 interval expected 3.0 (no shrink yet), got $iv"
    "interval=$iv"
}

Run-Check 'spawn-l10' {
    $script:Hero.level = 10
    $iv = Get-SpawnInterval
    Assert-Close $iv 2.55 "level 10 interval expected 2.55 (3 - 9*0.05), got $iv"
    "interval=$iv"
}

Run-Check 'spawn-l30' {
    $script:Hero.level = 30
    $iv = Get-SpawnInterval
    Assert-Close $iv 1.55 "level 30 interval expected 1.55 (3 - 29*0.05), got $iv"
    "interval=$iv"
}

Run-Check 'spawn-l37-boundary' {
    $script:Hero.level = 37
    $iv = Get-SpawnInterval
    Assert-Close $iv 1.2 "level 37 interval expected exactly 1.2 (3 - 36*0.05 == min boundary), got $iv"
    "interval=$iv (raw == min boundary)"
}

Run-Check 'spawn-l40-clamped' {
    $script:Hero.level = 40
    $iv = Get-SpawnInterval
    Assert-Close $iv 1.2 "level 40 interval expected clamped 1.2 (raw 1.05), got $iv"
    Assert-True ($iv -ge 1.2) "interval must never drop below min 1.2, got $iv"
    "interval=$iv (clamped up from 1.05)"
}

Run-Check 'spawn-l100-clamped' {
    $script:Hero.level = 100
    $iv = Get-SpawnInterval
    Assert-Close $iv 1.2 "level 100 interval expected clamped 1.2 (raw 0.05), got $iv"
    "interval=$iv (clamped)"
}

# =====================================================================
# 2. Fallbacks: missing spawn_interval_min / shrink / spawn_interval
# =====================================================================
Run-Check 'spawn-fallback-no-min' {
    $full = $script:Cfg
    $cfg2 = Copy-Hashtable $full
    $cfg2.Remove('spawn_interval_min')
    $script:Cfg = $cfg2
    try {
        $script:Hero.level = 10
        Assert-Close (Get-SpawnInterval) 2.55 "no spawn_interval_min, level 10 expected 2.55 (min only clamps the floor), got $((Get-SpawnInterval))"
        $script:Hero.level = 40
        $iv = Get-SpawnInterval
        Assert-Close $iv 1.2 "no spawn_interval_min: level 40 expected default-min 1.2 (raw 1.05 clamped up), got $iv"
    } finally {
        $script:Cfg = $full
    }
    "min default 1.2 applied"
}

Run-Check 'spawn-fallback-no-shrink' {
    $full = $script:Cfg
    $cfg2 = Copy-Hashtable $full
    $cfg2.Remove('spawn_shrink_per_level')
    $script:Cfg = $cfg2
    try {
        $script:Hero.level = 10
        $iv = Get-SpawnInterval
        Assert-Close $iv 2.55 "no shrink: level 10 expected default shrink 0.05 -> 2.55, got $iv"
    } finally {
        $script:Cfg = $full
    }
    "shrink default 0.05 applied"
}

Run-Check 'spawn-fallback-no-spawn-interval' {
    # Chosen semantics (documented): Normalize-Config does NOT coerce
    # spawn_interval, so the base comes from Get-CfgNum's fallback 3.0 when
    # the key is missing -- instead of the legacy [double]$null -> 0 collapse
    # that would slam every interval onto the 1.2 floor.
    $full = $script:Cfg
    $cfg2 = Copy-Hashtable $full
    $cfg2.Remove('spawn_interval')
    $script:Cfg = $cfg2
    try {
        $script:Hero.level = 1
        Assert-Close (Get-SpawnInterval) 3.0 "missing spawn_interval: level 1 expected base default 3.0, got $((Get-SpawnInterval))"
        $script:Hero.level = 10
        Assert-Close (Get-SpawnInterval) 2.55 "missing spawn_interval: level 10 expected 2.55 from base default, got $((Get-SpawnInterval))"
    } finally {
        $script:Cfg = $full
    }
    "base default 3.0 (Get-CfgNum fallback)"
}

# =====================================================================
# 3. No harness errors were logged by the extracted code
# =====================================================================
Run-Check 'no-errors-logged-during-harness' {
    Assert-True ($script:TestErrs.Count -eq 0) "Write-ErrLog captured $($script:TestErrs.Count) error(s): $($script:TestErrs[0])"
    "error log clean"
}

# =====================================================================
# 4. Wiring: Update-World in the game file must actually call
#    Get-SpawnInterval (guards against reverting the call site while
#    the helper still passes its own unit checks)
# =====================================================================
Run-Check 'update-world-wires-get-spawninterval' {
    $uwText = $funcTexts['Update-World']
    Assert-True ($null -ne $uwText) 'Update-World definition not found in game file'
    Assert-True ($uwText -match 'Get-SpawnInterval') 'Update-World does not call Get-SpawnInterval (call site reverted?)'
    Assert-True ($uwText -notmatch '\[double\]\$script:Cfg\[.spawn_interval.\]') 'Update-World still reads spawn_interval directly (legacy read present)'
    "Update-World calls Get-SpawnInterval; no legacy direct read"
}

# =====================================================================
# Summary
# =====================================================================
Write-Host ''
if ($missingDefs.Count -gt 0) {
    Write-Host ("MISSING FUNCTION DEFINITIONS IN GAME FILE: {0}" -f ($missingDefs -join ', '))
}
$passed = $script:CheckCount - $script:FailCount
Write-Host ("{0}/{1} checks passed." -f $passed, $script:CheckCount)
if ($script:FailCount -gt 0 -or $missingDefs.Count -gt 0) {
    exit 1
}
Write-Host 'ALL PASS'
exit 0
