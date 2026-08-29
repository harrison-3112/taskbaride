# test_boss.ps1 - STANDALONE TDD harness for boss respawn cycles + tier scaling (Task 6).
# Never runs the game: it parses taskbar_game.ps1, extracts only the functions it needs,
# defines them via Invoke-Expression, stubs the rest, and asserts the boss contracts.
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

# Functions under test + their dependency chain. Spawn-Bosses calls New-CombatEntity,
# Test-BossSpawnReady and Add-FloatText (stubbed); Kill-Monster calls Get-CfgNum (real)
# plus Add-Gold/Add-FloatText/Drop-Loot/Reset-HeroStats/Add-Ring (stubbed).
$wanted = @('New-CombatEntity', 'Spawn-Bosses', 'Test-BossSpawnReady', 'Kill-Monster',
            'Get-CfgNum', 'Get-EntityCombatConfig', 'Get-EffectiveEntityAttackType')
$missingDefs = @()
foreach ($name in $wanted) {
    if ($funcTexts.ContainsKey($name)) { Invoke-Expression $funcTexts[$name] }
    else { $missingDefs += $name }
}

# --- Harness stubs / context expected by the extracted code ---
function Write-ErrLog { param($e) $script:TestErrs += $e }
function Mark-SaveDirty { }
function Add-Gold { param([double]$a) $script:TestGold += $a }
function Add-FloatText { param($x, $y, $t, $c) $script:TestTexts += ,$t }
function Add-Ring { }
function Add-Spark { }
function Drop-Loot { param($x, $isBoss) }
function Reset-HeroStats { }
$script:Sprites = @{}

$script:Root = $PSScriptRoot
$script:TestErrs = @()
$script:TestGold = 0.0
$script:TestTexts = @()

# Boss fixtures. skel keeps a huge spawn_value so it stays dormant during the
# Spawn-Bosses cycle checks (2-6); it is exercised directly in its own tier check.
$goatDef = @{
    id = 'goat_reaper'; name = 'Goat Fiend Reaper'
    hp = 450; damage = 22; def = 4; speed = 25; exp = 300; fly_height = 0
    attack_type = 'melee'; attack_range = 40; projectile_speed = 180; atk_speed = 0.8
    spawn_type = 'after_time'; spawn_value = 60; drop_item = ''; respawn_interval = 180
}
$skelDef = @{
    id = 'skel'; name = 'Skeletal Archmage'
    hp = 100; damage = 15; def = 2; speed = 20; exp = 100; fly_height = 0
    attack_type = 'range'; attack_range = 180; projectile_speed = 190; atk_speed = 0.85
    spawn_type = 'after_time'; spawn_value = 99999; drop_item = ''; respawn_interval = 180
}
$script:Cfg = @{
    bosses       = @($goatDef, $skelDef)
    monsters     = @()
    max_monsters = 5
    economy      = @{ gold_per_exp = 0.2 }
    exp_base     = 50
    exp_growth   = 1.35
}
$script:TimeAccum = 0.0
$script:Monsters = New-Object 'System.Collections.Generic.List[hashtable]'
$script:BossTier = @{}
$script:BossNextSpawn = @{}
$script:WorldW = 800.0
$script:GroundY = 44.0
$script:SpriteH = 32
$script:Paused = $false
$script:RestMode = $false
$script:KillCount = 0
$script:Hero = @{ x = 100.0; dmg = 20; dfn = 2; hp = 100; maxHp = 100; action = 'Move'; level = 1; exp = 0; expNext = 50 }
$script:Save = @{ gold = 0.0; hero = @{ level = 1; exp = 0; kills = 0 }; inventory = @(); equipped_items = @{} }

# =====================================================================
# 1. New-CombatEntity scales hp/dmg/exp per tier (x1.6/x1.3/x1.5, ceiling)
#    and keeps melee boss range 30; tier 0 stays at the raw def values
# =====================================================================
Run-Check 'new-combat-entity-tier-scaling' {
    $t2 = New-CombatEntity $goatDef 100.0 $true -tier 2
    $wantHp  = [int][math]::Ceiling(450 * [math]::Pow(1.6, 2))
    $wantDmg = [int][math]::Ceiling(22 * [math]::Pow(1.3, 2))
    $wantExp = [int][math]::Ceiling(300 * [math]::Pow(1.5, 2))
    Assert-True ([int]$t2.hp -eq $wantHp) "tier-2 hp expected $wantHp (ceil(450*1.6^2)), got $($t2.hp)"
    Assert-True ([int]$t2.maxHp -eq $wantHp) "tier-2 maxHp expected $wantHp, got $($t2.maxHp)"
    Assert-True ([int]$t2.dmg -eq $wantDmg) "tier-2 dmg expected $wantDmg (ceil(22*1.3^2)), got $($t2.dmg)"
    Assert-True ([int]$t2.exp -eq $wantExp) "tier-2 exp expected $wantExp (ceil(300*1.5^2)), got $($t2.exp)"
    Assert-True ([double]$t2.range -eq 30.0) "tier-2 melee boss range expected 30, got $($t2.range)"
    Assert-True ([bool]$t2.isBoss) "tier-2 entity must be flagged isBoss"
    $t0 = New-CombatEntity $goatDef 100.0 $true
    Assert-True ([int]$t0.hp -eq 450) "tier-0 hp expected unscaled 450, got $($t0.hp)"
    Assert-True ([int]$t0.dmg -eq 22) "tier-0 dmg expected unscaled 22, got $($t0.dmg)"
    $t40 = New-CombatEntity $goatDef 100.0 $true -tier 40
    Assert-True ([int64]$t40.hp -le 2147483647) "tier-40 hp must be clamped below Int32.MaxValue, got $($t40.hp)"
    "tier2 hp=$($t2.hp) dmg=$($t2.dmg) exp=$($t2.exp) range=$($t2.range); tier0 hp=$($t0.hp) dmg=$($t0.dmg); tier40 clamped hp=$($t40.hp)"
}

# =====================================================================
# 2. First spawn gating: at TimeAccum 30 nothing spawns, at 60 exactly one
#    unscaled (tier 0) boss appears with a plain 'BOSS:' label, no '(T'
# =====================================================================
Run-Check 'first-spawn-gating-and-unscaled-boss' {
    $script:TimeAccum = 30.0
    Spawn-Bosses
    Assert-True ($script:Monsters.Count -eq 0) "TimeAccum=30 must spawn nothing, got Monsters.Count=$($script:Monsters.Count)"
    $script:TimeAccum = 60.0
    Spawn-Bosses
    Assert-True ($script:Monsters.Count -eq 1) "TimeAccum=60 must spawn exactly 1 boss, got Monsters.Count=$($script:Monsters.Count)"
    $boss1 = $script:Monsters[0]
    Assert-True ([int]$boss1.hp -eq 450) "first boss hp expected 450 (tier 0), got $($boss1.hp)"
    $bossTexts = @($script:TestTexts | Where-Object { [string]$_ -like 'BOSS:*' })
    Assert-True ($bossTexts.Count -eq 1) "expected exactly 1 'BOSS:' float text, got $($bossTexts.Count): $($bossTexts -join ' | ')"
    Assert-True ($bossTexts[0] -notlike '*(T*') "first boss text must NOT carry a tier label, got '$($bossTexts[0])'"
    "hp=$($boss1.hp), text='$($bossTexts[0])'"
}

# =====================================================================
# 3. Killing the first boss arms the respawn cycle: tier 1, next spawn
#    scheduled at death time + respawn_interval (60 + 180 = 240)
# =====================================================================
Run-Check 'kill-arms-respawn-cycle' {
    $boss1 = $script:Monsters[0]
    Kill-Monster $boss1
    Assert-True ($script:BossTier['goat_reaper'] -eq 1) "BossTier['goat_reaper'] expected 1, got $($script:BossTier['goat_reaper'])"
    Assert-True ([double]$script:BossNextSpawn['goat_reaper'] -eq 240.0) "BossNextSpawn['goat_reaper'] expected 240 (60 + 180), got $($script:BossNextSpawn['goat_reaper'])"
    "tier=1, next=240"
}

# =====================================================================
# 4. Respawn at TimeAccum 300 (>= 240): 2nd spawn scaled by tier 1 and
#    labeled '(T2)'
# =====================================================================
Run-Check 'respawn-at-300s-carries-tier2' {
    $script:TimeAccum = 300.0
    Spawn-Bosses
    Assert-True ($script:Monsters.Count -eq 2) "TimeAccum=300 must spawn the 2nd goat boss, got Monsters.Count=$($script:Monsters.Count)"
    $boss2 = $script:Monsters[1]
    $wantHp = [int][math]::Ceiling(450 * [math]::Pow(1.6, 1))
    Assert-True ([int]$boss2.hp -eq $wantHp) "2nd boss hp expected $wantHp (ceil(450*1.6^1)), got $($boss2.hp)"
    $bossTexts = @($script:TestTexts | Where-Object { [string]$_ -like 'BOSS:*' })
    Assert-True ($bossTexts.Count -eq 2) "expected 2 'BOSS:' float texts, got $($bossTexts.Count): $($bossTexts -join ' | ')"
    Assert-True ($bossTexts[1] -like '*(T2)*') "2nd boss text must contain '(T2)', got '$($bossTexts[1])'"
    "hp=$($boss2.hp), text='$($bossTexts[1])'"
}

# =====================================================================
# 5. Second kill raises tier to 2 and pushes next spawn to 300+180=480;
#    TimeAccum 400 (< 480) must not spawn a 3rd boss
# =====================================================================
Run-Check 'second-kill-tier2-next-480-no-early-spawn' {
    $boss2 = $script:Monsters[1]
    Kill-Monster $boss2
    Assert-True ($script:BossTier['goat_reaper'] -eq 2) "BossTier['goat_reaper'] expected 2, got $($script:BossTier['goat_reaper'])"
    Assert-True ([double]$script:BossNextSpawn['goat_reaper'] -eq 480.0) "BossNextSpawn['goat_reaper'] expected 480 (300 + 180), got $($script:BossNextSpawn['goat_reaper'])"
    $script:TimeAccum = 400.0
    Spawn-Bosses
    Assert-True ($script:Monsters.Count -eq 2) "TimeAccum=400 (<480) must NOT spawn a 3rd boss, got Monsters.Count=$($script:Monsters.Count)"
    "tier=2, next=480, no spawn at 400"
}

# =====================================================================
# 6. max_monsters cap still stops spawning (break), no extra BOSS text
# =====================================================================
Run-Check 'max-monsters-cap-still-honored' {
    $script:TimeAccum = 480.0
    while ($script:Monsters.Count -lt 5) {
        $script:Monsters.Add(@{ id = 'filler'; hp = 10; exp = 5; dfn = 0; x = 50.0; flyH = 0.0; action = 'Move'; isBoss = $false })
    }
    Spawn-Bosses
    Assert-True ($script:Monsters.Count -eq 5) "spawn must stop at max_monsters=5, got Monsters.Count=$($script:Monsters.Count)"
    $bossTexts = @($script:TestTexts | Where-Object { [string]$_ -like 'BOSS:*' })
    Assert-True ($bossTexts.Count -eq 2) "capped spawn must emit no new BOSS text, got $($bossTexts.Count)"
    "blocked at cap (count=5)"
}

# =====================================================================
# 7. Range boss scales too: 'skel' at tier 1 keeps attackType 'range'
#    and gets exp = ceil(100 * 1.5)
# =====================================================================
Run-Check 'skel-range-boss-tier-scaling' {
    $s = New-CombatEntity $skelDef 100.0 $true -tier 1
    Assert-True ([string]$s.attackType -eq 'range') "skel attackType expected 'range', got '$($s.attackType)'"
    $wantExp = [int][math]::Ceiling(100 * [math]::Pow(1.5, 1))
    Assert-True ([int]$s.exp -eq $wantExp) "skel tier-1 exp expected $wantExp (ceil(100*1.5)), got $($s.exp)"
    "attackType=$($s.attackType), exp=$($s.exp)"
}

# =====================================================================
# 8. Live-boss guard: a LIVE boss with a PAST respawn deadline must not
#    double-spawn; a Die-ing corpse must NOT block the scheduled spawn
# =====================================================================
Run-Check 'live-boss-guard-blocks-double-spawn' {
    $script:Monsters.Clear()
    $script:BossTier = @{}
    $script:BossNextSpawn = @{}
    $script:TimeAccum = 500.0
    $textsBefore = @($script:TestTexts).Count
    $bannersBefore = @($script:TestTexts | Where-Object { $_ -like 'BOSS:*' }).Count
    $live = New-CombatEntity $goatDef (-20.0) $true 0
    $script:Monsters.Add($live)
    $script:BossNextSpawn['goat_reaper'] = 499.0   # deadline already past
    $before = $script:Monsters.Count
    Spawn-Bosses
    Assert-True ($script:Monsters.Count -eq $before) "live boss should block respawn (count $before -> $($script:Monsters.Count))"
    $bannersAfter = @($script:TestTexts | Where-Object { $_ -like 'BOSS:*' }).Count
    Assert-True (($bannersAfter - $bannersBefore) -eq 0) "no new BOSS banner while live boss alive, got delta $($bannersAfter - $bannersBefore)"
    $live.action = 'Die'                           # corpse must not block
    Spawn-Bosses
    Assert-True ($script:Monsters.Count -eq ($before + 1)) "Die-ing corpse should not block respawn (count -> $($script:Monsters.Count))"
    "guard blocks live boss; corpse allows respawn"
}

# =====================================================================
# 9. No harness errors were logged by the extracted code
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
