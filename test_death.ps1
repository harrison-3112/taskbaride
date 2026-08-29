# test_death.ps1 - STANDALONE TDD harness for hero death gold penalty (-20%)
# and level-scaled revive delay (Task 7). Never runs the game: it parses
# taskbar_game.ps1, extracts only the functions it needs, defines them via
# Invoke-Expression, stubs the rest, and asserts the death contracts.
# Exit 0 = all pass, exit 1 = at least one FAIL (or parse error).

$ErrorActionPreference = 'Stop'
$script:FailCount = 0
$script:CheckCount = 0

function Assert-True([bool]$condition, [string]$message) {
    if (-not $condition) { throw $message }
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

# Functions under test + their dependency chain. Get-HeroStats calls Get-CfgNum
# (real) and reads $script:Save['equipped_items']; Damage-Hero calls
# Add-FloatText/Add-Gold (stubbed) and reads $script:Save['gold'].
$wanted = @('Get-CfgNum', 'Get-HeroStats', 'Damage-Hero')
$missingDefs = @()
foreach ($name in $wanted) {
    if ($funcTexts.ContainsKey($name)) { Invoke-Expression $funcTexts[$name] }
    else { $missingDefs += $name }
}

# --- Harness stubs / context expected by the extracted code ---
function Write-ErrLog { param($e) $script:TestErrs += $e }
function Mark-SaveDirty { }
function Reset-HeroStats { }
function Add-Gold { param([double]$a) $script:TestGoldDelta += $a }
function Add-FloatText { param($x, $y, $t, $c) $script:TestTexts += ,$t }

$script:Root = $PSScriptRoot
$script:TestErrs = @()
$script:TestGoldDelta = 0.0
$script:TestTexts = @()

# base_hero: minimal-but-sufficient for Get-HeroStats. Keys it dereferences
# directly or via Get-CfgNum: max_hp, damage, speed, attack_cooldown,
# attack_range, projectile_speed, level_bonus{hp_pct,damage_pct} (+ revive_*).
$baseHero = @{
    max_hp = 100; damage = 10; def = 2
    speed = 70; attack_cooldown = 0.8; attack_range = 36; projectile_speed = 240
    revive_base = 3.0; revive_per_level = 0.5; revive_cap = 15.0; revive_seconds = 3
    level_bonus = @{ hp_pct = 0.15; damage_pct = 0.1 }
}
function New-Cfg([hashtable]$hero) { return @{ base_hero = $hero } }
function Copy-Hashtable([hashtable]$h) {
    $c = @{}
    foreach ($k in $h.Keys) { $c[$k] = $h[$k] }
    return $c
}
$script:Cfg = New-Cfg $baseHero
$script:Save = @{ gold = 100.0; equipped_items = @{} }
$script:GroundY = 44.0
$script:Hero = @{ x = 100.0; hp = 100; maxHp = 100; dfn = 2; action = 'Move'; hurtT = 0.0; reviveT = 0.0; revive = 3.0 }

# =====================================================================
# 1. Revive formula: revive = min(cap 15, 3 + (level-1) * 0.5)
# =====================================================================
Run-Check 'revive-l1' {
    $st = Get-HeroStats -cfg $script:Cfg -level 1
    Assert-True ([double]$st.revive -eq 3.0) "level 1 revive expected 3.0, got $($st.revive)"
    "revive=$($st.revive)"
}

Run-Check 'revive-l5' {
    $st = Get-HeroStats -cfg $script:Cfg -level 5
    Assert-True ([double]$st.revive -eq 5.0) "level 5 revive expected 5.0 (3 + 4*0.5), got $($st.revive)"
    "revive=$($st.revive)"
}

Run-Check 'revive-l24' {
    $st = Get-HeroStats -cfg $script:Cfg -level 24
    Assert-True ([double]$st.revive -eq 14.5) "level 24 revive expected 14.5 (3 + 23*0.5), got $($st.revive)"
    "revive=$($st.revive)"
}

Run-Check 'revive-l25-cap-boundary' {
    $st = Get-HeroStats -cfg $script:Cfg -level 25
    Assert-True ([double]$st.revive -eq 15.0) "level 25 revive expected exactly 15.0 (3 + 24*0.5 = cap boundary), got $($st.revive)"
    "revive=$($st.revive)"
}

Run-Check 'revive-l26-capped' {
    $st = Get-HeroStats -cfg $script:Cfg -level 26
    Assert-True ([double]$st.revive -eq 15.0) "level 26 revive expected capped 15.0 (raw 15.5), got $($st.revive)"
    "revive=$($st.revive)"
}

Run-Check 'revive-l30-capped' {
    $st = Get-HeroStats -cfg $script:Cfg -level 30
    Assert-True ([double]$st.revive -eq 15.0) "level 30 revive expected capped 15.0 (raw 17.5), got $($st.revive)"
    "revive=$($st.revive)"
}

# =====================================================================
# 2. Fallbacks: legacy revive_seconds, missing keys, default cap
# =====================================================================
Run-Check 'revive-fallback-no-revive-base' {
    $bh = Copy-Hashtable $baseHero
    $bh.Remove('revive_base')   # revive_seconds=3 remains (legacy fallback)
    $st = Get-HeroStats -cfg (New-Cfg $bh) -level 1
    Assert-True ([double]$st.revive -eq 3.0) "no revive_base: level 1 revive expected 3.0 (legacy revive_seconds), got $($st.revive)"
    "revive=$($st.revive) (legacy revive_seconds)"
}

Run-Check 'revive-fallback-no-revive-keys' {
    $bh = Copy-Hashtable $baseHero
    $bh.Remove('revive_base'); $bh.Remove('revive_seconds')
    $st = Get-HeroStats -cfg (New-Cfg $bh) -level 1
    Assert-True ([double]$st.revive -eq 3.0) "no revive_base/revive_seconds: level 1 revive expected default 3.0, got $($st.revive)"
    "revive=$($st.revive) (default)"
}

Run-Check 'revive-fallback-no-revive-cap' {
    $bh = Copy-Hashtable $baseHero
    $bh.Remove('revive_cap')
    $st = Get-HeroStats -cfg (New-Cfg $bh) -level 30
    Assert-True ([double]$st.revive -eq 15.0) "no revive_cap: level 30 revive expected default-cap 15.0 (raw 17.5), got $($st.revive)"
    "revive=$($st.revive) (default cap)"
}

Run-Check 'revive-fallback-no-revive-per-level' {
    $bh = Copy-Hashtable $baseHero
    $bh.Remove('revive_per_level')
    $st = Get-HeroStats -cfg (New-Cfg $bh) -level 10
    Assert-True ([double]$st.revive -eq 3.0) "no revive_per_level: level 10 revive expected 3.0 (0 per level), got $($st.revive)"
    "revive=$($st.revive) (flat)"
}

# =====================================================================
# 3. Death penalty: -20% of current gold (floor), float texts
# =====================================================================
Run-Check 'death-penalty-20pct' {
    $script:Hero = @{ x = 100.0; hp = 10; maxHp = 100; dfn = 2; action = 'Move'; hurtT = 0.0; reviveT = 0.0; revive = 3.0 }
    $script:Save['gold'] = 100.0
    $script:TestGoldDelta = 0.0
    $script:TestTexts = @()
    Damage-Hero 50
    Assert-True ($script:Hero.action -eq 'Dead') "hero must be Dead after lethal damage, got action='$($script:Hero.action)'"
    Assert-True ([int]$script:Hero.hp -eq 0) "hero hp expected 0 after lethal damage, got $($script:Hero.hp)"
    Assert-True ([double]$script:Hero.reviveT -eq 3.0) "hero reviveT expected 3.0, got $($script:Hero.reviveT)"
    Assert-True ([double]$script:TestGoldDelta -eq -20.0) "gold delta expected -20 (floor(100*0.2)), got $($script:TestGoldDelta)"
    $goldTexts = @($script:TestTexts | Where-Object { [string]$_ -match '^-20 GOLD$' })
    Assert-True ($goldTexts.Count -eq 1) "expected exactly 1 '-20 GOLD' float text, got $($goldTexts.Count): $($script:TestTexts -join ' | ')"
    $koTexts = @($script:TestTexts | Where-Object { [string]$_ -eq 'K.O.' })
    Assert-True ($koTexts.Count -eq 1) "expected exactly 1 'K.O.' float text, got $($koTexts.Count)"
    "delta=$($script:TestGoldDelta), reviveT=$($script:Hero.reviveT), texts='$($script:TestTexts -join ' | ')'"
}

# =====================================================================
# 4. Gold floor / zero / large values
# =====================================================================
Run-Check 'death-gold-floor-5' {
    $script:Hero = @{ x = 100.0; hp = 10; maxHp = 100; dfn = 2; action = 'Move'; hurtT = 0.0; reviveT = 0.0; revive = 3.0 }
    $script:Save['gold'] = 5.0
    $script:TestGoldDelta = 0.0
    $script:TestTexts = @()
    Damage-Hero 50
    Assert-True ([double]$script:TestGoldDelta -eq -1.0) "gold delta expected -1 (floor(5*0.2)=1), got $($script:TestGoldDelta)"
    Assert-True ($script:Hero.action -eq 'Dead') "hero must still die at gold=5"
    "delta=$($script:TestGoldDelta)"
}

Run-Check 'death-gold-zero-no-penalty' {
    $script:Hero = @{ x = 100.0; hp = 10; maxHp = 100; dfn = 2; action = 'Move'; hurtT = 0.0; reviveT = 0.0; revive = 3.0 }
    $script:Save['gold'] = 0.0
    $script:TestGoldDelta = 0.0
    $script:TestTexts = @()
    Damage-Hero 50
    Assert-True ([double]$script:TestGoldDelta -eq 0.0) "gold=0 death must not change gold, got $($script:TestGoldDelta)"
    $goldTexts = @($script:TestTexts | Where-Object { [string]$_ -match '\d+ GOLD' })
    Assert-True ($goldTexts.Count -eq 0) "gold=0 death must emit no '-N GOLD' text, got: $($goldTexts -join ' | ')"
    $koTexts = @($script:TestTexts | Where-Object { [string]$_ -eq 'K.O.' })
    Assert-True ($koTexts.Count -eq 1) "gold=0 death must still emit K.O., got $($koTexts.Count)"
    "delta=$($script:TestGoldDelta), K.O. present, no GOLD text"
}

Run-Check 'death-gold-large' {
    $script:Hero = @{ x = 100.0; hp = 10; maxHp = 100; dfn = 2; action = 'Move'; hurtT = 0.0; reviveT = 0.0; revive = 3.0 }
    $script:Save['gold'] = 100000.0
    $script:TestGoldDelta = 0.0
    $script:TestTexts = @()
    Damage-Hero 50
    Assert-True ([double]$script:TestGoldDelta -eq -20000.0) "gold delta expected -20000 (floor(100000*0.2)), got $($script:TestGoldDelta)"
    "delta=$($script:TestGoldDelta) (real Add-Gold would clamp Save.gold at 0)"
}

# =====================================================================
# 5. Non-lethal damage and already-dead no-op
# =====================================================================
Run-Check 'non-lethal-no-penalty' {
    $script:Hero = @{ x = 100.0; hp = 100; maxHp = 100; dfn = 2; action = 'Move'; hurtT = 0.0; reviveT = 0.0; revive = 3.0 }
    $script:Save['gold'] = 100.0
    $script:TestGoldDelta = 0.0
    $script:TestTexts = @()
    Damage-Hero 50
    Assert-True ($script:Hero.action -ne 'Dead') "non-lethal damage must not kill, got action='$($script:Hero.action)'"
    Assert-True ([int]$script:Hero.hp -eq 52) "expected hp 52 (100 - (50-2)), got $($script:Hero.hp)"
    Assert-True ([double]$script:TestGoldDelta -eq 0.0) "non-lethal must not change gold, got $($script:TestGoldDelta)"
    $koTexts = @($script:TestTexts | Where-Object { [string]$_ -eq 'K.O.' })
    Assert-True ($koTexts.Count -eq 0) "non-lethal must not emit K.O. text"
    "hp=$($script:Hero.hp), delta=$($script:TestGoldDelta)"
}

Run-Check 'already-dead-no-op' {
    $script:Hero = @{ x = 100.0; hp = 0; maxHp = 100; dfn = 2; action = 'Dead'; hurtT = 0.0; reviveT = 3.0; revive = 3.0 }
    $script:Save['gold'] = 100.0
    $script:TestGoldDelta = 0.0
    $script:TestTexts = @()
    Damage-Hero 50
    Assert-True ([int]$script:Hero.hp -eq 0) "dead hero hp must not change, got $($script:Hero.hp)"
    Assert-True ([double]$script:TestGoldDelta -eq 0.0) "dead hero must not lose gold again, got $($script:TestGoldDelta)"
    Assert-True ($script:TestTexts.Count -eq 0) "dead hero must emit no float texts, got: $($script:TestTexts -join ' | ')"
    "no-op (delta=$($script:TestGoldDelta), hp=$($script:Hero.hp))"
}

# =====================================================================
# 6. No harness errors were logged by the extracted code
# =====================================================================
Run-Check 'no-errors-logged-during-harness' {
    Assert-True ($script:TestErrs.Count -eq 0) "Write-ErrLog captured $($script:TestErrs.Count) error(s): $($script:TestErrs[0])"
    "error log clean"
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
