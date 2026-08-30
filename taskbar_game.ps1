$ErrorActionPreference = 'Stop'
$script:Root = if ($PSScriptRoot) { $PSScriptRoot } elseif ($MyInvocation.MyCommand.Path) { Split-Path -Parent $MyInvocation.MyCommand.Path } else { (Get-Location).Path }
$script:DataRoot = [IO.Path]::GetFullPath($script:Root)
Set-Location -LiteralPath $script:DataRoot
$script:CfgPath = Join-Path $script:DataRoot 'config.json'
$script:LogPath = Join-Path $script:DataRoot 'error.log'
$script:SavePath = Join-Path $script:DataRoot 'save.json'
$script:SaveDirty = $false
. (Join-Path $script:Root 'sprite_frame_layout.ps1')

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
$winFormsReferences = @('System.Windows.Forms')
try {
    Add-Type -AssemblyName System.Windows.Forms.Primitives -ErrorAction Stop
    $winFormsReferences += 'System.Windows.Forms.Primitives'
} catch {}

if (-not ('Native' -as [type])) {
Add-Type -ReferencedAssemblies $winFormsReferences -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public class Native {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L; public int T; public int R; public int B; }
    [StructLayout(LayoutKind.Sequential)] public struct APPBARDATA {
        public int cbSize; public IntPtr hWnd; public uint uCallbackMessage; public uint uEdge;
        public RECT rc; public IntPtr lParam;
    }
    [DllImport("shell32.dll")] public static extern IntPtr SHAppBarMessage(uint dwMessage, ref APPBARDATA data);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll", EntryPoint="GetWindowLongPtr")] public static extern IntPtr GetWindowLongPtr64(IntPtr hWnd, int nIndex);
    [DllImport("user32.dll", EntryPoint="SetWindowLongPtr")] public static extern IntPtr SetWindowLongPtr64(IntPtr hWnd, int nIndex, IntPtr dwNewLong);
    [DllImport("user32.dll", EntryPoint="GetWindowLong")] public static extern int GetWindowLong32(IntPtr hWnd, int nIndex);
    [DllImport("user32.dll", EntryPoint="SetWindowLong")] public static extern int SetWindowLong32(IntPtr hWnd, int nIndex, int dwNewLong);
    [DllImport("user32.dll", SetLastError=true)] public static extern IntPtr FindWindow(string lpClassName, string lpWindowName);
    public static IntPtr GetExStyle(IntPtr h) { return IntPtr.Size == 8 ? GetWindowLongPtr64(h, -20) : (IntPtr)GetWindowLong32(h, -20); }
    public static void SetExStyle(IntPtr h, IntPtr v) { if (IntPtr.Size == 8) { SetWindowLongPtr64(h, -20, v); } else { SetWindowLong32(h, -20, v.ToInt32()); } }
    public static void SetOwner(IntPtr h, IntPtr owner) { if (IntPtr.Size == 8) { SetWindowLongPtr64(h, -8, owner); } else { SetWindowLong32(h, -8, owner.ToInt32()); } }
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int X, int Y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
    [DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
    [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
    [DllImport("gdi32.dll")] public static extern int GetDeviceCaps(IntPtr hdc, int nIndex);
}

public class HotkeyFilter : IMessageFilter {
    public const int WM_HOTKEY = 0x0312;
    public Action OnExit;
    public Action OnPause;
    public Action OnRest;
    public Action OnSkill;
    public bool PreFilterMessage(ref Message m) {
        if (m.Msg == WM_HOTKEY) {
            int id = m.WParam.ToInt32();
            if (id == 1 && OnExit != null) { OnExit(); return true; }
            if (id == 2 && OnPause != null) { OnPause(); return true; }
            if (id == 3 && OnRest != null) { OnRest(); return true; }
            if (id == 4 && OnSkill != null) { OnSkill(); return true; }
        }
        return false;
    }
}
'@
}

if (-not ('BitmapTools' -as [type])) {
$bitmapReferences = @('System.Drawing')
try {
    Add-Type -AssemblyName System.Drawing.Common -ErrorAction Stop
    $bitmapReferences += 'System.Drawing.Common'
} catch {}
try {
    Add-Type -AssemblyName System.Drawing.Primitives -ErrorAction Stop
    $bitmapReferences += 'System.Drawing.Primitives'
} catch {}
Add-Type -ReferencedAssemblies $bitmapReferences -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;

public static class BitmapTools {
    private static bool IsTransparent(byte r, byte g, byte b, byte a) {
        return a < 60 || (r > 150 && g < 100 && b > 150) || (g > 160 && r < 110 && b < 110);
    }

    private static IntPtr RowPointer(BitmapData data, int y, int height) {
        int stride = data.Stride;
        int offset = stride >= 0 ? y * stride : (height - 1 - y) * -stride;
        return IntPtr.Add(data.Scan0, offset);
    }

    public static void NormalizePixels(Bitmap bitmap) {
        Rectangle area = new Rectangle(0, 0, bitmap.Width, bitmap.Height);
        BitmapData data = bitmap.LockBits(area, ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
        byte[] row = new byte[bitmap.Width * 4];
        try {
            for (int y = 0; y < bitmap.Height; y++) {
                IntPtr ptr = RowPointer(data, y, bitmap.Height);
                Marshal.Copy(ptr, row, 0, row.Length);
                for (int x = 0; x < bitmap.Width; x++) {
                    int i = x * 4;
                    byte b = row[i];
                    byte g = row[i + 1];
                    byte r = row[i + 2];
                    byte a = row[i + 3];
                    row[i + 3] = IsTransparent(r, g, b, a) ? (byte)0 : a;
                }
                Marshal.Copy(row, 0, ptr, row.Length);
            }
        } finally {
            bitmap.UnlockBits(data);
        }
    }

    public static Rectangle GetVisibleBounds(Bitmap bitmap) {
        Rectangle area = new Rectangle(0, 0, bitmap.Width, bitmap.Height);
        BitmapData data = bitmap.LockBits(area, ImageLockMode.ReadOnly, PixelFormat.Format32bppArgb);
        byte[] row = new byte[bitmap.Width * 4];
        int minX = bitmap.Width;
        int minY = bitmap.Height;
        int maxX = -1;
        int maxY = -1;
        try {
            for (int y = 0; y < bitmap.Height; y++) {
                IntPtr ptr = RowPointer(data, y, bitmap.Height);
                Marshal.Copy(ptr, row, 0, row.Length);
                for (int x = 0; x < bitmap.Width; x++) {
                    int i = x * 4;
                    if (!IsTransparent(row[i + 2], row[i + 1], row[i], row[i + 3])) {
                        if (x < minX) minX = x;
                        if (x > maxX) maxX = x;
                        if (y < minY) minY = y;
                        if (y > maxY) maxY = y;
                    }
                }
            }
        } finally {
            bitmap.UnlockBits(data);
        }
        if (maxX < minX || maxY < minY) {
            return new Rectangle(0, 0, bitmap.Width, bitmap.Height);
        }
        return new Rectangle(minX, minY, maxX - minX + 1, maxY - minY + 1);
    }
}
'@
}

function Write-ErrLog([object]$err) {
    try {
        $message = if ($err -is [System.Management.Automation.ErrorRecord]) {
            $err.Exception.Message
        } elseif ($err -is [System.Exception]) {
            $err.Message
        } else {
            [string]$err
        }
        $stack = if ($null -ne $err.PSObject.Properties['ScriptStackTrace']) { $err.ScriptStackTrace } else { '' }
        $msg = "[{0}] {1}`r`n{2}`r`n`r`n" -f (Get-Date -Format s), $message, $stack
        [IO.File]::AppendAllText($script:LogPath, $msg, [Text.Encoding]::UTF8)
    } catch {}
}

function Reset-ErrLog {
    try {
        [IO.File]::WriteAllText($script:LogPath, "# log`r`n", [Text.Encoding]::UTF8)
    } catch {}
}

function ConvertTo-HashtableDeep($obj) {
    if ($null -eq $obj) { return $null }
    if ($obj -is [string] -or $obj -is [ValueType]) { return $obj }
    if ($obj -is [System.Collections.IDictionary]) {
        $h = @{}
        foreach ($k in $obj.Keys) { $h[$k] = ConvertTo-HashtableDeep $obj[$k] }
        return $h
    }
    if ($obj -is [System.Collections.IEnumerable]) { return @(foreach ($e in $obj) { ConvertTo-HashtableDeep $e }) }
    $h = @{}
    foreach ($p in $obj.PSObject.Properties) { $h[$p.Name] = ConvertTo-HashtableDeep $p.Value }
    return $h
}

function Load-Config {
    $raw = Get-Content -LiteralPath $script:CfgPath -Raw -Encoding UTF8
    return ConvertTo-HashtableDeep ($raw | ConvertFrom-Json)
}

function ConvertTo-EntityArray([object]$value) {
    if ($null -eq $value) { return @() }
    if ($value -is [System.Collections.IDictionary]) {
        $out = @()
        foreach ($key in $value.Keys) {
            $raw = $value[$key]
            if ($raw -is [System.Collections.IDictionary]) {
                if (-not $raw.ContainsKey('id')) { $raw['id'] = [string]$key }
                $out += ,$raw
            }
        }
        return @($out)
    }
    if ($value -is [System.Collections.IEnumerable] -and -not ($value -is [string])) {
        return @($value)
    }
    return @($value)
}

function Get-IsEliteEntity([object]$entity) {
    if ($null -eq $entity -or $entity -isnot [System.Collections.IDictionary]) { return $false }
    if ($entity.ContainsKey('is_elite')) {
        $flag = $entity['is_elite']
        if (($flag -is [bool] -and $flag) -or ($flag -is [string] -and [string]$flag -match '^(?i:true|1|yes)$')) {
            return $true
        }
        if (($flag -is [byte] -or $flag -is [int16] -or $flag -is [int32] -or $flag -is [int64] -or
             $flag -is [single] -or $flag -is [double] -or $flag -is [decimal]) -and [double]$flag -ne 0) {
            return $true
        }
    }
    foreach ($key in @('type', 'category', 'rank')) {
        if ($entity.ContainsKey($key) -and [string]$entity[$key] -match '^(?i:elite)$') { return $true }
    }
    return $false
}

function Normalize-Config([hashtable]$cfg) {
    if ($null -eq $cfg['heroes'] -or -not ($cfg['heroes'] -is [System.Collections.IDictionary])) {
        $cfg['heroes'] = @{}
    }
    foreach ($key in @('monsters', 'bosses', 'items', 'item_templates')) {
        $cfg[$key] = @(ConvertTo-EntityArray $cfg[$key])
    }
    $cfg['monsters'] = @($cfg['monsters'] | Where-Object { -not (Get-IsEliteEntity $_) })
    if ($cfg.ContainsKey('elites')) { $cfg.Remove('elites') }
    if ($null -eq $cfg['base_hero'] -or -not ($cfg['base_hero'] -is [System.Collections.IDictionary])) {
        $cfg['base_hero'] = @{}
    }
    if ($null -eq $cfg['equipped_items'] -or -not ($cfg['equipped_items'] -is [System.Collections.IDictionary])) {
        $cfg['equipped_items'] = @{ weapon = $null; armor = $null; accessory = $null; relic = $null }
    }
    if ($null -eq $cfg['inventory'] -or -not ($cfg['inventory'] -is [System.Collections.IEnumerable])) {
        $cfg['inventory'] = @()
    }
    if ($null -eq $cfg['loot_system'] -or -not ($cfg['loot_system'] -is [System.Collections.IDictionary])) {
        $cfg['loot_system'] = @{ enabled = $true; creep_drop_rate = 0.12; boss_drop_rate = 1.0; auto_pickup_seconds = 4.0 }
    }
    # Auto-attraction is a fixed gameplay rule, not an editor-tunable value.
    $cfg['loot_system']['auto_pickup_seconds'] = 4.0

    $heroKeys = @($cfg['heroes'].Keys | ForEach-Object { [string]$_ })
    if ($heroKeys.Count -gt 0 -and $heroKeys -notcontains [string]$cfg['hero_choice']) {
        $cfg['hero_choice'] = $heroKeys[0]
    }
    foreach ($key in $cfg['heroes'].Keys) {
        $hero = $cfg['heroes'][$key]
        if ($hero -isnot [System.Collections.IDictionary]) { continue }
        $hero['sprite_scale'] = Get-CfgNum $hero 'sprite_scale' (Get-CfgNum $cfg['base_hero'] 'sprite_scale' 1.0)
        $heroType = [string]$hero['attack_type']
        $hero['attack_type'] = if ($heroType -eq 'range') { 'range' } else { 'melee' }
        $defaultRange = if ($hero['attack_type'] -eq 'range') { 160 } else { Get-CfgNum $cfg['base_hero'] 'attack_range' 36 }
        if ((Get-CfgNum $hero 'attack_range' 0) -le 0) { $hero['attack_range'] = $defaultRange }
        if ((Get-CfgNum $hero 'projectile_speed' 0) -le 0) {
            $hero['projectile_speed'] = Get-CfgNum $cfg['base_hero'] 'projectile_speed' 240
        }
    }
    foreach ($kind in @('monsters', 'bosses')) {
        foreach ($entity in @($cfg[$kind])) {
            if ($entity -isnot [System.Collections.IDictionary]) { continue }
            $entity['sprite_scale'] = Get-CfgNum $entity 'sprite_scale' 1.0
            $entityType = [string]$entity['attack_type']
            $entity['attack_type'] = if ($entityType -eq 'range') { 'range' } else { 'melee' }
            $defaultRange = if ($kind -eq 'bosses') { 30 } else { 15 }
            if ((Get-CfgNum $entity 'attack_range' 0) -le 0) { $entity['attack_range'] = $defaultRange }
            if ((Get-CfgNum $entity 'projectile_speed' 0) -le 0) { $entity['projectile_speed'] = 180 }
            $entity['respawn_interval'] = Get-CfgNum $entity 'respawn_interval' 180.0
        }
    }
    if ($null -eq $cfg['economy'] -or $cfg['economy'] -isnot [System.Collections.IDictionary]) {
        $cfg['economy'] = @{}
    }
    $cfg['economy']['gold_per_exp'] = Get-CfgNum $cfg['economy'] 'gold_per_exp' 0.2
    $cfg['spawn_interval_min'] = Get-CfgNum $cfg 'spawn_interval_min' 1.2
    $cfg['spawn_shrink_per_level'] = Get-CfgNum $cfg 'spawn_shrink_per_level' 0.05
    return $cfg
}

function Save-Config([hashtable]$cfg) {
    $json = $cfg | ConvertTo-Json -Depth 8
    $tmp = "$script:CfgPath.tmp"
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $script:CfgPath -Force
}

function Mark-SaveDirty { $script:SaveDirty = $true }

function Save-SaveGame([hashtable]$save) {
    $json = $save | ConvertTo-Json -Depth 8
    $tmp = "$script:SavePath.tmp"
    [IO.File]::WriteAllText($tmp, $json, (New-Object Text.UTF8Encoding($false)))
    Move-Item -LiteralPath $tmp -Destination $script:SavePath -Force
    $script:SaveDirty = $false
}

function Initialize-SaveGame {
    $save = $null
    if (Test-Path -LiteralPath $script:SavePath -PathType Leaf) {
        try {
            $raw = Get-Content -LiteralPath $script:SavePath -Raw -Encoding UTF8
            $save = ConvertTo-HashtableDeep ($raw | ConvertFrom-Json)
        } catch {
            Write-ErrLog $_
            $save = $null
        }
    }
    if ($save -isnot [System.Collections.IDictionary]) { $save = @{} }

    $migrated = $false
    if (-not $save.ContainsKey('gold')) {
        $save['gold'] = Get-CfgNum $script:Cfg 'gold' 0.0
        $migrated = $true
    }
    if (-not $save.ContainsKey('hero') -or $save['hero'] -isnot [System.Collections.IDictionary]) {
        $save['hero'] = @{ level = 1; exp = 0; kills = 0 }
        $migrated = $true
    }
    $invOk = ($save.ContainsKey('inventory') -and $save['inventory'] -is [System.Collections.IEnumerable] -and $save['inventory'] -isnot [string] -and $save['inventory'] -isnot [System.Collections.IDictionary])
    if (-not $invOk) {
        $inv = $script:Cfg['inventory']
        if ($inv -is [System.Collections.IEnumerable] -and $inv -isnot [string] -and $inv -isnot [System.Collections.IDictionary]) {
            $save['inventory'] = @($inv)
        } else {
            $save['inventory'] = @()
        }
        $migrated = $true
    }
    if (-not $save.ContainsKey('equipped_items') -or $save['equipped_items'] -isnot [System.Collections.IDictionary]) {
        $eq = $script:Cfg['equipped_items']
        if ($eq -is [System.Collections.IDictionary]) { $save['equipped_items'] = $eq }
        else { $save['equipped_items'] = @{ weapon = $null; armor = $null; accessory = $null; relic = $null } }
        $migrated = $true
    }
    foreach ($slot in @('weapon','armor','accessory','relic')) {
        if (-not $save['equipped_items'].ContainsKey($slot)) { $save['equipped_items'][$slot] = $null }
    }

    if ($migrated) {
        Save-SaveGame $save
        foreach ($key in @('gold','inventory','equipped_items')) {
            if ($script:Cfg.ContainsKey($key)) { $script:Cfg.Remove($key) }
        }
        Save-Config $script:Cfg
    }
    return $save
}

function Flush-SaveGame {
    if (-not $script:SaveDirty) { return }
    $script:Save['hero'] = @{
        level = [int]$script:Hero.level
        exp   = [int]$script:Hero.exp
        kills = [int]$script:KillCount
    }
    Save-SaveGame $script:Save
}

function Add-Gold([double]$amount) {
    $script:Save['gold'] = [math]::Max(0.0, [double]$script:Save['gold'] + $amount)
    Mark-SaveDirty
}

function Pal([int]$r, [int]$g, [int]$b) { [Drawing.Color]::FromArgb($r, $g, $b) }

$script:CommonPal = @{
    'o' = (Pal 26 29 36);   's' = (Pal 232 184 138); 'v' = (Pal 14 16 22)
    'w' = (Pal 228 235 244);'g' = (Pal 112 76 48)
    'b' = (Pal 92 72 52);   'y' = (Pal 218 170 56);  'k' = (Pal 22 22 22)
    'J' = (Pal 106 222 98); 'D' = (Pal 56 148 64)
    'P' = (Pal 148 118 210);'Q' = (Pal 94 66 150);   'e' = (Pal 255 84 84)
    'C' = (Pal 122 232 255);'z' = (Pal 44 92 205)
    'l' = (Pal 255 222 84); 'f' = (Pal 255 142 42);  'u' = (Pal 178 58 30)
    'X' = (Pal 255 255 255)
}
$script:HeroPalettes = @{
    steel   = @{ 'h'=(Pal 170 184 200); 'm'=(Pal 122 136 154); 'a'=(Pal 140 154 172); 'n'=(Pal 98 110 126); 'r'=(Pal 214 74 74) }
    violet  = @{ 'h'=(Pal 158 122 212); 'm'=(Pal 114 84 166);  'a'=(Pal 152 110 216); 'n'=(Pal 106 74 160); 'r'=(Pal 234 202 98) }
    crimson = @{ 'h'=(Pal 198 94 94);   'm'=(Pal 146 62 62);   'a'=(Pal 194 90 90);   'n'=(Pal 138 56 56);  'r'=(Pal 234 218 178) }
}

$script:HeroBase = @(
'................'
'.......rr.......'
'......rrr.......'
'.....ooooo......'
'....ohmmmho.....'
'....ohmmmho.....'
'....ovvvvvo.....'
'....ossssso.....'
'..oaaaaaaaao....'
'.oaaaarraaaao...'
'.oaarraarraao...'
'..oaaaaaaaaog...'
'...onnnnnno.y...'
'....obbbbo..w...'
'....ob..bo..w...'
'...obb..bbo.w...'
)

$script:PlumeVars = @(
    @{ 1 = '.......rr.......'; 2 = '......rrr.......' },
    @{ 1 = '......rr........'; 2 = '......rrr.......' },
    @{ 1 = '.......rr.......'; 2 = '......rrr.......' },
    @{ 1 = '........rr......'; 2 = '......rrr.......' }
)

$script:LegStand = @{
    13 = '....obbbbo......'
    14 = '....ob..bo......'
    15 = '...obb..bbo.....'
}
$script:LegPoses = @(
    @{ 13 = '....obbbbo......'; 14 = '...ob...bbo.....'; 15 = '..obb....bbo....' },
    @{ 13 = '....obbbbo......'; 14 = '.....ob.bo......'; 15 = '....obb.bbo.....' },
    @{ 13 = '....obbbbo......'; 14 = '....ob...bo.....'; 15 = '...obbo..bbo....' }
)
$script:RunSeq = @(0, 1, 2, 1, 0, 1)

$script:AtkOverrides = @(
    @{ 8 = '..oaaaaaaaao....'; 9 = '.oaaaarraaaagw..'; 10 = '.oaarraarraao...'; 11 = '..oaaaaaaaaoo...' },
    @{ 8 = '..oaaaaaaaao....'; 9 = '.oaaaarraaaagwww'; 10 = '.oaarraarraao...'; 11 = '..oaaaaaaaaoo...' },
    @{ 8 = '..oaaaaaaaao....'; 9 = '.oaaaarraaaao...'; 10 = '.oaarraarraaogww'; 11 = '..oaaaaaaaaoo...' },
    @{}
)

$script:HeroLying = @(
'................'
'................'
'................'
'................'
'................'
'................'
'................'
'................'
'................'
'................'
'................'
'..........oooo..'
'.ooo.....ohhho..'
'oaaaooossohhvho.'
'oaaaaaaaaaaaaao.'
'.ooooooooooooo..'
)

$script:SlimeTall = @(
'............'
'....oooo....'
'...oJJJJo...'
'..oJJJJJJo..'
'.oJJkJJkJJo.'
'.oJJJJJJJJo.'
'.oDJJJJJJDo.'
'.oDDJJJJDDo.'
'.oDDDDDDDDo.'
'..oooooooo..'
)
$script:SlimeSquash = @(
'............'
'............'
'...oooooo...'
'.oJJJJJJJJo.'
'oJJkJJJJkJJo'
'oJJJJJJJJJJo'
'oDJJJJJJJJDo'
'oDDDDDDDDDDo'
'.oooooooooo.'
'............'
)
$script:SlimeFlat = @(
'............'
'............'
'............'
'............'
'............'
'............'
'oJJJJJJJJJJo'
'oDDJJJJJJDDo'
'oDDDDDDDDDDo'
'.oooooooooo.'
)
$script:SlimeMove = @('tall', 'tall', 'squash', 'squash')
$script:SlimeAtk  = @('squash', 'tall', 'squash')
$script:SlimeDie  = @('tall', 'squash', 'flat')

$script:BatUp = @(
'..o........o..'
'.oPo......oPo.'
'.oPPo....oPPo.'
'..oPPooooPPo..'
'...oPQQQQPo...'
'..oQQeQQeQQo..'
'....oQQQQo....'
'.....oQQo.....'
'......oo......'
'..............'
)
$script:BatDown = @(
'..............'
'..............'
'..............'
'.oPo......oPo.'
'.oPPooooooPPo.'
'..oPQQQQQQPo..'
'..oQQeQQeQQo..'
'...oQQQQQQo...'
'....oooooo....'
'..............'
)
$script:BatMove = @('up', 'up', 'down', 'down')
$script:BatAtk  = @('down', 'up', 'down')
$script:BatDie  = @('up', 'down', 'up')

function New-VarRows([string[]]$base, [hashtable]$over) {
    $out = New-Object 'string[]' $base.Count
    for ($i = 0; $i -lt $base.Count; $i++) { $out[$i] = $base[$i] }
    foreach ($k in $over.Keys) { $out[$k] = $over[$k] }
    ,$out
}

function Test-Matrix([string[]]$rows, [string]$name) {
    $w = $rows[0].Length
    for ($i = 0; $i -lt $rows.Count; $i++) {
        if ($rows[$i].Length -ne $w) { throw "$name row $i len $($rows[$i].Length) != $w [$($rows[$i])]" }
    }
}

function New-FastSpriteBitmap([string[]]$rows, [hashtable]$palette, [double]$scale) {
    Test-Matrix $rows 'sprite'
    $h = $rows.Count; $w = $rows[0].Length
    $fast = New-Object Drawing.Bitmap ($w, $h)
    $fg = [Drawing.Graphics]::FromImage($fast)
    $brushes = @{}
    try {
        for ($y = 0; $y -lt $h; $y++) {
            $line = $rows[$y]
            for ($x = 0; $x -lt $w; $x++) {
                $ch = $line.Substring($x, 1)
                if ($ch -ne '.') {
                    $col = $palette[$ch]
                    if ($null -ne $col) {
                        if (-not $brushes.ContainsKey($ch)) { $brushes[$ch] = New-Object Drawing.SolidBrush $col }
                        $fg.FillRectangle($brushes[$ch], $x, $y, 1, 1)
                    }
                }
            }
        }
    } finally {
        $fg.Dispose()
        foreach ($b in $brushes.Values) { $b.Dispose() }
    }
    $targetW = [int][math]::Round($w * $scale)
    $targetH = [int][math]::Round($h * $scale)
    $bmp = New-Object Drawing.Bitmap $targetW, $targetH
    $bg = [Drawing.Graphics]::FromImage($bmp)
    $bg.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $bg.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
    $bg.DrawImage($fast, 0, 0, $targetW, $targetH)
    $bg.Dispose()
    $fast.Dispose()
    return $bmp
}

function Flip-Bitmap([Drawing.Bitmap]$src) {
    $dst = New-Object Drawing.Bitmap ($src.Width, $src.Height)
    $g = [Drawing.Graphics]::FromImage($dst)
    $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
    $g.DrawImage($src, $src.Width, 0, -$src.Width, $src.Height)
    $g.Dispose()
    return $dst
}

function Resize-Nearest([Drawing.Bitmap]$src, [double]$scale) {
    $targetW = [int][math]::Round($src.Width * $scale)
    $targetH = [int][math]::Round($src.Height * $scale)
    $dst = New-Object Drawing.Bitmap $targetW, $targetH
    $g = [Drawing.Graphics]::FromImage($dst)
    $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
    $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
    $g.DrawImage($src, 0, 0, $targetW, $targetH)
    $g.Dispose()
    return $dst
}

function Get-VisibleBounds([Drawing.Bitmap]$bmp) {
    if ('BitmapTools' -as [type]) {
        return [BitmapTools]::GetVisibleBounds($bmp)
    }
    $w = $bmp.Width; $h = $bmp.Height
    $minX = $w; $minY = $h; $maxX = -1; $maxY = -1
    for ($y = 0; $y -lt $h; $y++) {
        for ($x = 0; $x -lt $w; $x++) {
            $px = $bmp.GetPixel($x, $y)
            $isTransparent = ($px.A -lt 60) -or (($px.R -gt 150 -and $px.G -lt 100 -and $px.B -gt 150) -or ($px.G -gt 160 -and $px.R -lt 110 -and $px.B -lt 110))
            if (-not $isTransparent) {
                if ($x -lt $minX) { $minX = $x }
                if ($x -gt $maxX) { $maxX = $x }
                if ($y -lt $minY) { $minY = $y }
                if ($y -gt $maxY) { $maxY = $y }
            }
        }
    }
    if ($maxX -lt $minX -or $maxY -lt $minY) {
        return (New-Object Drawing.Rectangle 0, 0, $w, $h)
    }
    return (New-Object Drawing.Rectangle $minX, $minY, ($maxX - $minX + 1), ($maxY - $minY + 1))
}

function Pair-Bitmap([Drawing.Bitmap]$bm) {
    return @{ R = $bm; L = (Flip-Bitmap $bm) }
}

function New-SparkFrames([double]$scale = 2.4) {
    $frames = @()
    foreach ($len in @(4, 3, 2)) {
        $grid = New-Object 'char[][]' 9
        for ($y = 0; $y -lt 9; $y++) {
            $grid[$y] = New-Object 'char[]' 9
            for ($x = 0; $x -lt 9; $x++) { $grid[$y][$x] = '.' }
        }
        for ($i = 0; $i -le $len; $i++) {
            $grid[(4 - $i)][4] = 'X'; $grid[(4 + $i)][4] = 'X'
            $grid[4][(4 - $i)] = 'l'; $grid[4][(4 + $i)] = 'l'
            if ($i -le [int][math]::Floor($len / 2)) {
                $grid[(4 - $i)][(4 - $i)] = 'l'; $grid[(4 - $i)][(4 + $i)] = 'l'
                $grid[(4 + $i)][(4 - $i)] = 'l'; $grid[(4 + $i)][(4 + $i)] = 'l'
            }
        }
        $rows = @($grid | ForEach-Object { -join $_ })
        $frames += ,(New-FastSpriteBitmap $rows $script:CommonPal $scale)
    }
    return ,$frames
}

function Build-HeroPalette {
    $choice = [string]$script:Cfg['hero_choice']
    if (-not $script:HeroPalettes.ContainsKey($choice)) { $choice = 'steel' }
    $pal = @{}
    foreach ($k in $script:CommonPal.Keys) { $pal[$k] = $script:CommonPal[$k] }
    foreach ($k in $script:HeroPalettes[$choice].Keys) { $pal[$k] = $script:HeroPalettes[$choice][$k] }
    return $pal
}

function Build-HurtPalette {
    $pal = Build-HeroPalette
    $pal['a'] = (Pal 235 96 96); $pal['n'] = (Pal 176 56 56)
    $pal['h'] = (Pal 245 130 130); $pal['m'] = (Pal 190 74 74)
    return $pal
}

function Get-StandardSpriteCanvasSize {
    # Locked design decision: 32 is the logical sprite height. It keeps float-text offsets
    # like "GroundY - SpriteH - 8" inside the form's 50px headroom and preserves the
    # hero/creep size hierarchy from config sprite_scale under Get-EffectiveSpriteScale.
    return 32
}

function Get-EntityAssetDirectory {
    param([string]$assetsRoot, [string]$assetKind, [string]$id)
    if ([string]::IsNullOrEmpty($assetsRoot)) { return $null }
    if ([string]::IsNullOrEmpty($id)) { return $null }
    if ($id.IndexOfAny([char[]]@('\', '/')) -ge 0) { return $null }
    if ($id.Contains('..')) { return $null }
    $kinds = @()
    if ($assetKind -eq 'hero' -or $assetKind -eq 'creep' -or $assetKind -eq 'boss' -or $assetKind -eq 'item') {
        $kinds = @($assetKind)
    } elseif ($assetKind -eq 'auto') {
        $kinds = @('hero', 'creep', 'boss', 'item')
    } else {
        return $null
    }
    foreach ($k in $kinds) {
        $dir = Join-Path (Join-Path $assetsRoot $k) $id
        if (Test-Path -LiteralPath $dir -PathType Container) { return $dir }
    }
    return $null
}

function Get-SpriteAssetLoadPlan {
    param([string]$directory, [string]$attackType)
    $expectedCount = 16
    if ($attackType -eq 'range') { $expectedCount = 20 }
    $expectedNames = @()
    for ($i = 1; $i -le $expectedCount; $i++) { $expectedNames += ('{0:D2}.png' -f $i) }

    if ([string]::IsNullOrEmpty($directory) -or -not (Test-Path -LiteralPath $directory -PathType Container)) {
        return [PSCustomObject]@{
            Files = @()
            IsUsable = $false
            Manifest = [PSCustomObject]@{
                ExpectedCount = $expectedCount
                FoundCount = 0
                Missing = [string[]]$expectedNames
                Extra = [string[]]@()
            }
        }
    }

    $allPng = @(Get-ChildItem -LiteralPath $directory -File | Where-Object { $_.Extension -ieq '.png' } | Sort-Object Name)
    $files = @()
    $missing = @()
    foreach ($name in $expectedNames) {
        $found = $null
        foreach ($f in $allPng) { if ($f.Name -ieq $name) { $found = $f; break } }
        if ($null -ne $found) { $files += $found } else { $missing += $name }
    }
    $extra = @()
    foreach ($f in $allPng) {
        $isExpected = $false
        foreach ($name in $expectedNames) { if ($f.Name -ieq $name) { $isExpected = $true; break } }
        if (-not $isExpected) { $extra += $f.Name }
    }
    return [PSCustomObject]@{
        Files = @($files)
        IsUsable = ($missing.Count -eq 0)
        Manifest = [PSCustomObject]@{
            ExpectedCount = $expectedCount
            FoundCount = @($files).Count
            Missing = [string[]]@($missing)
            Extra = [string[]]@($extra | Sort-Object)
        }
    }
}

function Get-SpriteFramePivotX {
    param([string]$file)
    $halfWidth = 0.0
    $bmp = $null
    try {
        if ([string]::IsNullOrEmpty($file)) { return $halfWidth }
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $halfWidth }
        $bmp = New-Object Drawing.Bitmap $file
        $halfWidth = [double]$bmp.Width / 2.0
        if ('BitmapTools' -as [type]) {
            $bounds = [BitmapTools]::GetVisibleBounds($bmp)
            return [double]$bounds.X + ([double]$bounds.Width / 2.0)
        }
        $minX = $bmp.Width; $maxX = -1
        for ($y = 0; $y -lt $bmp.Height; $y++) {
            for ($x = 0; $x -lt $bmp.Width; $x++) {
                $px = $bmp.GetPixel($x, $y)
                $isTransparent = ($px.A -lt 60) -or (($px.R -gt 150 -and $px.G -lt 100 -and $px.B -gt 150) -or ($px.G -gt 160 -and $px.R -lt 110 -and $px.B -lt 110))
                if (-not $isTransparent) {
                    if ($x -lt $minX) { $minX = $x }
                    if ($x -gt $maxX) { $maxX = $x }
                }
            }
        }
        if ($maxX -ge $minX) {
            return [double]$minX + ([double]($maxX - $minX + 1) / 2.0)
        }
        return $halfWidth
    } catch {
        return $halfWidth
    } finally {
        if ($null -ne $bmp) { $bmp.Dispose() }
    }
}

function Get-SpriteFrameLayout([string]$kind) {
    if ($kind -eq 'range') {
        return @{
            Idle = @(0, 1); Run = @(2..8); Atk = @(9, 10, 11, 12); Hurt = 13
            Dead = @(14, 15); Projectile = @(16, 17, 18, 19); Impact = @()
            TotalCount = 20
        }
    }
    return @{
        Idle = @(0, 1); Run = @(2..8); Atk = @(9, 10, 11, 12); Hurt = 13
        Dead = @(14, 15); Projectile = @(); Impact = @()
        TotalCount = 16
    }
}

function Set-SpriteTransparency([Drawing.Bitmap]$bmp) {
    if ($null -eq $bmp) { return }
    if ('BitmapTools' -as [type]) {
        [BitmapTools]::NormalizePixels($bmp)
        return
    }
    # Pure-PS fallback (same keying rule as BitmapTools.IsTransparent); only used
    # outside the game process, e.g. in the test harness.
    for ($y = 0; $y -lt $bmp.Height; $y++) {
        for ($x = 0; $x -lt $bmp.Width; $x++) {
            $px = $bmp.GetPixel($x, $y)
            $isTransparent = ($px.A -lt 60) -or (($px.R -gt 150 -and $px.G -lt 100 -and $px.B -gt 150) -or ($px.G -gt 160 -and $px.R -lt 110 -and $px.B -lt 110))
            if ($isTransparent) {
                $bmp.SetPixel($x, $y, [Drawing.Color]::FromArgb(0, $px.R, $px.G, $px.B))
            }
        }
    }
}

function New-NormalizedSpriteFrame {
    param([string]$file, [int]$canvasSize, [bool]$anchorBottom, [double]$pivotX)
    $source = $null
    $dst = $null
    $g = $null
    try {
        if ([string]::IsNullOrEmpty($file)) { return $null }
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { return $null }
        $source = New-Object Drawing.Bitmap $file
        $dst = New-Object Drawing.Bitmap($canvasSize, $canvasSize, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g = [Drawing.Graphics]::FromImage($dst)
        $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
        $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
        if ($source.Width -eq $source.Height) {
            # Square sheet: uniform whole-canvas downscale keeps every frame pixel-aligned.
            $g.DrawImage($source, 0, 0, $canvasSize, $canvasSize)
        } else {
            $scale = [math]::Min([double]$canvasSize / [double]$source.Width, [double]$canvasSize / [double]$source.Height)
            $drawW = [int][math]::Round([double]$source.Width * $scale)
            $drawH = [int][math]::Round([double]$source.Height * $scale)
            if ($drawW -lt 1) { $drawW = 1 }
            if ($drawH -lt 1) { $drawH = 1 }
            $pivot = $pivotX
            if ($pivot -lt 0) { $pivot = [double]$source.Width / 2.0 }
            $drawX = [int][math]::Round(([double]$canvasSize / 2.0) - ($pivot * $scale))
            if ($anchorBottom) { $drawY = $canvasSize - $drawH } else { $drawY = [int][math]::Round((([double]$canvasSize - [double]$drawH)) / 2.0) }
            $g.DrawImage($source, $drawX, $drawY, $drawW, $drawH)
        }
        Set-SpriteTransparency $dst
        return $dst
    } catch {
        if ($null -ne $dst) { $dst.Dispose() }
        return $null
    } finally {
        if ($null -ne $g) { $g.Dispose() }
        if ($null -ne $source) { $source.Dispose() }
    }
}

function Import-SingleFrameImage(
    [string]$file,
    [double]$scaleFactor,
    [bool]$anchorBottom = $true,
    [int]$canvasSize = 48,
    [double]$pivotX = -1
) {
    if ((Test-Path -LiteralPath $file -PathType Leaf) -and $scaleFactor -eq 1) {
        $source = $null
        $copy = $null
        $graphics = $null
        try {
            $source = New-Object Drawing.Bitmap $file
            if ($source.Width -eq $canvasSize -and $source.Height -eq $canvasSize) {
                $copy = $source.Clone()
                Set-SpriteTransparency $copy
                return $copy
            }
        } catch {
            if ($null -ne $copy) { $copy.Dispose() }
            $copy = $null
        } finally {
            if ($null -ne $graphics) { $graphics.Dispose() }
            if ($null -ne $source) { $source.Dispose() }
        }
        if ($null -ne $copy) { $copy.Dispose() }
    }
    return New-NormalizedSpriteFrame `
        -file $file `
        -canvasSize $canvasSize `
        -anchorBottom $anchorBottom `
        -pivotX $pivotX
}

function Import-SpriteFrames([string]$name, [double]$scale = 1.0, [string]$assetKind = 'auto', [string]$attackType = 'melee') {
    # Keep the scale parameter for call-site compatibility; imported art uses one fixed canvas.
    $assets = Join-Path $script:Root 'assets'
    $dir = Get-EntityAssetDirectory -assetsRoot $assets -assetKind $assetKind -id $name
    if ($null -eq $dir) { return $null }

    $plan = Get-SpriteAssetLoadPlan -directory $dir -attackType $attackType
    if (-not $plan.IsUsable) {
        $missing = $plan.Manifest.Missing -join ','
        $extra = $plan.Manifest.Extra -join ','
        Write-ErrLog ([Exception]::new(
            "Sprite asset incomplete: kind=$assetKind id=$name expected=$($plan.Manifest.ExpectedCount) found=$($plan.Manifest.FoundCount) missing=$missing extra=$extra path=$dir"
        ))
        return $null
    }

    $files = @($plan.Files)
    $pivotX = Get-SpriteFramePivotX -file $files[0].FullName
    $frames = @()
    for ($i = 0; $i -lt $files.Count; $i++) {
        $fr = Import-SingleFrameImage `
            -file $files[$i].FullName `
            -scaleFactor 1 `
            -anchorBottom ($i -lt 16) `
            -canvasSize (Get-StandardSpriteCanvasSize) `
            -pivotX $pivotX
        if ($null -ne $fr) { $frames += ,$fr }
    }
    if ($frames.Count -eq $files.Count) {
        return ,$frames
    }
    return $null
}

function Get-LoadedSpriteLayout([object[]]$png, [string]$requestedAttackType) {
    if ($null -ne $png -and $png.Count -eq 20) {
        return Get-SpriteFrameLayout 'range'
    }
    if ($null -ne $png -and $png.Count -eq 16) {
        return Get-SpriteFrameLayout 'melee'
    }
    return Get-SpriteFrameLayout $requestedAttackType
}

function Build-SpriteGroups([hashtable]$spr, [object[]]$png, [hashtable]$layout) {
    if ($null -eq $png -or $png.Count -ne $layout.TotalCount) {
        return
    }
    $spr.Idle = @($layout.Idle | ForEach-Object { Pair-Bitmap $png[$_] })
    $spr.Run = @($layout.Run | ForEach-Object { Pair-Bitmap $png[$_] })
    $spr.Atk = @($layout.Atk | ForEach-Object { Pair-Bitmap $png[$_] })
    $spr.Hurt = Pair-Bitmap $png[$layout.Hurt]
    $spr.Dead = @($layout.Dead | ForEach-Object { Pair-Bitmap $png[$_] })
    $spr.Projectile = @($layout.Projectile | ForEach-Object { Pair-Bitmap $png[$_] })
    $spr.Impact = @($layout.Impact | ForEach-Object { Pair-Bitmap $png[$_] })
}

function Rebuild-HeroSprites {
    $choice = [string]$script:Cfg['hero_choice']
    $heroDef = if ($script:Cfg['heroes'].ContainsKey($choice)) { $script:Cfg['heroes'][$choice] } else { @{} }
    $spr = @{
        Idle = @(); Run = @(); Atk = @(); Hurt = $null; Dead = @()
        Projectile = @(); Impact = @()
        DisplayScale = Get-CfgNum $heroDef 'sprite_scale' (Get-CfgNum $script:Cfg['base_hero'] 'sprite_scale' 1.0)
    }
    $attackType = if ([string]$heroDef['attack_type'] -eq 'range') { 'range' } else { 'melee' }
    $png = Import-SpriteFrames -name $choice -scale 1.0 -assetKind 'hero' -attackType $attackType
    $layout = Get-LoadedSpriteLayout -png $png -requestedAttackType $attackType

    Build-SpriteGroups -spr $spr -png $png -layout $layout
    $script:Sprites['Hero'] = $spr
}

function Build-MonsterSprites {
    param([string]$id, [string]$assetKind = 'creep')
    $defsKey = if ($assetKind -eq 'boss') { 'bosses' } else { 'monsters' }
    $def = @($script:Cfg[$defsKey] | Where-Object { [string]$_['id'] -eq $id } | Select-Object -First 1)
    $displayScale = if ($def.Count -gt 0) { Get-CfgNum $def[0] 'sprite_scale' 1.0 } else { 1.0 }

    $attackType = if ($def.Count -gt 0 -and [string]$def[0]['attack_type'] -eq 'range') { 'range' } else { 'melee' }
    $png = Import-SpriteFrames -name $id -scale 1.0 -assetKind $assetKind -attackType $attackType
    $layout = Get-LoadedSpriteLayout -png $png -requestedAttackType $attackType
    $spr = @{
        Idle = @(); Run = @(); Atk = @(); Hurt = $null; Dead = @()
        Projectile = @(); Impact = @()
        DisplayScale = $displayScale
    }
    Build-SpriteGroups -spr $spr -png $png -layout $layout
    $spr.Move = $spr.Run
    $spr.Die = $spr.Dead
    $script:Sprites[$id] = $spr
}

function Build-AllSprites {
    $script:Sprites = @{}
    Rebuild-HeroSprites

    # Build only entities declared by config.json.
    foreach ($ent in @($script:Cfg['monsters'])) {
        $mid = [string]$ent['id']
        if (-not [string]::IsNullOrEmpty($mid) -and -not $script:Sprites.ContainsKey($mid)) {
            Build-MonsterSprites -id $mid -assetKind 'creep'
        }
    }

    foreach ($ent in @($script:Cfg['bosses'])) {
        $mid = [string]$ent['id']
        if (-not [string]::IsNullOrEmpty($mid) -and -not $script:Sprites.ContainsKey($mid)) {
            Build-MonsterSprites -id $mid -assetKind 'boss'
        }
    }

    $scale = [double]$script:Cfg['base_hero']['sprite_scale']
    if (-not $script:Sprites.ContainsKey('Spark')) { $script:Sprites['Spark'] = New-SparkFrames $scale }

}

$script:Magenta = [Drawing.Color]::FromArgb(255, 0, 255)

function Get-UiDpiCompensation {
    # Workaround for Windows 11 25H2 (build 26200) DWM behavior: a window's GDI
    # surface is composited at (position x dpiScale) and (size x dpiScale) - the
    # DPI scale is applied a second time on top of the window's physical
    # placement. Pre-shrinking the layout by 96/dpi makes the composited surface
    # land exactly on the real taskbar. At 100% scale (dpi=96) this is 1.0 and
    # changes nothing. Override with env TASKBARHERO_DPI_COMP (e.g. "1" to disable).
    $comp = -1.0
    try {
        if ($env:TASKBARHERO_DPI_COMP) {
            $comp = [double]$env:TASKBARHERO_DPI_COMP
            if ($comp -gt 0) { return $comp }
        }
    } catch {}
    try {
        $dpi = 96
        $hdc = [Native]::GetDC([IntPtr]::Zero)
        if ($hdc -ne [IntPtr]::Zero) {
            $caps = [Native]::GetDeviceCaps($hdc, 88) # LOGPIXELSX
            [void][Native]::ReleaseDC([IntPtr]::Zero, $hdc)
            if ($caps -gt 0) { $dpi = $caps }
        }
        if ($dpi -gt 0) { $comp = 96.0 / $dpi }
    } catch {}
    if ($comp -le 0 -or $comp -gt 3) { $comp = 1.0 }
    return $comp
}

function Get-TaskbarRect {
    $extraHeadroom = 50
    $comp = Get-UiDpiCompensation
    try {
        $abd = New-Object 'Native+APPBARDATA'
        $abd.cbSize = [Runtime.InteropServices.Marshal]::SizeOf([type]'Native+APPBARDATA')
        [void][Native]::SHAppBarMessage(5, [ref]$abd)
        $w = [int][math]::Round(($abd.rc.R - $abd.rc.L) * $comp)
        $h = [int][math]::Round(($abd.rc.B - $abd.rc.T) * $comp)
        if ($w -gt 0 -and $h -gt 0) {
            return @{
                X = [int][math]::Round($abd.rc.L * $comp)
                Y = ([int][math]::Round($abd.rc.T * $comp) - $extraHeadroom)
                W = $w
                H = ($h + $extraHeadroom)
                TaskbarH = $h
            }
        }
    } catch {}
    $screen = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    return @{
        X = [int][math]::Round($screen.Left * $comp)
        Y = ([int][math]::Round(($screen.Bottom - 40) * $comp) - $extraHeadroom)
        W = [int][math]::Round($screen.Width * $comp)
        H = ([int][math]::Round(40 * $comp) + $extraHeadroom)
        TaskbarH = [int][math]::Round(40 * $comp)
    }
}

function Set-ClickThrough([IntPtr]$hwnd) {
    $ex = [Native]::GetExStyle($hwnd).ToInt64()
    $ex = $ex -bor 0x00080000 -bor 0x00000020 -bor 0x08000000 -bor 0x00000080
    [void][Native]::SetExStyle($hwnd, [IntPtr][int64]$ex)
    try {
        $tbHwnd = [Native]::FindWindow("Shell_TrayWnd", $null)
        if ($tbHwnd -ne [IntPtr]::Zero) {
            [void][Native]::SetOwner($hwnd, $tbHwnd)
        }
    } catch {}
}

function Keep-TopMost([IntPtr]$hwnd) {
    [void][Native]::SetWindowPos($hwnd, [IntPtr](-1), 0, 0, 0, 0, 0x0053)
}

function New-MainForm {
    $tb = Get-TaskbarRect
    $width = [int][math]::Max(1, $tb.W)
    $height = [int][math]::Max(1, $tb.H)
    $form = New-Object Windows.Forms.Form
    $form.FormBorderStyle = 'None'
    $form.StartPosition = 'Manual'
    $form.SetBounds([int]$tb.X, [int]$tb.Y, $width, $height)
    $form.TopMost = $true
    $form.ShowInTaskbar = $false
    $form.TransparencyKey = $script:Magenta
    $form.BackColor = $script:Magenta
    $form.Text = 'TaskbarHero'
    $flags = [Windows.Forms.ControlStyles]::AllPaintingInWmPaint -bor [Windows.Forms.ControlStyles]::OptimizedDoubleBuffer -bor [Windows.Forms.ControlStyles]::UserPaint -bor [Windows.Forms.ControlStyles]::ResizeRedraw
    $mi = $form.GetType().GetMethod('SetStyle', [Reflection.BindingFlags]'NonPublic,Instance')
    [void]$mi.Invoke($form, @($flags, $true))
    $form.Add_Shown({
        Set-ClickThrough $this.Handle
        Keep-TopMost $this.Handle
    })
    return $form
}

function Get-CfgNum([hashtable]$src, [string]$key, [double]$fallback) {
    if ($null -ne $src -and $null -ne $src[$key]) { return [double]$src[$key] }
    return $fallback
}

function Get-HeroStats {
    param([hashtable]$cfg, [int]$level)
    $b = if ($cfg['base_hero'] -is [System.Collections.IDictionary]) { $cfg['base_hero'] } else { @{} }
    $hc = $null
    if ($cfg['heroes'] -is [System.Collections.IDictionary]) {
        $choice = [string]$cfg['hero_choice']
        if ($choice -and $cfg['heroes'].ContainsKey($choice)) {
            $hc = $cfg['heroes'][$choice]
        } elseif ($cfg['heroes'].Count -gt 0) {
            $firstKey = @($cfg['heroes'].Keys)[0]
            $hc = $cfg['heroes'][$firstKey]
        }
    }
    if ($hc -isnot [System.Collections.IDictionary]) { $hc = @{} }
    $atk    = Get-CfgNum $hc 'atk'       (Get-CfgNum $b 'damage' 12)
    $dfn    = Get-CfgNum $hc 'def'       0
    $health = Get-CfgNum $hc 'health'    (Get-CfgNum $b 'max_hp' 100)
    $speed  = Get-CfgNum $hc 'speed'     (Get-CfgNum $b 'speed' 70)
    $aspd   = Get-CfgNum $hc 'atk_speed' (1.0 / (Get-CfgNum $b 'attack_cooldown' 0.8))
    $crit   = Get-CfgNum $hc 'crit'      0
    $atkType = if ($hc['attack_type']) { [string]$hc['attack_type'] } else { 'melee' }
    $defaultRange = if ($atkType -eq 'range') { 160.0 } else { (Get-CfgNum $b 'attack_range' 36.0) }
    $range   = Get-CfgNum $hc 'attack_range' $defaultRange
    $projSpeed = Get-CfgNum $hc 'projectile_speed' (Get-CfgNum $b 'projectile_speed' 240.0)

    # Equipment stat bonuses
    $eq = if ($script:Save -is [System.Collections.IDictionary] -and $script:Save['equipped_items'] -is [System.Collections.IDictionary]) { $script:Save['equipped_items'] } else { @{} }
    $bonusAtk = 0; $bonusHp = 0; $bonusDef = 0; $bonusCrit = 0; $bonusSpd = 0; $bonusAspd = 0
    foreach ($slotKey in $eq.Keys) {
        $it = $eq[$slotKey]
        if ($it -is [System.Collections.IDictionary] -and $it.ContainsKey('stats')) {
            $stObj = $it['stats']
            if ($stObj -is [System.Collections.IDictionary]) {
                $bonusAtk += Get-CfgNum $stObj 'atk' 0
                $bonusHp += Get-CfgNum $stObj 'health' 0
                $bonusDef += Get-CfgNum $stObj 'def' 0
                $bonusCrit += Get-CfgNum $stObj 'crit' 0
                $bonusSpd += Get-CfgNum $stObj 'speed' 0
                $bonusAspd += Get-CfgNum $stObj 'atk_speed' 0
            }
        }
    }

    $hpGrowth = [math]::Pow(1 + [double]$b['level_bonus']['hp_pct'], $level - 1)
    $dmgGrowth = [math]::Pow(1 + [double]$b['level_bonus']['damage_pct'], $level - 1)
    return @{
        maxHp = [int][math]::Ceiling(($health + $bonusHp) * $hpGrowth)
        dmg = [int][math]::Ceiling(($atk + $bonusAtk) * $dmgGrowth)
        dfn = ($dfn + $bonusDef)
        speed = ($speed + $bonusSpd)
        crit = [math]::Min(1.0, ($crit + $bonusCrit))
        attackType = $atkType
        range = $range
        cooldown = 1.0 / [math]::Max(0.05, ($aspd + $bonusAspd))
        projSpeed = $projSpeed
        revive = [math]::Min((Get-CfgNum $b 'revive_cap' 15.0), ((Get-CfgNum $b 'revive_base' (Get-CfgNum $b 'revive_seconds' 3.0)) + (([double]$level - 1.0) * (Get-CfgNum $b 'revive_per_level' 0.0))))
    }
}

function Reset-HeroStats {
    $h = $script:Hero
    $ratio = 1.0
    if ($h.maxHp -gt 0) { $ratio = $h.hp / $h.maxHp }
    $st = Get-HeroStats -cfg $script:Cfg -level $h.level
    $h.maxHp = $st.maxHp; $h.dmg = $st.dmg; $h.speed = $st.speed
    $h.dfn = $st.dfn; $h.crit = $st.crit
    $h.attackType = $st.attackType
    $h.range = $st.range; $h.cooldown = $st.cooldown
    $h.projSpeed = $st.projSpeed; $h.revive = $st.revive
    $h.hp = [int][math]::Ceiling($h.maxHp * $ratio)
}

function Init-World {
    $script:Monsters = New-Object 'System.Collections.Generic.List[hashtable]'
    $script:Shots = New-Object 'System.Collections.Generic.List[hashtable]'
    $script:Texts = New-Object 'System.Collections.Generic.List[hashtable]'
    $script:Sparks = New-Object 'System.Collections.Generic.List[hashtable]'
    $script:Booms = New-Object 'System.Collections.Generic.List[hashtable]'
    $script:Rings = New-Object 'System.Collections.Generic.List[hashtable]'
    $script:Loots = New-Object 'System.Collections.Generic.List[hashtable]'
    $script:SpawnT = 1.0
    $saveHero = if ($script:Save -is [System.Collections.IDictionary] -and $script:Save['hero'] -is [System.Collections.IDictionary]) { $script:Save['hero'] } else { @{} }
    $script:KillCount = [int](Get-CfgNum $saveHero 'kills' 0)
    $heroLevel = [int](Get-CfgNum $saveHero 'level' 1)
    $heroExp = [int](Get-CfgNum $saveHero 'exp' 0)
    $script:BossTier = @{}
    $script:BossNextSpawn = @{}
    $script:Skill = @{ cd = 0.0 }
    $script:Paused = $false
    $tb = Get-TaskbarRect
    $script:WorldW = $tb.W
    $script:WorldH = $tb.H
    $script:TaskbarH = $tb.TaskbarH
    $script:GroundY = $tb.H - 4
    $script:SpriteH = Get-StandardSpriteCanvasSize
    $script:Hero = @{
        x = [int]($tb.W / 2); face = 1; hp = 100; maxHp = 100; dmg = 12; speed = 70
        dfn = 0; crit = 0
        level = $heroLevel; exp = $heroExp
        expNext = [int][math]::Ceiling([double]$script:Cfg['exp_base'] * [math]::Pow([double]$script:Cfg['exp_growth'], [math]::Max(0, $heroLevel - 1)))
        cd = 0; swing = 0; hurtT = 0; reviveT = 0
        action = 'Idle'; actT = 0; wanderX = [int]($tb.W / 2); wanderT = 0
    }
    Reset-HeroStats
    $script:Hero.hp = $script:Hero.maxHp
}

function Add-FloatText([float]$x, [float]$y, [string]$text, [string]$colorKey) {
    $script:Texts.Add(@{ x = $x; y = $y; text = $text; color = $colorKey; life = 0.9 })
}

function Add-Spark([float]$x, [float]$y) {
    $script:Sparks.Add(@{ x = $x; y = $y; t = 0 })
}

function Add-Boom([float]$x, [float]$y, [string]$spriteId, [int]$face = 1) {
    $script:Booms.Add(@{ x = $x; y = $y; t = 0; spriteId = $spriteId; face = $face })
}

function Add-Ring([float]$x, [float]$y) {
    $script:Rings.Add(@{ x = $x; y = $y; t = 0 })
}

function Set-Action($ent, [string]$action) {
    if ($ent.action -ne $action) { $ent.action = $action; $ent.actT = 0 }
}

function Get-EntityCombatConfig([hashtable]$def, [string]$kind) {
    $attackType = if ([string]$def['attack_type'] -eq 'range') { 'range' } else { 'melee' }
    $defaultRange = if ($kind -eq 'boss') { 30.0 } else { 15.0 }
    $defaultSpeed = if ($kind -eq 'boss') { 0.8 } else { 1.0 }
    return @{
        attackType = $attackType
        range = Get-CfgNum $def 'attack_range' $defaultRange
        projSpeed = Get-CfgNum $def 'projectile_speed' 180.0
        cooldown = 1.0 / [math]::Max(0.05, (Get-CfgNum $def 'atk_speed' $defaultSpeed))
    }
}

function Get-EffectiveEntityAttackType([string]$id, [string]$configuredType) {
    if ($configuredType -ne 'range') {
        return 'melee'
    }
    if ($null -eq $script:Sprites -or -not $script:Sprites.ContainsKey($id)) {
        return 'range'
    }
    $sprite = $script:Sprites[$id]
    if ($null -eq $sprite -or @($sprite.Projectile).Count -eq 0) {
        return 'melee'
    }
    return 'range'
}

function Get-SpriteDisplayScale([hashtable]$sprite) {
    if ($null -eq $sprite -or $null -eq $sprite.DisplayScale) {
        return 1.0
    }
    return [double][math]::Max(0.1, $sprite.DisplayScale)
}

function Get-EntitySpriteHeight([string]$spriteId) {
    $sprite = $script:Sprites[$spriteId]
    $scale = Get-SpriteDisplayScale $sprite
    if ($null -ne $sprite -and [double]$script:TaskbarH -gt 0) {
        $referenceFrame = $null
        if ($null -ne $sprite.Idle -and @($sprite.Idle).Count -gt 0) {
            $referenceFrame = $sprite.Idle[0].R
        } elseif ($null -ne $sprite.Move -and @($sprite.Move).Count -gt 0) {
            $referenceFrame = $sprite.Move[0].R
        }
        if ($null -ne $referenceFrame) {
            $scale = Get-EffectiveSpriteScale -bitmap $referenceFrame -requestedScale $scale
            return $referenceFrame.Height * $scale
        }
    }
    return $script:SpriteH * $scale
}

function Get-EntityProjectileY([string]$spriteId, [double]$flyHeight = 0) {
    $sprite = $script:Sprites[$spriteId]
    $referenceFrame = $null
    if ($null -ne $sprite -and $null -ne $sprite.Idle -and @($sprite.Idle).Count -gt 0) {
        $referenceFrame = $sprite.Idle[0].R
    } elseif ($null -ne $sprite -and $null -ne $sprite.Move -and @($sprite.Move).Count -gt 0) {
        $referenceFrame = $sprite.Move[0].R
    }
    if ($null -eq $referenceFrame) {
        return [double]$script:GroundY - (Get-EntitySpriteHeight $spriteId) / 2.0 - $flyHeight
    }

    $displayScale = Get-EffectiveSpriteScale `
        -bitmap $referenceFrame `
        -requestedScale (Get-SpriteDisplayScale $sprite)
    $visible = Get-VisibleBounds $referenceFrame
    $visibleCenterY = [double]$visible.Y + ([double]$visible.Height / 2.0)
    return [double]$script:GroundY - $flyHeight - `
        (($referenceFrame.Height - $visibleCenterY) * $displayScale)
}

function Get-ShotTargetHeight([hashtable]$shot) {
    if ($null -eq $shot -or $null -eq $shot.target) { return $script:SpriteH }
    $targetId = if ([string]$shot.owner -eq 'enemy') { 'Hero' } else { [string]$shot.target.id }
    return Get-EntitySpriteHeight $targetId
}

function Should-DiscardInactiveShot([hashtable]$shot) {
    if ($null -eq $shot -or $null -eq $shot.target) {
        return $false
    }
    if ([string]$shot.owner -eq 'enemy') {
        return $shot.target.action -eq 'Dead'
    }
    return $shot.target.action -eq 'Die'
}

function New-CombatEntity([hashtable]$def, [float]$x, [bool]$isBoss, [int]$tier = 0) {
    $kind = if ($isBoss) { 'boss' } else { 'monster' }
    $combat = Get-EntityCombatConfig $def $kind
    $combat.attackType = Get-EffectiveEntityAttackType -id ([string]$def['id']) -configuredType $combat.attackType
    if ($combat.attackType -eq 'melee') {
        $combat.range = if ($isBoss) { 30.0 } else { 15.0 }
    }
    # Task 6: respawn-tier scaling. Tier 0 is the identity (x^0 = 1), so creep
    # and first-time boss spawns keep the exact pre-Task-6 values; respawned
    # bosses scale hp x1.6^tier, dmg x1.3^tier, exp x1.5^tier (ceiling).
    $hpMult = [math]::Pow(1.6, $tier)
    $dmgMult = [math]::Pow(1.3, $tier)
    $expMult = [math]::Pow(1.5, $tier)
    # Clamp to Int32.MaxValue: an idle session can reach tier ~33 where
    # hp * 1.6^tier overflows [int] and the cast would throw inside the timer.
    $scaledHp = [int][math]::Min(2147483647.0, [math]::Ceiling([double]$def['hp'] * $hpMult))
    $scaledDmg = [int][math]::Min(2147483647.0, [math]::Ceiling([double]$def['damage'] * $dmgMult))
    $scaledExp = [int][math]::Min(2147483647.0, [math]::Ceiling([double]$def['exp'] * $expMult))
    return @{
        id = [string]$def['id']; name = [string]$def['name']
        x = [float]$x; hp = $scaledHp; maxHp = $scaledHp
        dmg = $scaledDmg; speed = [double]$def['speed']
        dfn = Get-CfgNum $def 'def' 0
        exp = $scaledExp; flyH = Get-CfgNum $def 'fly_height' 0
        attackType = $combat.attackType; range = $combat.range
        projSpeed = $combat.projSpeed; cooldown = $combat.cooldown; cd = 0
        phase = (Get-Random -Minimum 0 -Maximum 100) / 10.0
        action = 'Move'; actT = 0; atkT = 0; touchT = 1.0; dieT = 0
        isBoss = $isBoss
    }
}

function Spawn-Monster {
    $defs = $script:Cfg['monsters']
    if ($null -eq $defs -or $defs.Count -eq 0) { return }
    $def = $defs[(Get-Random -Minimum 0 -Maximum $defs.Count)]
    $side = Get-Random -Minimum 0 -Maximum 2
    $x = -14
    if ($side -eq 1) { $x = $script:WorldW + 14 }
    if ([math]::Abs($x - $script:Hero.x) -lt 100) {
        if ($side -eq 0) { $x = $script:WorldW + 14 } else { $x = -14 }
    }
    $script:Monsters.Add((New-CombatEntity $def $x $false))
}

function Test-BossSpawnReady([hashtable]$def) {
    $type = [string]$def['spawn_type']
    $value = Get-CfgNum $def 'spawn_value' 0
    switch ($type) {
        'after_time'  { return $script:TimeAccum -ge $value }
        'after_level' { return $script:Hero.level -ge [int]$value }
        'after_kills' { return $script:KillCount -ge [int]$value }
        default       { return $true }
    }
}

function Spawn-Bosses {
    $defs = $script:Cfg['bosses']
    if ($null -eq $defs -or $defs.Count -eq 0) { return }
    foreach ($def in $defs) {
        $id = [string]$def['id']
        if ([string]::IsNullOrEmpty($id)) { continue }
        # Task 6: a still-live boss of this id blocks re-spawn, so a boss that
        # outlives its respawn deadline never duplicates mid-cycle.
        $bossAlive = $false
        foreach ($m in $script:Monsters) {
            if ($m.isBoss -and ([string]$m.id -eq $id) -and ($m.action -ne 'Die')) { $bossAlive = $true; break }
        }
        if ($bossAlive) { continue }
        $tier = 0
        if ($script:BossTier.ContainsKey($id)) { $tier = [int]$script:BossTier[$id] }
        if ($script:BossNextSpawn.ContainsKey($id)) {
            if ($script:TimeAccum -lt [double]$script:BossNextSpawn[$id]) { continue }
        } elseif (-not (Test-BossSpawnReady $def)) {
            continue
        }
        if ($script:Monsters.Count -ge [int]$script:Cfg['max_monsters']) { break }
        $side = Get-Random -Minimum 0 -Maximum 2
        $x = if ($side -eq 0) { -20 } else { $script:WorldW + 20 }
        $script:Monsters.Add((New-CombatEntity $def $x $true -tier $tier))
        $bossText = "BOSS: " + [string]$def['name']
        if ($tier -gt 0) { $bossText = "$bossText (T$($tier + 1))" }
        Add-FloatText ([float]($script:WorldW / 2)) ($script:GroundY - 40) $bossText ('red')
    }
}

function New-RandomLootItem([bool]$isBoss, [int]$heroLvl = 1) {
    $templates = @($script:Cfg['item_templates'])
    if ($templates.Count -eq 0) { return $null }
    $tmpl = $templates[(Get-Random -Minimum 0 -Maximum $templates.Count)]
    
    # Roll Rarity — % mỗi hạng đọc từ loot_system.rarity_rates.{creep,boss}, fallback = hành vi cũ
    $rates = $null
    $loot = $script:Cfg['loot_system']
    if ($loot -is [System.Collections.IDictionary]) {
        $rr = $loot['rarity_rates']
        if ($rr -is [System.Collections.IDictionary]) { $rates = $rr }
    }
    $rowKey = if ($isBoss) { 'boss' } else { 'creep' }
    $row = $null
    if ($null -ne $rates -and $rates[$rowKey] -is [System.Collections.IDictionary]) { $row = $rates[$rowKey] }
    $defLeg = 0.5; $defRare = 5.5; $defUnc = 24.0
    if ($isBoss) { $defLeg = 10.0; $defRare = 45.0; $defUnc = 45.0 }
    $pLeg  = if ($null -ne $row) { Get-CfgNum $row 'legendary' $defLeg }  else { $defLeg }
    $pRare = if ($null -ne $row) { Get-CfgNum $row 'rare' $defRare }      else { $defRare }
    $pUnc  = if ($null -ne $row) { Get-CfgNum $row 'uncommon' $defUnc }   else { $defUnc }

    $rRoll = Get-Random -Minimum 0 -Maximum 1000
    $legCut  = $pLeg * 10.0
    $rareCut = $legCut + ($pRare * 10.0)
    $uncCut  = $rareCut + ($pUnc * 10.0)
    $rarity = 'common'
    if ($rRoll -lt $legCut) { $rarity = 'legendary' }
    elseif ($rRoll -lt $rareCut) { $rarity = 'rare' }
    elseif ($rRoll -lt $uncCut) { $rarity = 'uncommon' }

    $scale = switch ($rarity) {
        'legendary' { 2.6 }
        'rare'      { 1.9 }
        'uncommon'  { 1.4 }
        default     { 1.0 }
    }
    $lvlScale = 1.0 + ($heroLvl - 1) * 0.08
    $totalMult = $scale * $lvlScale

    $stats = @{}
    if ($tmpl.ContainsKey('base_atk')) { $stats['atk'] = [int][math]::Max(1, [math]::Round([double]$tmpl['base_atk'] * $totalMult)) }
    if ($tmpl.ContainsKey('base_health')) { $stats['health'] = [int][math]::Max(10, [math]::Round([double]$tmpl['base_health'] * $totalMult)) }
    if ($tmpl.ContainsKey('base_def')) { $stats['def'] = [int][math]::Max(1, [math]::Round([double]$tmpl['base_def'] * $totalMult)) }
    if ($tmpl.ContainsKey('base_crit')) { $stats['crit'] = [double][math]::Round([double]$tmpl['base_crit'] * ($scale * 0.8), 3) }
    if ($tmpl.ContainsKey('base_speed')) { $stats['speed'] = [int][math]::Max(2, [math]::Round([double]$tmpl['base_speed'] * $scale)) }
    if ($tmpl.ContainsKey('base_atk_speed')) { $stats['atk_speed'] = [double][math]::Round([double]$tmpl['base_atk_speed'] * ($scale * 0.7), 2) }
    if ($tmpl.ContainsKey('base_exp_pct')) { $stats['exp_pct'] = [double][math]::Round([double]$tmpl['base_exp_pct'] * $scale, 2) }

    $prefix = switch ($rarity) {
        'legendary' { 'Celestial' }
        'rare'      { 'Radiant' }
        'uncommon'  { 'Mystic' }
        default     { 'Sturdy' }
    }
    $itemId = [string]$tmpl['id'] + '_' + (Get-Random -Minimum 1000 -Maximum 9999)
    $itemName = "$prefix " + [string]$tmpl['name']

    return @{
        id = $itemId
        name = $itemName
        slot = [string]$tmpl['slot']
        rarity = $rarity
        icon = [string]$tmpl['icon']
        stats = $stats
        desc = "A $rarity [$( [string]$tmpl['slot'] )] item imbued with power."
    }
}

function Drop-Loot([float]$x, [bool]$isBoss) {
    if ($null -eq $script:Cfg['loot_system'] -or $script:Cfg['loot_system']['enabled'] -eq $false) { return }
    $dropRate = if ($isBoss) { Get-CfgNum $script:Cfg['loot_system'] 'boss_drop_rate' 1.0 } else { Get-CfgNum $script:Cfg['loot_system'] 'creep_drop_rate' 0.12 }
    if ($dropRate -le 0) { return }
    $roll = (Get-Random -Minimum 0 -Maximum 1000) / 1000.0
    if ($roll -ge $dropRate) { return }

    $item = New-RandomLootItem -isBoss $isBoss -heroLvl $script:Hero.level
    if ($null -eq $item) { return }

    $script:Loots.Add(@{
        x = $x
        y = [float]($script:GroundY - 8)
        vx = [float]((Get-Random -Minimum -12 -Maximum 13))
        vy = [float]-14.0
        age = 0.0
        rarity = [string]$item.rarity
        item = $item
    })
}

function Collect-LootItem($loot) {
    $it = $loot.item
    $script:Save['inventory'] = @($script:Save['inventory']) + ,$it

    # Auto-equip if slot empty
    $slot = [string]$it.slot
    $eq = $script:Save['equipped_items']
    if ($null -ne $eq -and $eq -is [System.Collections.IDictionary]) {
        if ($null -eq $eq[$slot]) {
            $eq[$slot] = $it
            Reset-HeroStats
        }
    }
    Mark-SaveDirty
}

function Get-LootMotionState([hashtable]$loot, [hashtable]$hero) {
    $dist = [math]::Abs([double]$hero.x - [double]$loot.x)
    if ($dist -le 14.0) { return 'collect' }
    $age = if ($loot.ContainsKey('age')) { [double]$loot.age } else { 0.0 }
    if ($age -ge 4.0) { return 'attract' }
    return 'ground'
}

function Update-Loots([double]$dt) {
    $toRemove = @()
    $h = $script:Hero
    foreach ($l in $script:Loots) {
        $l.age = [double]$l.age + $dt
        $state = Get-LootMotionState -loot $l -hero $h
        if ($state -eq 'collect') {
            Collect-LootItem $l
            $toRemove += $l
            continue
        }

        if ($state -eq 'attract') {
            $targetY = [double]($script:GroundY - 8)
            $dx = [double]$h.x - [double]$l.x
            $dy = $targetY - [double]$l.y
            $distance = [math]::Sqrt(($dx * $dx) + ($dy * $dy))
            if ($distance -gt 0.01) {
                $step = [math]::Min($distance, 180.0 * $dt)
                $l.x = [float]($l.x + ($dx / $distance) * $step)
                $l.y = [float]($l.y + ($dy / $distance) * $step)
            }
        } else {
            $l.vy += 38.0 * $dt
            $l.x += $l.vx * $dt
            $l.y += $l.vy * $dt
            if ($l.y -ge ($script:GroundY - 8)) {
                $l.y = [float]($script:GroundY - 8)
                $l.vy = [float](-$l.vy * 0.45)
                $l.vx = [float]($l.vx * 0.75)
            }
        }

        if ([math]::Abs([double]$h.x - [double]$l.x) -le 14.0) {
            Collect-LootItem $l
            $toRemove += $l
        }
    }
    foreach ($l in $toRemove) { $script:Loots.Remove($l) | Out-Null }
}

function Kill-Monster($m) {
    $m.action = 'Die'; $m.actT = 0; $m.dieT = 0.55
    $script:KillCount++
    if ($m.isBoss) {
        # Task 6: a killed boss arms its next respawn cycle (death time + respawn_interval).
        $bossId = [string]$m.id
        $nextTier = 1
        if ($script:BossTier.ContainsKey($bossId)) { $nextTier = [int]$script:BossTier[$bossId] + 1 }
        $script:BossTier[$bossId] = $nextTier
        $bossDef = @($script:Cfg['bosses'] | Where-Object { $_ -is [System.Collections.IDictionary] -and ([string]$_['id']) -eq $bossId })[0]
        $interval = 180.0
        if ($null -ne $bossDef) { $interval = Get-CfgNum $bossDef 'respawn_interval' 180.0 }
        $script:BossNextSpawn[$bossId] = $script:TimeAccum + $interval
        Mark-SaveDirty
    }
    $script:Hero.exp += $m.exp
    $goldPerExp = if ($script:Cfg['economy'] -is [System.Collections.IDictionary]) { Get-CfgNum $script:Cfg['economy'] 'gold_per_exp' 0.2 } else { 0.2 }
    $goldGain = [int][math]::Max(1, [math]::Round([int]$m.exp * $goldPerExp))
    Add-Gold $goldGain
    Add-FloatText $m.x ($script:GroundY - 30) ("+" + $m.exp + " EXP") ('gold')
    Add-FloatText $m.x ($script:GroundY - 22) ("+$goldGain G") ('gold')
    Drop-Loot -x $m.x -isBoss ([bool]$m.isBoss)
    while ($script:Hero.exp -ge $script:Hero.expNext) {
        $script:Hero.exp -= $script:Hero.expNext
        $script:Hero.level++
        $script:Hero.expNext = [int][math]::Ceiling($script:Cfg['exp_base'] * [math]::Pow([double]$script:Cfg['exp_growth'], $script:Hero.level - 1))
        Reset-HeroStats
        $script:Hero.hp = $script:Hero.maxHp
        Add-Ring $script:Hero.x ($script:GroundY - 16)
        Add-FloatText $script:Hero.x ($script:GroundY - 40) "LEVEL UP!" ('yellow')
    }
}

function Damage-Hero([int]$amount) {
    $h = $script:Hero
    if ($h.action -eq 'Dead') { return }
    $amount = [int][math]::Max(1, $amount - [int]$h.dfn)
    $h.hp -= $amount
    $h.hurtT = 0.3
    Add-FloatText $h.x ($script:GroundY - 34) ("-$amount") ('tomato')
    if ($h.hp -le 0) {
        $h.hp = 0; $h.action = 'Dead'; $h.actT = 0
        $h.reviveT = [double]$h.revive
        $goldLost = [int][math]::Floor([double]$script:Save['gold'] * 0.2)
        if ($goldLost -gt 0) {
            Add-Gold (-$goldLost)
            Add-FloatText $h.x ($script:GroundY - 46) ("-$goldLost GOLD") ('tomato')
        }
        Add-FloatText $h.x ($script:GroundY - 40) "K.O." ('red')
    }
}

function Update-Hero([double]$dt) {
    $h = $script:Hero
    $h.cd -= $dt
    if ($h.hurtT -gt 0) { $h.hurtT -= $dt }
    if ($h.action -eq 'Dead') {
        $h.reviveT -= $dt
        $h.actT += $dt
        if ($h.reviveT -le 0) {
            $h.action = 'Idle'; $h.actT = 0
            $h.hp = $h.maxHp
            Add-Ring $h.x ($script:GroundY - 16)
            Add-FloatText $h.x ($script:GroundY - 40) "REVIVED" ('green')
        }
        return
    }

    $target = $null
    $best = [double]::MaxValue
    foreach ($m in $script:Monsters) {
        if ($m.action -eq 'Die') { continue }
        $d = [math]::Abs($m.x - $h.x)
        if ($d -lt $best) { $best = $d; $target = $m }
    }

    if ($null -eq $target) {
        if ([math]::Abs($h.wanderX - $h.x) -lt 6 -or $h.wanderT -le 0) {
            $maxW = [math]::Max(20, $script:WorldW - 10)
            $minW = [math]::Min(10, [int]($maxW / 2))
            if ($minW -ge $maxW) { $minW = 0; $maxW = [math]::Max(1, $script:WorldW) }
            $h.wanderX = Get-Random -Minimum $minW -Maximum ($maxW + 1)
            $h.wanderT = 4.0
        }
        $h.wanderT -= $dt
        $dir = [math]::Sign($h.wanderX - $h.x)
        if ($dir -ne 0) {
            $h.face = $dir
            $h.x += $dir * $h.speed * [double]$script:Cfg['speed_mult'] * $dt
            Set-Action $h 'Run'
        } else {
            Set-Action $h 'Idle'
        }
    } elseif ($best -gt $h.range) {
        $dir = [math]::Sign($target.x - $h.x)
        $h.face = $dir
        $h.x += $dir * $h.speed * [double]$script:Cfg['speed_mult'] * $dt
        Set-Action $h 'Run'
    } else {
        $h.face = [math]::Sign($target.x - $h.x)
        if ($h.cd -le 0) {
            $h.cd = $h.cooldown
            $h.swing++
            Set-Action $h 'Attack'
            if ($h.attackType -eq 'range') {
                # Tuong tam xa (range): Ban projectile bay toi muc tieu
                $heroY = Get-EntityProjectileY 'Hero'
                $targetY = Get-EntityProjectileY ([string]$target.id) ([double]$target.flyH)
                $vx = $target.x - $h.x
                $vy = $targetY - $heroY
                $len = [math]::Sqrt($vx * $vx + $vy * $vy)
                if ($len -lt 1) { $len = 1 }
                $sp = $h.projSpeed
                $isCrit = (Get-Random -Minimum 0.0 -Maximum 1.0) -lt $h.crit
                $raw = [double]$h.dmg
                if ($isCrit) { $raw *= 2 }
                $sdmg = [int][math]::Max(1, [math]::Ceiling($raw))
                $script:Shots.Add(@{
                    x = [float]$h.x; y = [float]$heroY
                    vx = [float]($vx / $len * $sp); vy = [float]($vy / $len * $sp)
                    target = $target; dmg = $sdmg; crit = $isCrit; life = 2.5
                    owner = 'hero'; spriteId = 'Hero'; face = if ($vx -ge 0) { 1 } else { -1 }; speed = $sp
                })
            } else {
                # Tuong can chien (melee): Danh chem truc tiep, tuyet doi KHONG co projectile
                $isCrit = (Get-Random -Minimum 0.0 -Maximum 1.0) -lt $h.crit
                $raw = [double]$h.dmg
                if ($isCrit) { $raw *= 2 }
                $hitDmg = [int][math]::Max(1, $raw - [double]$target.dfn)
                $target.hp -= $hitDmg
                Add-Spark $target.x ($script:GroundY - $script:SpriteH / 2 - [float]$target.flyH)
                Add-FloatText $target.x ($script:GroundY - $script:SpriteH - 8 - [float]$target.flyH) ($(if ($isCrit) { "-$hitDmg!" } else { "-$hitDmg" })) $(if ($isCrit) { 'yellow' } else { 'white' })
                $target.atkT = 0.4
                if ($target.hp -le 0) { Kill-Monster $target }
            }
        }
        if ($h.action -ne 'Attack') { Set-Action $h 'Idle' }
    }

    if ($h.x -lt 8) { $h.x = 8 }
    if ($h.x -gt $script:WorldW - 8) { $h.x = $script:WorldW - 8 }
    $h.actT += $dt
}

function Update-MonsterChase {
    param(
        [hashtable]$monster,
        [hashtable]$hero,
        [double]$dt,
        [double]$speedMult,
        [bool]$ignoreRange = $false
    )
    $dx = [double]$hero.x - [double]$monster.x
    $ad = [math]::Abs($dx)
    if (-not $ignoreRange -and $ad -le [double]$monster.range) {
        return $false
    }
    $dir = [math]::Sign($dx)
    if ($dir -eq 0) {
        return $false
    }
    $monster.x += $dir * [double]$monster.speed * $speedMult * $dt
    return $true
}

function Should-SuppressMonsterCombat([hashtable]$hero) {
    return $null -ne $hero -and $hero.action -eq 'Dead'
}

function Update-Monsters([double]$dt) {
    $toRemove = @()
    foreach ($m in $script:Monsters) {
        $m.actT += $dt
        if ($m.action -eq 'Die') {
            $m.dieT -= $dt
            if ($m.dieT -le 0) { $toRemove += $m }
            continue
        }
        if ($m.atkT -gt 0) { $m.atkT -= $dt }
        $m.cd -= $dt
        $h = $script:Hero
        if (Should-SuppressMonsterCombat $h) {
            Update-MonsterChase -monster $m -hero $h -dt $dt -speedMult 1.0 -ignoreRange $true | Out-Null
            Set-Action $m 'Move'
            $m.phase += $dt * 5
            continue
        }
        if (Update-MonsterChase -monster $m -hero $h -dt $dt -speedMult 1.0) {
            Set-Action $m 'Move'
            $m.phase += $dt * 5
        } else {
            Set-Action $m 'Atk'
            if ($m.cd -le 0) {
                $m.cd = $m.cooldown
                $m.atkT = 0.4
                if ($m.attackType -eq 'range') {
                    $heroY = Get-EntityProjectileY 'Hero'
                    $monsterY = Get-EntityProjectileY ([string]$m.id) ([double]$m.flyH)
                    $vx = $h.x - $m.x
                    $vy = $heroY - $monsterY
                    $len = [math]::Sqrt($vx * $vx + $vy * $vy)
                    if ($len -lt 1) { $len = 1 }
                    $sp = $m.projSpeed
                    $script:Shots.Add(@{
                        x = [float]$m.x; y = [float]$monsterY
                        vx = [float]($vx / $len * $sp); vy = [float]($vy / $len * $sp)
                        target = $h; dmg = $m.dmg; crit = $false; life = 2.5
                        owner = 'enemy'; spriteId = [string]$m.id; face = if ($vx -ge 0) { 1 } else { -1 }; speed = $sp
                    })
                } else {
                    Damage-Hero $m.dmg
                    Add-Spark $h.x ($script:GroundY - $script:SpriteH / 2)
                }
            }
        }
    }
    foreach ($m in $toRemove) { $script:Monsters.Remove($m) | Out-Null }
}

function Update-Shots([double]$dt) {
    $toRemove = @()
    foreach ($s in $script:Shots) {
        $s.life -= $dt
        if ($s.life -le 0) { $toRemove += $s; continue }
        if (Should-DiscardInactiveShot $s) { $toRemove += $s; continue }
        $isEnemyShot = [string]$s.owner -eq 'enemy'
        $targetActive = $false
        if ($null -ne $s.target) {
            $targetActive = if ($isEnemyShot) { $s.target.action -ne 'Dead' } else { $s.target.action -ne 'Die' }
        }
        if ($targetActive) {
            $targetId = if ($isEnemyShot) { 'Hero' } else { [string]$s.target.id }
            $tx = $s.target.x
            $ty = Get-EntityProjectileY $targetId ([double]$s.target.flyH)
            $dx = $tx - $s.x; $dy = $ty - $s.y
            $len = [math]::Sqrt($dx * $dx + $dy * $dy)
            $sp = [double]$s.speed
            if ($sp -le 0) { $sp = [double]$script:Hero.projSpeed }
            if ($len -lt 1) { $len = 1 }
            $s.vx = [float]($dx / $len * $sp); $s.vy = [float]($dy / $len * $sp)
        }
        $s.x += $s.vx * $dt; $s.y += $s.vy * $dt
        $hit = $false
        $targetActive = $false
        if ($null -ne $s.target) {
            $targetActive = if ($isEnemyShot) { $s.target.action -ne 'Dead' } else { $s.target.action -ne 'Die' }
        }
        if ($targetActive) {
            $targetId = if ($isEnemyShot) { 'Hero' } else { [string]$s.target.id }
            $tx = $s.target.x
            $ty = Get-EntityProjectileY $targetId ([double]$s.target.flyH)
            $dd = [math]::Sqrt(([math]::Pow($tx - $s.x, 2)) + [math]::Pow($ty - $s.y, 2))
            if ($dd -le 8) { $hit = $true }
        }
        if ($s.x -lt -20 -or $s.x -gt $script:WorldW + 20) { $hit = $true }
        if ($hit) {
            Add-Boom $s.x $s.y ([string]$s.spriteId) ([int]$s.face)
            if ($targetActive) {
                if ($isEnemyShot) {
                    Damage-Hero ([int][math]::Max(1, [double]$s.dmg))
                } else {
                    $hitDmg = [int][math]::Max(1, [double]$s.dmg - [double]$s.target.dfn)
                    $s.target.hp -= $hitDmg
                    Add-FloatText $s.target.x ($script:GroundY - $targetH - 8 - [float]$s.target.flyH) ($(if ($s.crit) { "-$hitDmg!" } else { "-$hitDmg" })) $(if ($s.crit) { 'yellow' } else { 'cyan' })
                    if ($s.target.hp -le 0) { Kill-Monster $s.target }
                }
            }
            $toRemove += $s
        }
    }
    foreach ($s in $toRemove) { $script:Shots.Remove($s) | Out-Null }
}

function Update-Fx([double]$dt) {
    $t1 = @(); foreach ($t in $script:Texts) { $t.life -= $dt; $t.y -= 28 * $dt; if ($t.life -le 0) { $t1 += $t } }
    foreach ($t in $t1) { $script:Texts.Remove($t) | Out-Null }
    $s1 = @(); foreach ($s in $script:Sparks) { $s.t += $dt; if ($s.t -gt 0.25) { $s1 += $s } }
    foreach ($s in $s1) { $script:Sparks.Remove($s) | Out-Null }
    $b1 = @(); foreach ($b in $script:Booms) { $b.t += $dt; if ($b.t -gt 0.3) { $b1 += $b } }
    foreach ($b in $b1) { $script:Booms.Remove($b) | Out-Null }
    $r1 = @(); foreach ($r in $script:Rings) { $r.t += $dt; if ($r.t -gt 0.6) { $r1 += $r } }
    foreach ($r in $r1) { $script:Rings.Remove($r) | Out-Null }
}

function Get-SpawnInterval {
    $base = Get-CfgNum $script:Cfg 'spawn_interval' 3.0
    $min = Get-CfgNum $script:Cfg 'spawn_interval_min' 1.2
    $shrink = Get-CfgNum $script:Cfg 'spawn_shrink_per_level' 0.05
    $lvl = if ($null -ne $script:Hero) { [int]$script:Hero.level } else { 1 }
    return [math]::Max($min, $base - (($lvl - 1) * $shrink))
}

function Update-World([double]$dt) {
    $script:Skill.cd = [math]::Max(0.0, [double]$script:Skill.cd - $dt)
    if ($script:RestMode) {
        # Hero placed at left corner in Idle state
        $script:Hero.x = 24.0
        $script:Hero.face = 1
        if ($script:Hero.action -ne 'Idle') { Set-Action $script:Hero 'Idle' }
        $script:Hero.actT += $dt
        
        # Regenerate 3% max HP per second
        if ($script:Hero.hp -lt $script:Hero.maxHp) {
            $heal = [double]$script:Hero.maxHp * 0.03 * $dt
            $script:Hero.hp = [math]::Min([double]$script:Hero.maxHp, $script:Hero.hp + $heal)
        }
        
        Update-Fx $dt
        return
    }

    Spawn-Bosses
    $script:SpawnT -= $dt
    if ($script:SpawnT -le 0) {
        $interval = Get-SpawnInterval
        $script:SpawnT = $interval * (0.75 + (Get-Random -Minimum 0 -Maximum 100) / 200.0)
        if ($script:Monsters.Count -lt [int]$script:Cfg['max_monsters']) { Spawn-Monster }
    }
    Update-Hero $dt
    Update-Monsters $dt
    Update-Shots $dt
    Update-Loots $dt
    Update-Fx $dt
}

$script:FontSmall = New-Object Drawing.Font 'Consolas', 8, ([Drawing.FontStyle]::Bold)
$script:FmtCenter = New-Object Drawing.StringFormat
$script:FmtCenter.Alignment = [Drawing.StringAlignment]::Center
$script:Brushes = @{
    white = New-Object Drawing.SolidBrush ([Drawing.Color]::White)
    gold = New-Object Drawing.SolidBrush ([Drawing.Color]::Gold)
    tomato = New-Object Drawing.SolidBrush ([Drawing.Color]::Tomato)
    cyan = New-Object Drawing.SolidBrush ([Drawing.Color]::Cyan)
    yellow = New-Object Drawing.SolidBrush ([Drawing.Color]::Yellow)
    green = New-Object Drawing.SolidBrush ([Drawing.Color]::LightGreen)
    red = New-Object Drawing.SolidBrush ([Drawing.Color]::Red)
    barbg = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(40, 40, 48))
    barhp = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(90, 220, 90))
    baryl = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(240, 210, 80))
    barrd = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(230, 70, 60))
    floor = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(58, 62, 74))
    floorline = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(88, 94, 110))
}
$script:PenGold = New-Object Drawing.Pen ([Drawing.Color]::Gold)
$script:TimeAccum = 0.0

function Get-HeroFrame {
    $h = $script:Hero
    $spr = $script:Sprites['Hero']
    $group = $null; $fps = 4; $loop = $true
    switch ($h.action) {
        'Run'    { $group = $spr.Run; $fps = 10 }
        'Attack' { $group = $spr.Atk; $fps = 14; $loop = $false }
        'Dead'   { $group = $spr.Dead; $fps = 6; $loop = $false }
        default  { $group = $spr.Idle; $fps = 4 }
    }
    if ($null -eq $group -or $group.Count -eq 0) { return $null }
    if ($loop) { $idx = [int][math]::Floor($h.actT * $fps) % $group.Count }
    else { $idx = [int][math]::Floor($h.actT * $fps); if ($idx -ge $group.Count) { $idx = $group.Count - 1 } }
    return $group[$idx]
}

function Get-MonsterFrame($m) {
    $spr = $script:Sprites[$m.id]
    if ($null -eq $spr) { return $null }
    $group = $null; $fps = 8; $loop = $true
    if ($m.action -eq 'Die') { $group = $spr.Die; $loop = $false }
    elseif ($m.atkT -gt 0) { $group = $spr.Atk; $loop = $false }
    else { $group = $spr.Move }
    if ($null -eq $group -or $group.Count -eq 0) { return $null }
    if ($loop) { $idx = [int][math]::Floor($m.actT * $fps) % $group.Count }
    else { $idx = [int][math]::Floor($m.actT * $fps); if ($idx -ge $group.Count) { $idx = $group.Count - 1 } }
    return $group[$idx]
}

function Draw-Entity($g, $pair, [float]$x, [float]$bottomY, [int]$face, [double]$drawScale = 1.0) {
    $bm = if ($face -ge 0) { $pair.R } else { $pair.L }
    $renderScale = Get-EffectiveSpriteScale -bitmap $bm -requestedScale $drawScale
    $drawSize = Get-ScaledSpriteSize -bitmap $bm -scale $renderScale
    $drawW = $drawSize.Width
    $drawH = $drawSize.Height
    $dx = [float]([math]::Round($x - $drawW / 2))
    $dy = [float]([math]::Round($bottomY - $drawH))
    $g.DrawImage($bm, $dx, $dy, $drawW, $drawH)
}

function Get-EffectiveSpriteScale([Drawing.Bitmap]$bitmap, [double]$requestedScale) {
    $safeScale = [double][math]::Max(0.1, $requestedScale)
    if ($null -eq $bitmap) { return $safeScale }

    $taskbarHeight = [double]$script:TaskbarH
    if ($taskbarHeight -le 0) {
        try { $taskbarHeight = [double](Get-TaskbarRect).TaskbarH } catch { $taskbarHeight = 40.0 }
    }
    $availableHeight = [double][math]::Max(1.0, $taskbarHeight - 8.0)
    $maxScale = $availableHeight / [double][math]::Max(1, $bitmap.Height)
    return [double][math]::Min($safeScale, $maxScale)
}

function Get-ScaledSpriteSize([Drawing.Bitmap]$bitmap, [double]$scale) {
    $safeScale = [double][math]::Max(0.1, $scale)
    return @{
        Width = [int][math]::Max(1, [math]::Round($bitmap.Width * $safeScale))
        Height = [int][math]::Max(1, [math]::Round($bitmap.Height * $safeScale))
    }
}

function New-TrayIcon {
    $menu = New-Object Windows.Forms.ContextMenuStrip
    $menu.Renderer = New-Object Windows.Forms.ToolStripProfessionalRenderer(
        (New-Object Windows.Forms.ProfessionalColorTable)
    )

    $miHub = New-Object Windows.Forms.ToolStripMenuItem 'Game Hub'
    $miPause = New-Object Windows.Forms.ToolStripMenuItem 'Pause (Ctrl+Shift+H)'
    $miRest = New-Object Windows.Forms.ToolStripMenuItem 'Rest / Camp (Ctrl+Shift+J)'
    $miSkill = New-Object Windows.Forms.ToolStripMenuItem 'Nova Shot (Ctrl+Shift+K)'
    $miSep = New-Object Windows.Forms.ToolStripSeparator
    $miExit = New-Object Windows.Forms.ToolStripMenuItem 'Exit (Ctrl+Shift+G)'
    $menu.Items.AddRange(@($miHub, $miPause, $miRest, $miSkill, $miSep, $miExit))

    $miHub.add_Click({
        $hubPath = Join-Path $script:DataRoot 'hub.html'
        if (Test-Path -LiteralPath $hubPath) { Start-Process -FilePath $hubPath }
    })
    $miPause.add_Click({ Toggle-Pause })
    $miRest.add_Click({ Toggle-Rest })
    $miSkill.add_Click({ Cast-Skill })
    $miExit.add_Click({ Fast-Exit })

    $tray = New-Object Windows.Forms.NotifyIcon
    $tray.Icon = [Drawing.SystemIcons]::Application
    $tray.Text = 'Taskbar Hero'
    $tray.ContextMenuStrip = $menu
    $tray.Visible = $true
    $tray.add_DoubleClick({
        $hubPath = Join-Path $script:DataRoot 'hub.html'
        if (Test-Path -LiteralPath $hubPath) { Start-Process -FilePath $hubPath }
    })

    $script:Tray = $tray
    $script:TrayMenu = $menu
    $script:MiPause = $miPause
    $script:MiRest = $miRest
}

function Draw-HealthBar($g, [float]$cx, [float]$topY, [float]$pct) {
    $w = 17.0; $h = 2.0
    $x = $cx - $w / 2
    $g.FillRectangle($script:Brushes.barbg, $x, $topY, $w, $h)
    if ($pct -gt 0.5) { $b = $script:Brushes.barhp } elseif ($pct -gt 0.25) { $b = $script:Brushes.baryl } else { $b = $script:Brushes.barrd }
    if ($pct -lt 0) { $pct = 0 }
    $g.FillRectangle($b, $x, $topY, $w * $pct, $h)
}

function Draw-World($g) {
    $g.FillRectangle((New-Object Drawing.SolidBrush $script:Magenta), 0, 0, $script:WorldW, $script:WorldH)
    $g.FillRectangle($script:Brushes.floor, 0, $script:WorldH - 4, $script:WorldW, 4)
    $g.FillRectangle($script:Brushes.floorline, 0, $script:WorldH - 4, $script:WorldW, 1)

    foreach ($m in $script:Monsters) {
        $frame = Get-MonsterFrame $m
        if ($null -ne $frame) {
            $sprite = $script:Sprites[[string]$m.id]
            $displayScale = Get-EffectiveSpriteScale -bitmap $frame.R -requestedScale (Get-SpriteDisplayScale $sprite)
            $bob = 0.0
            if ($m.flyH -gt 0) { $bob = [math]::Sin($m.phase) * 2 }
            $face = [math]::Sign($script:Hero.x - $m.x)
            $bottom = $script:GroundY - [float]$m.flyH + [float]$bob
            Draw-Entity $g $frame $m.x $bottom $face $displayScale
            if ($m.action -ne 'Die') {
                Draw-HealthBar $g $m.x ($bottom - $frame.R.Height * $displayScale - 4) ($m.hp / $m.maxHp)
            }
        }
    }

    foreach ($s in $script:Shots) {
        $source = $script:Sprites[[string]$s.spriteId]
        $frames = if ($null -ne $source) { @($source.Projectile) } else { @() }
        if ($null -ne $frames -and $frames.Count -gt 0) {
            $pair = $frames[[int][math]::Floor($script:TimeAccum * 10) % $frames.Count]
            $f = if ($s.vx -ge 0) { $pair.R } else { $pair.L }
            $drawScale = Get-EffectiveSpriteScale -bitmap $f -requestedScale (Get-SpriteDisplayScale $source)
            $drawW = [int][math]::Max(1, [math]::Round($f.Width * $drawScale))
            $drawH = [int][math]::Max(1, [math]::Round($f.Height * $drawScale))
            $g.DrawImage($f, [float]($s.x - $drawW / 2), [float]($s.y - $drawH / 2), $drawW, $drawH)
        }
    }

    $h = $script:Hero
    $frame = Get-HeroFrame
    if ($null -ne $frame) {
        $useHurt = $false
        if ($h.hurtT -gt 0 -and $h.action -ne 'Dead') {
            if ([int][math]::Floor($script:TimeAccum * 12) % 2 -eq 0) { $useHurt = $true }
        }
        $drawPair = $frame
        if ($useHurt -and $null -ne $script:Sprites['Hero'].Hurt) { $drawPair = $script:Sprites['Hero'].Hurt }
        $heroDisplayScale = Get-EffectiveSpriteScale -bitmap $drawPair.R -requestedScale (Get-SpriteDisplayScale $script:Sprites['Hero'])
        Draw-Entity $g $drawPair $h.x $script:GroundY $h.face $heroDisplayScale
        if ($h.action -ne 'Dead') {
            Draw-HealthBar $g $h.x ($script:GroundY - $frame.R.Height * $heroDisplayScale - 5) ($h.hp / $h.maxHp)
            $pipBrush = if ($script:Skill.cd -le 0.0) { $script:Brushes.baryl } else { $script:Brushes.barbg }
            $g.FillRectangle($pipBrush, [float]($h.x - 8), [float]($script:GroundY - $frame.R.Height * $heroDisplayScale - 9), 16.0, 2.0)
        }
    }

    foreach ($sp in $script:Sparks) {
        $frames = $script:Sprites['Spark']
        if ($null -ne $frames -and $frames.Count -gt 0) {
            $idx = [int][math]::Floor(($sp.t / 0.25) * $frames.Count)
            if ($idx -ge $frames.Count) { $idx = $frames.Count - 1 }
            $f = $frames[$idx]
            $drawScale = Get-EffectiveSpriteScale -bitmap $f -requestedScale (Get-SpriteDisplayScale $script:Sprites['Hero'])
            $drawW = [int][math]::Max(1, [math]::Round($f.Width * $drawScale))
            $drawH = [int][math]::Max(1, [math]::Round($f.Height * $drawScale))
            $g.DrawImage($f, [float]($sp.x - $drawW / 2), [float]($sp.y - $drawH / 2), $drawW, $drawH)
        }
    }
    foreach ($b in $script:Booms) {
        $source = $script:Sprites[[string]$b.spriteId]
        $frames = if ($null -ne $source) { @($source.Impact) } else { @() }
        if ($null -ne $frames -and $frames.Count -gt 0) {
            $idx = [int][math]::Floor(($b.t / 0.3) * $frames.Count)
            if ($idx -ge $frames.Count) { $idx = $frames.Count - 1 }
            $pair = $frames[$idx]
            $f = if ($b.face -ge 0) { $pair.R } else { $pair.L }
            $drawScale = Get-EffectiveSpriteScale -bitmap $f -requestedScale (Get-SpriteDisplayScale $source)
            $drawW = [int][math]::Max(1, [math]::Round($f.Width * $drawScale))
            $drawH = [int][math]::Max(1, [math]::Round($f.Height * $drawScale))
            $g.DrawImage($f, [float]($b.x - $drawW / 2), [float]($b.y - $drawH / 2), $drawW, $drawH)
        }
    }
    foreach ($r in $script:Rings) {
        $rad = 4 + $r.t * 30
        $g.DrawEllipse($script:PenGold, [float]($r.x - $rad), [float]($r.y - $rad / 2), [float](2 * $rad), [float]$rad)
    }

    foreach ($t in $script:Texts) {
        $g.DrawString($t.text, $script:FontSmall, $script:Brushes[$t.color], (New-Object Drawing.PointF $t.x, $t.y), $script:FmtCenter)
    }
}

function Toggle-Pause {
    $script:Paused = -not $script:Paused
    if ($script:Paused) {
        if ($null -ne $script:MiPause) { $script:MiPause.Text = 'Resume (Ctrl+Shift+H)' }
        Add-FloatText $script:Hero.x ($script:GroundY - 36) "PAUSED" ('yellow')
    } else {
        if ($null -ne $script:MiPause) { $script:MiPause.Text = 'Pause (Ctrl+Shift+H)' }
        Add-FloatText $script:Hero.x ($script:GroundY - 36) "RESUMED" ('green')
    }
}

function Toggle-Rest {
    $script:RestMode = -not $script:RestMode
    if ($script:RestMode) {
        if ($null -ne $script:MiRest) { $script:MiRest.Text = 'Resume Battle (Ctrl+Shift+J)' }
        $script:Hero.x = 24.0
        $script:Hero.face = 1
        Set-Action $script:Hero 'Idle'
        $script:Hero.actT = 0.0
        
        # All monsters, shots, effects disappear
        $script:Monsters.Clear()
        $script:Shots.Clear()
        $script:Sparks.Clear()
        $script:Booms.Clear()
        $script:Rings.Clear()
        
        Add-FloatText 28 ($script:GroundY - 36) "CAMP REST (+3% HP/s)" ('green')
    } else {
        if ($null -ne $script:MiRest) { $script:MiRest.Text = 'Rest / Camp (Ctrl+Shift+J)' }
        $script:SpawnT = 0.3
        Add-FloatText $script:Hero.x ($script:GroundY - 36) "BATTLE RESUMED!" ('yellow')
    }
}

function Cast-Skill {
    if ($script:Paused) { return }
    if ($script:RestMode) { return }
    $h = $script:Hero
    if ($null -eq $h -or $h.action -eq 'Dead') { return }
    if ([double]$script:Skill.cd -gt 0.0) { return }
    $skillCfg = @{}
    if ($script:Cfg['base_hero'] -is [System.Collections.IDictionary] -and $script:Cfg['base_hero']['skill'] -is [System.Collections.IDictionary]) {
        $skillCfg = $script:Cfg['base_hero']['skill']
    }
    $mult = Get-CfgNum $skillCfg 'damage_mult' 5.0
    $radius = Get-CfgNum $skillCfg 'radius' 140.0
    $script:Skill.cd = Get-CfgNum $skillCfg 'cooldown' 12.0
    Add-Ring $h.x ($script:GroundY - 16)
    foreach ($m in @($script:Monsters)) {
        if ($m.action -eq 'Die') { continue }
        if ([math]::Abs([double]$m.x - [double]$h.x) -gt $radius) { continue }
        $hitDmg = [int][math]::Max(1, [math]::Ceiling([double]$h.dmg * $mult) - [int]$m.dfn)
        $m.hp -= $hitDmg
        Add-Spark $m.x ($script:GroundY - $script:SpriteH / 2 - [float]$m.flyH)
        Add-FloatText $m.x ($script:GroundY - $script:SpriteH - 8 - [float]$m.flyH) "-$hitDmg!" ('yellow')
        if ($m.hp -le 0) { Kill-Monster $m }
    }
}

function Fast-Exit {
    try {
        [void][Native]::UnregisterHotKey($script:Form.Handle, 1)
        [void][Native]::UnregisterHotKey($script:Form.Handle, 2)
        [void][Native]::UnregisterHotKey($script:Form.Handle, 3)
        [void][Native]::UnregisterHotKey($script:Form.Handle, 4)
        if ($null -ne $script:HotkeyFilter) { [Windows.Forms.Application]::RemoveMessageFilter($script:HotkeyFilter) }
    } catch {}
    if ($null -ne $script:Tray) {
        $script:Tray.Visible = $false
        $script:Tray.Dispose()
        $script:Tray = $null
    }
    if ($null -ne $script:TrayMenu) {
        $script:TrayMenu.Dispose()
        $script:TrayMenu = $null
    }
    Flush-SaveGame
    if ($null -ne $script:Form) { $script:Form.Close() }
}

try {
    try { [void][Native]::SetProcessDPIAware() } catch {}
    $createdNewInstance = $false
    $script:InstanceMutex = New-Object System.Threading.Mutex(
        $true,
        'Local\TaskbarHeroGame',
        [ref]$createdNewInstance
    )
    if (-not $createdNewInstance) {
        return
    }

    Reset-ErrLog
    $script:Cfg = Normalize-Config (Load-Config)
    $script:Save = Initialize-SaveGame
    Build-AllSprites
    Init-World
    $script:Form = New-MainForm
    New-TrayIcon
    $form = $script:Form
    $form.Add_Paint({
        param($sender, $e)
        $g = $e.Graphics
        $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::NearestNeighbor
        $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::Half
        $g.TextRenderingHint = [Drawing.Text.TextRenderingHint]::SingleBitPerPixelGridFit
        Draw-World $g
    })

    $script:HotkeyFilter = New-Object HotkeyFilter
    $script:HotkeyFilter.OnExit = [Action]{ Fast-Exit }
    $script:HotkeyFilter.OnPause = [Action]{ Toggle-Pause }
    $script:HotkeyFilter.OnRest = [Action]{ Toggle-Rest }
    $script:HotkeyFilter.OnSkill = [Action]{ Cast-Skill }
    [Windows.Forms.Application]::AddMessageFilter($script:HotkeyFilter)

    # Register Hotkeys: ID 1 = Ctrl+Shift+G (Exit), ID 2 = Ctrl+Shift+H (Pause), ID 3 = Ctrl+Shift+J (Rest), ID 4 = Ctrl+Shift+K (Nova Shot)
    # MOD_CONTROL (0x0002) | MOD_SHIFT (0x0004) | MOD_NOREPEAT (0x4000) = 0x4006
    [void][Native]::RegisterHotKey($form.Handle, 1, 0x4006, 0x47)
    [void][Native]::RegisterHotKey($form.Handle, 2, 0x4006, 0x48)
    [void][Native]::RegisterHotKey($form.Handle, 3, 0x4006, 0x4A)
    [void][Native]::RegisterHotKey($form.Handle, 4, 0x4006, 0x4B)

    $script:Sw = [Diagnostics.Stopwatch]::StartNew()
    $timer = New-Object Windows.Forms.Timer
    $timer.Interval = 33
    $timer.Add_Tick({
        $dt = $script:Sw.Elapsed.TotalSeconds
        $script:Sw.Restart()
        if ($dt -gt 0.1) { $dt = 0.1 }
        $script:TimeAccum += $dt
        if (-not $script:Paused) { Update-World $dt }
        $script:Form.Invalidate()
        $script:TickCount++
        if (($script:TickCount % 300) -eq 0) { Flush-SaveGame }
        Keep-TopMost $script:Form.Handle
        if (($script:TickCount % 60) -eq 0) {
            $tb = Get-TaskbarRect
            if ($tb.W -ne $script:WorldW -or $tb.H -ne $script:WorldH -or $script:Form.Left -ne $tb.X -or $script:Form.Top -ne $tb.Y) {
                $script:WorldW = $tb.W; $script:WorldH = $tb.H; $script:TaskbarH = $tb.TaskbarH
                $script:GroundY = $tb.H - 4
                $script:Form.Bounds = New-Object Drawing.Rectangle $tb.X, $tb.Y, $tb.W, $tb.H
            }
        }
    })
    $script:TickCount = 0

    $timer.Start()
    $form.Show()
    [void][Windows.Forms.Application]::Run($form)
    $timer.Stop()
    if ($null -ne $script:Tray) {
        $script:Tray.Visible = $false
        $script:Tray.Dispose()
        $script:Tray = $null
    }
    if ($null -ne $script:TrayMenu) {
        $script:TrayMenu.Dispose()
        $script:TrayMenu = $null
    }
    try {
        [void][Native]::UnregisterHotKey($form.Handle, 1)
        [void][Native]::UnregisterHotKey($form.Handle, 2)
        [void][Native]::UnregisterHotKey($form.Handle, 3)
        [void][Native]::UnregisterHotKey($form.Handle, 4)
        if ($null -ne $script:HotkeyFilter) { [Windows.Forms.Application]::RemoveMessageFilter($script:HotkeyFilter) }
    } catch {}
} catch {
    Write-ErrLog $_
} finally {
    if ($null -ne $script:InstanceMutex -and $createdNewInstance) {
        try { $script:InstanceMutex.ReleaseMutex() } catch {}
        $script:InstanceMutex.Dispose()
        $script:InstanceMutex = $null
    }
}
