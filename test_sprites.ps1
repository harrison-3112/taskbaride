# test_sprites.ps1 - STANDALONE TDD harness for the 7 sprite-pipeline functions.
# Never runs the game: it parses taskbar_game.ps1, extracts only the functions it needs,
# dot-sources them, and asserts the contracts from Task 1.5.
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

Add-Type -AssemblyName System.Drawing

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

# The 7 functions under test + their dependency chain (Import-SpriteFrames ->
# Get-EntityAssetDirectory/Get-SpriteAssetLoadPlan/Get-SpriteFramePivotX/
# Get-StandardSpriteCanvasSize/Import-SingleFrameImage -> Set-SpriteTransparency/
# New-NormalizedSpriteFrame; Pair-Bitmap -> Flip-Bitmap; Get-VisibleBounds is standalone).
# New-SparkFrames/Resize-Nearest are intentionally NOT extracted: no assertion below needs
# them and they pull in New-FastSpriteBitmap/$script:CommonPal.
$wanted = @(
    'Set-SpriteTransparency', 'New-NormalizedSpriteFrame', 'Get-StandardSpriteCanvasSize',
    'Get-EntityAssetDirectory', 'Get-SpriteAssetLoadPlan', 'Get-SpriteFramePivotX',
    'Get-SpriteFrameLayout',
    'Import-SpriteFrames', 'Import-SingleFrameImage', 'Pair-Bitmap', 'Flip-Bitmap', 'Get-VisibleBounds'
)
$missingDefs = @()
foreach ($name in $wanted) {
    if ($funcTexts.ContainsKey($name)) { Invoke-Expression $funcTexts[$name] }
    else { $missingDefs += $name }
}

# Harness stubs / context expected by the extracted code.
function Write-ErrLog { param($e) $script:TestErrs += $e }
$script:Root = $PSScriptRoot
$script:TestErrs = @()
$assetsRoot = Join-Path $PSScriptRoot 'assets'
$tmpDir = Join-Path ([IO.Path]::GetTempPath()) ('taskbar_test_sprites_' + [guid]::NewGuid().ToString('N'))

# =====================================================================
# 1. Get-StandardSpriteCanvasSize returns 32
# =====================================================================
Run-Check 'canvas-size-returns-32' {
    $v = Get-StandardSpriteCanvasSize
    Assert-True ($v -is [int]) "expected [int], got '$($v.GetType().FullName)'"
    Assert-True ($v -eq 32) "expected 32, got $v"
    "returns [int] $v"
}

# =====================================================================
# 2. Get-EntityAssetDirectory mapping + id validation
# =====================================================================
Run-Check 'entity-asset-directory' {
    $d = Get-EntityAssetDirectory -assetsRoot $assetsRoot -assetKind 'hero' -id 'gunner'
    Assert-True ($null -ne $d) "hero/gunner returned null, expected an existing dir"
    Assert-True (Test-Path -LiteralPath $d -PathType Container) "hero/gunner -> '$d' is not an existing container"
    Assert-True ($d.EndsWith('assets\hero\gunner')) "hero/gunner -> unexpected path '$d'"

    $d2 = Get-EntityAssetDirectory -assetsRoot $assetsRoot -assetKind 'creep' -id 'nonexistent_id'
    Assert-True ($null -eq $d2) "creep/nonexistent_id -> '$d2', expected null"

    $d3 = Get-EntityAssetDirectory -assetsRoot $assetsRoot -assetKind 'hero' -id 'foo\bar'
    Assert-True ($null -eq $d3) "id 'foo\bar' -> '$d3', expected null"

    $d4 = Get-EntityAssetDirectory -assetsRoot $assetsRoot -assetKind 'hero' -id 'foo/bar'
    Assert-True ($null -eq $d4) "id 'foo/bar' -> '$d4', expected null"

    $d5 = Get-EntityAssetDirectory -assetsRoot $assetsRoot -assetKind 'hero' -id 'foo..bar'
    Assert-True ($null -eq $d5) "id 'foo..bar' -> '$d5', expected null"

    $d6 = Get-EntityAssetDirectory -assetsRoot $assetsRoot -assetKind 'auto' -id 'goat_reaper'
    Assert-True ($null -ne $d6) "auto/goat_reaper returned null, expected resolution via boss"
    Assert-True ($d6.EndsWith('assets\boss\goat_reaper')) "auto/goat_reaper -> unexpected path '$d6' (expected boss)"
    "hero\gunner ok; auto\goat_reaper -> boss ok"
}

# =====================================================================
# 3. Get-SpriteAssetLoadPlan
# =====================================================================
Run-Check 'load-plan-gunner-range' {
    $dir = Join-Path $assetsRoot 'hero\gunner'
    $plan = Get-SpriteAssetLoadPlan -directory $dir -attackType 'range'
    Assert-True ($plan -is [PSCustomObject]) "plan is not a PSCustomObject"
    Assert-True ($plan.IsUsable -eq $true) "IsUsable expected True, got '$($plan.IsUsable)'"
    Assert-True (@($plan.Files).Count -eq 20) "Files.Count expected 20, got $(@($plan.Files).Count)"
    Assert-True ($plan.Files[0] -is [IO.FileInfo]) "Files[0] is not a FileInfo"
    Assert-True ($plan.Files[0].Name -ieq '01.png') "Files[0].Name '$($plan.Files[0].Name)' != 01.png"
    Assert-True ($plan.Files[19].Name -ieq '20.png') "Files[19].Name '$($plan.Files[19].Name)' != 20.png"
    Assert-True ($plan.Manifest.ExpectedCount -eq 20) "ExpectedCount expected 20, got $($plan.Manifest.ExpectedCount)"
    Assert-True ($plan.Manifest.FoundCount -eq 20) "FoundCount expected 20, got $($plan.Manifest.FoundCount)"
    Assert-True (@($plan.Manifest.Missing).Count -eq 0) "Missing expected empty, got: $(@($plan.Manifest.Missing) -join ',')"
    Assert-True (@($plan.Manifest.Extra).Count -eq 0) "Extra expected empty, got: $(@($plan.Manifest.Extra) -join ',')"
    "range: 20/20 files, usable"
}

Run-Check 'load-plan-frost-skeleton-melee' {
    $dir = Join-Path $assetsRoot 'creep\frost_skeleton'
    $plan = Get-SpriteAssetLoadPlan -directory $dir -attackType 'melee'
    Assert-True ($plan.IsUsable -eq $true) "IsUsable expected True, got '$($plan.IsUsable)'"
    Assert-True (@($plan.Files).Count -eq 16) "Files.Count expected 16, got $(@($plan.Files).Count)"
    Assert-True ($plan.Manifest.ExpectedCount -eq 16) "ExpectedCount expected 16, got $($plan.Manifest.ExpectedCount)"
    Assert-True (@($plan.Manifest.Missing).Count -eq 0) "Missing expected empty"
    "melee: 16/16 files, usable"
}

Run-Check 'load-plan-gunner-melee-extras-informational' {
    $dir = Join-Path $assetsRoot 'hero\gunner'
    $plan = Get-SpriteAssetLoadPlan -directory $dir -attackType 'melee'
    Assert-True ($plan.IsUsable -eq $true) "IsUsable expected True (extras must not fail), got '$($plan.IsUsable)'"
    Assert-True (@($plan.Files).Count -eq 16) "Files.Count expected 16, got $(@($plan.Files).Count)"
    Assert-True ($plan.Manifest.ExpectedCount -eq 16) "ExpectedCount expected 16, got $($plan.Manifest.ExpectedCount)"
    $extra = @($plan.Manifest.Extra)
    Assert-True ($extra.Count -eq 4) "Extra expected 4 entries (17-20.png), got $($extra.Count): $($extra -join ',')"
    Assert-True ($extra[0] -ieq '17.png' -and $extra[3] -ieq '20.png') "Extra not sorted as expected: $($extra -join ',')"
    "melee on 20-frame sheet: usable, Extra=17..20.png"
}

Run-Check 'load-plan-missing-directory' {
    $plan = Get-SpriteAssetLoadPlan -directory (Join-Path $assetsRoot 'nope\nothing') -attackType 'melee'
    Assert-True ($plan.IsUsable -eq $false) "IsUsable expected False for missing dir"
    Assert-True (@($plan.Files).Count -eq 0) "Files expected empty"
    Assert-True ($plan.Manifest.ExpectedCount -eq 16) "ExpectedCount expected 16"
    Assert-True (@($plan.Manifest.Missing).Count -eq 16) "Missing expected all 16 names, got $(@($plan.Manifest.Missing).Count)"
    "missing dir: unusable, all 16 expected frames in Missing"
}

# =====================================================================
# 4. Get-SpriteFrameLayout
# =====================================================================
Run-Check 'layout-range' {
    $l = Get-SpriteFrameLayout 'range'
    Assert-True ($l -is [hashtable]) "layout is not a hashtable"
    Assert-True ($l.TotalCount -eq 20) "TotalCount expected 20, got $($l.TotalCount)"
    Assert-True (@($l.Projectile).Count -eq 4) "Projectile.Count expected 4, got $(@($l.Projectile).Count)"
    Assert-True (@($l.Idle).Count -eq 2) "Idle.Count expected 2, got $(@($l.Idle).Count)"
    Assert-True (@($l.Run).Count -eq 7) "Run.Count expected 7, got $(@($l.Run).Count)"
    Assert-True (@($l.Atk).Count -eq 4) "Atk.Count expected 4, got $(@($l.Atk).Count)"
    Assert-True ($l.Hurt -eq 13) "Hurt expected 13, got $($l.Hurt)"
    Assert-True (@($l.Dead).Count -eq 2) "Dead.Count expected 2, got $(@($l.Dead).Count)"
    Assert-True (@($l.Impact).Count -eq 0) "Impact expected empty, got $(@($l.Impact).Count)"
    "range: TotalCount=20, Projectile=4, Idle=2, Run=7, Atk=4, Hurt=13, Dead=2"
}

Run-Check 'layout-melee' {
    $l = Get-SpriteFrameLayout 'melee'
    Assert-True ($l.TotalCount -eq 16) "TotalCount expected 16, got $($l.TotalCount)"
    Assert-True (@($l.Projectile).Count -eq 0) "Projectile expected empty"
    Assert-True (@($l.Idle).Count -eq 2) "Idle.Count expected 2"
    Assert-True (@($l.Run).Count -eq 7) "Run.Count expected 7"
    Assert-True (@($l.Atk).Count -eq 4) "Atk.Count expected 4"
    Assert-True ($l.Hurt -eq 13) "Hurt expected 13"
    Assert-True (@($l.Dead).Count -eq 2) "Dead.Count expected 2"
    "melee: TotalCount=16, Projectile=0"
}

Run-Check 'layout-unknown-kind-falls-back-to-melee' {
    $l = Get-SpriteFrameLayout 'x'
    Assert-True ($l.TotalCount -eq 16) "unknown kind expected melee TotalCount 16, got $($l.TotalCount)"
    "unknown kind 'x': TotalCount=16"
}

# =====================================================================
# 5. Import-SpriteFrames gunner (hero, range) -> 20 bitmaps 32x32, non-empty
# =====================================================================
Run-Check 'import-gunner-range-20-frames' {
    $frames = $null
    try {
        $frames = Import-SpriteFrames -name 'gunner' -scale 1.0 -assetKind 'hero' -attackType 'range'
        Assert-True ($null -ne $frames) "Import-SpriteFrames returned null"
        $arr = @($frames)
        Assert-True ($arr.Count -eq 20) "expected 20 frames, got $($arr.Count)"
        $opaqueTotal = 0
        for ($i = 0; $i -lt $arr.Count; $i++) {
            $b = $arr[$i]
            Assert-True ($null -ne $b -and $b -is [Drawing.Bitmap]) "frame $i is not a Bitmap"
            Assert-True ($b.Width -eq 32 -and $b.Height -eq 32) "frame $i is $($b.Width)x$($b.Height), expected 32x32"
            $opaque = 0
            for ($y = 0; $y -lt 32; $y += 4) {
                for ($x = 0; $x -lt 32; $x += 4) {
                    if ($b.GetPixel($x, $y).A -gt 0) { $opaque++ }
                }
            }
            Assert-True ($opaque -gt 0) "frame $i has no opaque pixels on the coarse 4px grid"
            $opaqueTotal += $opaque
        }
        Assert-True ($script:TestErrs.Count -eq 0) "Write-ErrLog captured $($script:TestErrs.Count) error(s): $($script:TestErrs[0])"
        "20 frames 32x32, opaque coarse-grid pixels total=$opaqueTotal"
    } finally {
        if ($null -ne $frames) { foreach ($b in @($frames)) { if ($null -ne $b) { $b.Dispose() } } }
    }
}

# =====================================================================
# 6. Import-SpriteFrames frost_skeleton (creep, melee) -> 16 bitmaps 32x32
# =====================================================================
Run-Check 'import-frost-skeleton-melee-16-frames' {
    $frames = $null
    try {
        $frames = Import-SpriteFrames -name 'frost_skeleton' -scale 1.0 -assetKind 'creep' -attackType 'melee'
        Assert-True ($null -ne $frames) "Import-SpriteFrames returned null"
        $arr = @($frames)
        Assert-True ($arr.Count -eq 16) "expected 16 frames, got $($arr.Count)"
        for ($i = 0; $i -lt $arr.Count; $i++) {
            $b = $arr[$i]
            Assert-True ($null -ne $b -and $b -is [Drawing.Bitmap]) "frame $i is not a Bitmap"
            Assert-True ($b.Width -eq 32 -and $b.Height -eq 32) "frame $i is $($b.Width)x$($b.Height), expected 32x32"
        }
        Assert-True ($script:TestErrs.Count -eq 0) "Write-ErrLog captured $($script:TestErrs.Count) error(s)"
        "16 frames 32x32"
    } finally {
        if ($null -ne $frames) { foreach ($b in @($frames)) { if ($null -ne $b) { $b.Dispose() } } }
    }
}

# =====================================================================
# 7. New-NormalizedSpriteFrame on synthetic 64x48 (red square on magenta)
# =====================================================================
Run-Check 'normalize-synthetic-non-square' {
    $src = $null
    $out = $null
    try {
        New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
        $path = Join-Path $tmpDir 'synthetic_64x48.png'

        $src = New-Object Drawing.Bitmap 64, 48
        $g = [Drawing.Graphics]::FromImage($src)
        $magenta = [Drawing.Color]::FromArgb(255, 255, 0, 255)
        $red = [Drawing.Color]::FromArgb(255, 255, 0, 0)
        $g.Clear($magenta)
        $g.FillRectangle((New-Object Drawing.SolidBrush $red), 22, 14, 20, 20)
        $g.Dispose()
        $src.Save($path, [Drawing.Imaging.ImageFormat]::Png)
        $src.Dispose()
        $src = $null

        $pivot = Get-SpriteFramePivotX -file $path
        Assert-True ([math]::Abs($pivot - 32.0) -lt 0.001) "pivot expected 32.0 (red square 22..41 centered), got $pivot"

        $out = New-NormalizedSpriteFrame -file $path -canvasSize 32 -anchorBottom $true -pivotX $pivot
        Assert-True ($null -ne $out) "New-NormalizedSpriteFrame returned null"
        Assert-True ($out.Width -eq 32 -and $out.Height -eq 32) "output is $($out.Width)x$($out.Height), expected 32x32"
        Assert-True ($out.PixelFormat -eq [Drawing.Imaging.PixelFormat]::Format32bppArgb) "pixel format $($out.PixelFormat) != Format32bppArgb"

        $c0 = $out.GetPixel(0, 0)
        Assert-True ($c0.A -eq 0) "corner (0,0) alpha $($c0.A) expected 0 (magenta keyed out)"
        $c1 = $out.GetPixel(31, 31)
        Assert-True ($c1.A -eq 0) "corner (31,31) alpha $($c1.A) expected 0 (magenta keyed out)"

        # Red square scaled 0.5 -> dest x 11..20, y 15..24 (bottom-anchored drawY=8).
        # Interior patch x 12..19, y 16..23 must be opaque red.
        for ($y = 16; $y -le 23; $y++) {
            for ($x = 12; $x -le 19; $x++) {
                $px = $out.GetPixel($x, $y)
                Assert-True ($px.A -eq 255) "pixel ($x,$y) alpha $($px.A) expected 255 (red square)"
                Assert-True ($px.R -gt 180 -and $px.G -lt 80 -and $px.B -lt 80) "pixel ($x,$y) not red: R=$($px.R) G=$($px.G) B=$($px.B)"
            }
        }
        "32x32 output, magenta keyed transparent, red square opaque at expected coords"
    } finally {
        if ($null -ne $out) { $out.Dispose() }
        if ($null -ne $src) { $src.Dispose() }
        if (Test-Path -LiteralPath $tmpDir) { Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

# =====================================================================
# 8. Set-SpriteTransparency mutates in place
# =====================================================================
Run-Check 'set-sprite-transparency-in-place' {
    $b = $null
    try {
        $b = New-Object Drawing.Bitmap 8, 8
        $g = [Drawing.Graphics]::FromImage($b)
        $g.Clear([Drawing.Color]::FromArgb(255, 120, 120, 120))
        $g.Dispose()
        $b.SetPixel(0, 0, [Drawing.Color]::FromArgb(255, 255, 0, 255))   # magenta -> must key out
        $b.SetPixel(1, 1, [Drawing.Color]::FromArgb(30, 120, 120, 120))  # low alpha -> must key out

        Set-SpriteTransparency $b

        $p0 = $b.GetPixel(0, 0)
        Assert-True ($p0.A -eq 0) "magenta pixel (0,0) alpha $($p0.A) expected 0"
        $p1 = $b.GetPixel(1, 1)
        Assert-True ($p1.A -eq 0) "alpha-30 pixel (1,1) alpha $($p1.A) expected 0"
        $p2 = $b.GetPixel(3, 3)
        Assert-True ($p2.A -eq 255 -and $p2.R -eq 120 -and $p2.G -eq 120 -and $p2.B -eq 120) "normal pixel (3,3) changed: A=$($p2.A) R=$($p2.R)"
        "in-place: magenta + alpha-30 keyed out, gray pixels untouched"
    } finally {
        if ($null -ne $b) { $b.Dispose() }
    }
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
