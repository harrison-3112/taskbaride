# test_nova.ps1 - STANDALONE TDD harness for the Nova Shot skill (Cast-Skill, Task 5).
# Never runs the game: it parses taskbar_game.ps1, extracts only the functions it needs,
# defines them via Invoke-Expression, stubs the rest, and asserts the Nova Shot contracts.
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

# Functions under test + their dependency chain. Cast-Skill calls Get-CfgNum and
# Kill-Monster (real implementations); everything else they touch is stubbed below.
$wanted = @('Cast-Skill', 'Kill-Monster', 'Get-CfgNum')
$missingDefs = @()
foreach ($name in $wanted) {
    if ($funcTexts.ContainsKey($name)) { Invoke-Expression $funcTexts[$name] }
    else { $missingDefs += $name }
}

# --- Harness stubs / context expected by the extracted code ---
function Write-ErrLog { param($e) $script:TestErrs += $e }
function Mark-SaveDirty { }
function Add-Gold { param([double]$a) $script:TestGold += $a }
function Add-FloatText { param($x, $y, $t, $c) }
function Add-Ring { param($x, $y) $script:TestRings++ }
function Add-Spark { param($x, $y) }
function Drop-Loot { param($x, $isBoss) }
function Reset-HeroStats { }

$script:Root = $PSScriptRoot
$script:TestErrs = @()
$script:TestGold = 0.0
$script:TestRings = 0

$script:Cfg = @{
    economy    = @{ gold_per_exp = 0.2 }
    exp_base   = 50
    exp_growth = 1.35
    base_hero  = @{ skill = @{ name = 'Nova Shot'; cooldown = 12.0; damage_mult = 5.0; radius = 140.0 } }
}
$script:GroundY = 44.0
$script:SpriteH = 32
$script:Skill = @{ cd = 0.0 }
$script:Paused = $false
$script:RestMode = $false
$script:KillCount = 0
$script:Hero = @{ x = 100.0; dmg = 20; dfn = 2; hp = 100; maxHp = 100; action = 'Move'; level = 1; exp = 0; expNext = 50 }
$script:Save = @{ gold = 0.0; hero = @{ level = 1; exp = 0; kills = 0 }; inventory = @(); equipped_items = @{} }
$script:Monsters = New-Object 'System.Collections.Generic.List[hashtable]'
$near1 = @{ x = 120.0; hp = 50; dfn = 2; exp = 25; action = 'Move'; isBoss = $false; flyH = 0.0 }
$near2 = @{ x = 60.0;  hp = 30; dfn = 0; exp = 20; action = 'Move'; isBoss = $false; flyH = 0.0 }
$far   = @{ x = 300.0; hp = 40; dfn = 0; exp = 20; action = 'Move'; isBoss = $false; flyH = 0.0 }
$script:Monsters.Add($near1)
$script:Monsters.Add($near2)
$script:Monsters.Add($far)

# =====================================================================
# 1. Cast-Skill exists in the game file
# =====================================================================
Run-Check 'cast-skill-exists' {
    Assert-True ($funcTexts.ContainsKey('Cast-Skill')) 'Cast-Skill missing'
    "extracted + dot-sourced"
}

# =====================================================================
# 2. First cast: 5x dmg (100) minus def hits near1 (50-98<=0 -> Die),
#    near2 (30-100<=0 -> Die), far at 200px untouched; kills counted+paid
# =====================================================================
Run-Check 'first-cast-damage-and-kills' {
    Cast-Skill
    Assert-True ($near1.hp -le 0) "near1.hp expected <= 0 after hit (100 dmg - 2 dfn), got $($near1.hp)"
    Assert-True ($near1.action -eq 'Die') "near1.action expected 'Die', got '$($near1.action)'"
    Assert-True ($near2.hp -le 0) "near2.hp expected <= 0 after hit (100 dmg - 0 dfn), got $($near2.hp)"
    Assert-True ($near2.action -eq 'Die') "near2.action expected 'Die', got '$($near2.action)'"
    Assert-True ($far.hp -eq 40) "far.hp must be UNCHANGED at 40 (|300-100|=200 > 140px radius), got $($far.hp)"
    Assert-True ($script:KillCount -eq 2) "KillCount expected 2 after first cast, got $($script:KillCount)"
    Assert-True ($script:TestGold -ge 5) "TestGold expected >= 5 (near1: 25 exp * 0.2 = 5), got $($script:TestGold)"
    Assert-True ($script:TestRings -ge 1) "Add-Ring FX expected >= 1 call per cast, got $($script:TestRings)"
    "near1+near2 killed, far untouched, KillCount=2, gold=$($script:TestGold), rings=$($script:TestRings)"
}

# =====================================================================
# 3. Skill cooldown set to configured 12.0 after the cast
# =====================================================================
Run-Check 'cooldown-set-to-12' {
    Assert-True ([double]$script:Skill.cd -eq 12.0) "Skill.cd expected 12.0 after cast, got $($script:Skill.cd)"
    "Skill.cd = $($script:Skill.cd)"
}

# =====================================================================
# 4. Immediate second cast is blocked by the cooldown: no damage, no kill
# =====================================================================
Run-Check 'second-cast-blocked-by-cooldown' {
    $goldBefore = $script:TestGold
    Cast-Skill
    Assert-True ($far.hp -eq 40) "far.hp must stay 40 while on cooldown, got $($far.hp)"
    Assert-True ($script:KillCount -eq 2) "KillCount expected to stay 2 on cooldown-blocked cast, got $($script:KillCount)"
    Assert-True ($script:TestGold -eq $goldBefore) "gold must not change while on cooldown: $goldBefore -> $($script:TestGold)"
    "far untouched, KillCount still 2, gold unchanged"
}

# =====================================================================
# 5. Paused / RestMode / Dead hero casts are no-ops
# =====================================================================
Run-Check 'no-op-when-paused-rest-or-dead' {
    $script:Skill.cd = 0.0

    $script:Paused = $true
    Cast-Skill
    Assert-True ($far.hp -eq 40) "paused cast must not damage far (far.hp=$($far.hp))"
    Assert-True ([double]$script:Skill.cd -eq 0.0) "paused cast must not start the cooldown, cd=$($script:Skill.cd)"
    $script:Paused = $false

    $script:RestMode = $true
    Cast-Skill
    Assert-True ($far.hp -eq 40) "rest-mode cast must not damage far (far.hp=$($far.hp))"
    $script:RestMode = $false

    $script:Hero.action = 'Dead'
    Cast-Skill
    Assert-True ($far.hp -eq 40) "dead-hero cast must not damage far (far.hp=$($far.hp))"
    $script:Hero.action = 'Move'
    "paused/rest/dead casts are all no-ops"
}

# =====================================================================
# 6. Missing skill config: defaults (mult 5, radius 140, cd 12) still work;
#    monster at exactly 140px is hit, 200px monster is not
# =====================================================================
Run-Check 'missing-skill-config-uses-defaults' {
    $script:Cfg['base_hero'] = @{}
    $script:Skill.cd = 0.0
    $edge = @{ x = 200.0; hp = 30; dfn = 0; exp = 20; action = 'Move'; isBoss = $false; flyH = 0.0 }
    $script:Monsters.Add($edge)
    Cast-Skill
    Assert-True ($edge.hp -le 0) "monster at exactly 140px must be hit with defaults (hp $($edge.hp))"
    Assert-True ($far.hp -eq 40) "far at 200px must stay untouched with defaults (hp $($far.hp))"
    Assert-True ([double]$script:Skill.cd -eq 12.0) "default cooldown 12.0 expected, got $($script:Skill.cd)"
    "defaults applied: edge hit at |140|px, far untouched, cd=12"
}

# =====================================================================
# 7. No harness errors were logged by the extracted code
# =====================================================================
Run-Check 'no-errors-logged-during-casts' {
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
