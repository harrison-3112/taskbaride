# Fix Top 3 Boredom Issues — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or execute inline task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Hiện thực spec `docs/superpowers/specs/2026-08-30-fix-top3-boredom-design.md` (v2): save.json riêng, gold faucet + hub trang bị, Nova Shot AoE, boss respawn theo tier, chết mất 20% vàng + hồi sinh theo level, spawn curve.

**Architecture:** Engine PowerShell WinForms 1 file (`taskbar_game.ps1`) + 2 web UI tĩnh (`hub.html`, `editor.html`) + data (`config.json`, mới: `save.json`). Save state tách khỏi config: engine là nguồn ghi chính (throttle 10s), hub ghi save.json qua File System Access API, editor tiếp tục làm config.json. Mọi field mới có fallback trong code nên config.json cũ vẫn chạy.

**Tech Stack:** Windows PowerShell 5.1 (game chạy qua `powershell.exe` — xem `start_hidden.vbs:3`), WinForms/GDI+, HTML/JS thuần.

**Về kiểm thử:** Project KHÔNG có test framework. Chiến lược: (1) script `verify.ps1` kiểm syntax PS + JSON sau mỗi task, (2) chạy game thật + kịch bản kiểm thủ công, (3) kiểm `error.log` sạch. Không có git trong folder → Task 0 khởi tạo.

---

### Task 0: Khởi tạo git + script verify

**Files:**
- Create: `verify.ps1`

- [ ] **Step 0.1: Khởi tạo git**

```powershell
cd C:\Users\PC\Downloads\taskbar
git init
git add -A
git commit -m "chore: baseline before top3-boredom fixes"
```
Expected: commit thành công (nếu `git` không tồn tại → dừng, báo user).

- [ ] **Step 0.2: Tạo `verify.ps1`**

```powershell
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
```

- [ ] **Step 0.3: Chạy verify lần đầu**

Run: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\verify.ps1`
Expected: `SYNTAX OK` + `JSON OK: config.json` + `JSON ABSENT: save.json`.

- [ ] **Step 0.4: Commit**

```powershell
git add verify.ps1
git commit -m "chore: add verify script"
```

---

### Task 1: Engine — save.json là nguồn save (S1-2)

**Files:**
- Modify: `taskbar_game.ps1` (các vị trí ghi rõ bên dưới)

- [ ] **Step 1.1: Khai báo biến save — thêm NGAY SAU dòng 6 (`$script:LogPath = ...`)**

```powershell
$script:SavePath = Join-Path $script:DataRoot 'save.json'
$script:SaveDirty = $false
```

- [ ] **Step 1.2: Thêm 4 hàm save — chèn NGAY SAU hàm `Save-Config` (sau dòng 282)**

```powershell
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
```

- [ ] **Step 1.3: Gọi Initialize-SaveGame trong main block — dòng 1789-1792, đổi thành**

```powershell
    Reset-ErrLog
    $script:Cfg = Normalize-Config (Load-Config)
    $script:Save = Initialize-SaveGame
    Build-AllSprites
    Init-World
```

- [ ] **Step 1.4: `Get-HeroStats` đọc equipped từ save — thay dòng 823**

Old: `$eq = if ($cfg['equipped_items'] -is [System.Collections.IDictionary]) { $cfg['equipped_items'] } else { @{} }`
New:
```powershell
    $eq = if ($script:Save -is [System.Collections.IDictionary] -and $script:Save['equipped_items'] -is [System.Collections.IDictionary]) { $script:Save['equipped_items'] } else { @{} }
```

- [ ] **Step 1.5: `Init-World` seed level/exp/kills từ save — thay dòng 877-879**

Old:
```powershell
    $script:SpawnT = 1.0
    $script:KillCount = 0
    $script:BossSpawned = @{}
```
New:
```powershell
    $script:SpawnT = 1.0
    $saveHero = if ($script:Save -is [System.Collections.IDictionary] -and $script:Save['hero'] -is [System.Collections.IDictionary]) { $script:Save['hero'] } else { @{} }
    $script:KillCount = [int](Get-CfgNum $saveHero 'kills' 0)
    $heroLevel = [int](Get-CfgNum $saveHero 'level' 1)
    $heroExp = [int](Get-CfgNum $saveHero 'exp' 0)
    $script:BossSpawned = @{}
```
Và trong hashtable `$script:Hero = @{ ... }` (dòng 887-893) thay dòng `level = 1; exp = 0; expNext = [int]$script:Cfg['exp_base']` bằng:
```powershell
        level = $heroLevel; exp = $heroExp
        expNext = [int][math]::Ceiling([double]$script:Cfg['exp_base'] * [math]::Pow([double]$script:Cfg['exp_growth'], [math]::Max(0, $heroLevel - 1)))
```

- [ ] **Step 1.6: `Collect-LootItem` ghi vào save — thay toàn bộ hàm (dòng 1145-1163)**

```powershell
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
```

- [ ] **Step 1.7: Timer flush ~10s — trong `$timer.Add_Tick` (dòng 1827), thêm ngay sau `$script:TickCount++`**

```powershell
        if (($script:TickCount % 300) -eq 0) { Flush-SaveGame }
```

- [ ] **Step 1.8: `Fast-Exit` flush — thêm ngay trước dòng `if ($null -ne $script:Form) { $script:Form.Close() }` (dòng 1774)**

```powershell
    Flush-SaveGame
```

- [ ] **Step 1.9: Verify**

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\verify.ps1
```
Expected: `SYNTAX OK`, `JSON OK: config.json`.
Backup config: `Copy-Item .\config.json .\config.json.bak`
Chạy game: `powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\taskbar_game.ps1` → chờ 15s → thoát bằng `Ctrl+Shift+G`.
Kiểm tra:
```powershell
powershell.exe -NoProfile -Command "if ((Get-Content .\error.log -Raw).Trim() -eq '# log') { 'LOG CLEAN' } else { Get-Content .\error.log }; Get-Content .\save.json -Raw"
```
Expected: `LOG CLEAN`; save.json có `gold` (≈100 migrate), `inventory` (~90 items migrate), `equipped_items`, `hero.level = 1`. `config.json` KHÔNG còn `gold`/`inventory`/`equipped_items`.
Chạy lại game lần 2 → thoát → save.json vẫn còn nguyên (không bị migrate lại).

- [ ] **Step 1.10: Commit**

```powershell
git add -A
git commit -m "feat(save): dedicated save.json with one-time migration from config.json"
```

> Ghi chú editor.html: KHÔNG đổi code. Editor mở được file .json bất kỳ qua nút 📂 — muốn sửa inventory/rename thì mở `save.json` (nó lưu lại đúng file đã mở qua file handle, `editor.html:652-666,765`).

---

### Task 2: Hub — đọc/ghi save.json (S1-2 phía UI)

**Files:**
- Modify: `hub.html`

- [ ] **Step 2.1: State mới — thêm ngay sau dòng 697 (`let isOpeningChest = false;`)**

```javascript
let loadedFile = 'save.json';
let saveFileHandle = null;

const SAVE_KEYS = ['gold', 'hero', 'inventory', 'equipped_items'];

async function fetchJson(name) {
  try {
    const res = await fetch(name);
    if (res.ok) return await res.json();
  } catch(e) {}
  return null;
}

function buildSavePayload() {
  const out = {};
  for (const k of SAVE_KEYS) out[k] = (cfg && cfg[k] !== undefined) ? cfg[k] : null;
  out.inventory = out.inventory || [];
  if (!out.equipped_items) out.equipped_items = { weapon:null, armor:null, accessory:null, relic:null };
  return out;
}

async function ensureSaveHandle() {
  if (saveFileHandle) return saveFileHandle;
  if (window.showSaveFilePicker) {
    try {
      saveFileHandle = await window.showSaveFilePicker({
        suggestedName: 'save.json',
        types: [{description: 'Save JSON', accept: {'application/json': ['.json']}}]
      });
      await saveLastHandle(saveFileHandle);
      return saveFileHandle;
    } catch(e) { return null; }
  }
  return null;
}
```

- [ ] **Step 2.2: Thay toàn bộ hàm `saveConfig` (dòng 1224-1241)**

```javascript
async function saveConfig() {
  if(!cfg) return;
  const payload = buildSavePayload();
  try {
    const handle = await ensureSaveHandle();
    if (handle) {
      const writable = await handle.createWritable();
      await writable.write(JSON.stringify(payload, null, 4));
      await writable.close();
      loadedFile = 'save.json';
      return;
    }
  } catch(e) {
    console.warn('Direct save.json write failed, using fallback download:', e);
  }
  const blob = new Blob([JSON.stringify(payload, null, 4)], {type:'application/json'});
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob); a.download = 'save.json';
  a.click(); URL.revokeObjectURL(a.href);
  toast('💾 Đã tải save.json — chép đè lên save.json trong folder game');
}
```
(Toàn bộ call site cũ `saveConfig()` trong `buyItem`/`sellItem`/`doGacha` giữ nguyên — giờ ghi save.json slice thay vì cả config.)

- [ ] **Step 2.3: Merge khi mở thủ công — trong `openConfigPicker` (sau dòng 1189 `cfg = JSON.parse(text);`)**

```javascript
      const base = await fetchJson('config.json');
      if (base) {
        for (const k of ['item_templates','monsters','bosses','heroes','base_hero','loot_system','exp_base','exp_growth']) {
          if (cfg[k] === undefined && base[k] !== undefined) cfg[k] = base[k];
        }
      }
```

- [ ] **Step 2.4: Startup auto-load cả 2 file — thay khối `window.addEventListener('DOMContentLoaded', ...)` (dòng 1275-1294)**

```javascript
window.addEventListener('DOMContentLoaded', async () => {
  // 1. Auto-load: config.json (templates) + save.json (save state) khi mở qua HTTP server
  const base = await fetchJson('config.json');
  const save = await fetchJson('save.json');
  if (base || save) {
    cfg = Object.assign({}, base || {}, save || {});
    loadedFile = save ? 'save.json' : 'config.json';
    normalizeConfig();
    showHub();
    toast('⚡ Auto-loaded ' + loadedFile);
    return;
  }

  // 2. Try IndexedDB handle
  const restored = await restoreLastConfig(false);
  if (!restored) {
    const handle = await getLastHandle();
    if(handle) $('#btnRestoreLast').style.display = 'inline-block';
  }
});
```

- [ ] **Step 2.5: Copy chữ — dòng 603 đổi thành**

```html
  <p>Welcome to the shop of the Hidden Merchant.<br>Open your game's <code>save.json</code> to begin trading.</p>
```

- [ ] **Step 2.6: Verify**

Mở `hub.html` trong Chrome/Edge (qua HTTP server hoặc file://). Expected: hub tự load; vàng/inventory hiển thị đúng giá trị trong save.json (từ Task 1). Bấm 🛒 BUY 1 item rẻ nhất → chọn save.json khi browser hỏi (lần đầu) → vàng trừ đúng; mở `save.json` thấy inventory tăng. Tab SELL bán 1 item → vàng +30%.
Kiểm tra `config.json` KHÔNG bị hub ghi đè (LastWriteTime không đổi).

- [ ] **Step 2.7: Commit**

```powershell
git add -A
git commit -m "feat(hub): read/write save.json only, merge templates from config.json"
```

---

### Task 3: Gold faucet (S1-1 phần engine)

**Files:**
- Modify: `taskbar_game.ps1`
- Modify: `config.json`

- [ ] **Step 3.1: config.json — thêm economy ngay sau dòng 227 (`"spawn_interval": 3,`)**

```json
    "economy": {
        "gold_per_exp": 0.2
    },
```

- [ ] **Step 3.2: Normalize-Config — chèn TRƯỚC `return $cfg` (dòng 274)**

```powershell
    if ($null -eq $cfg['economy'] -or $cfg['economy'] -isnot [System.Collections.IDictionary]) {
        $cfg['economy'] = @{}
    }
    $cfg['economy']['gold_per_exp'] = Get-CfgNum $cfg['economy'] 'gold_per_exp' 0.2
```

- [ ] **Step 3.3: Thêm `Add-Gold` — chèn ngay sau hàm `Flush-SaveGame` (Task 1)**

```powershell
function Add-Gold([double]$amount) {
    $script:Save['gold'] = [math]::Max(0.0, [double]$script:Save['gold'] + $amount)
    Mark-SaveDirty
}
```

- [ ] **Step 3.4: `Kill-Monster` — thay toàn bộ hàm (dòng 1214-1229)**

```powershell
function Kill-Monster($m) {
    $m.action = 'Die'; $m.actT = 0; $m.dieT = 0.55
    $script:KillCount++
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
```

- [ ] **Step 3.5: Verify**

`verify.ps1` → SYNTAX OK. Chạy game 60s giết ~15 quái → thoát → mở hub: vàng tăng ~(số kill × 5). Kill log: mỗi kill hiện "+5 G" style text. `save.json.gold` tăng.

- [ ] **Step 3.6: Commit**

```powershell
git add -A
git commit -m "feat(economy): gold faucet — kills award gold via economy.gold_per_exp"
```

---

### Task 4: Hub — panel "Trang bị đang sở hữu" (S1-1 phần UI)

**Files:**
- Modify: `hub.html`

- [ ] **Step 4.1: Tab button — chèn vào `.tab-row` (giữa dòng 642 và 643)**

```html
    <button class="tab-btn" data-tab="owned" onclick="switchTab('owned')">🎒 OWNED GEAR</button>
```

- [ ] **Step 4.2: Panel — chèn NGAY SAU thẻ đóng `</div>` của `panel-sell` (sau dòng 662)**

```html
  <!-- Panel: OWNED GEAR -->
  <div class="panel" id="panel-owned">
    <div class="panel-header">
      <h3>⚔️ ĐANG MẶC</h3>
      <span style="color:var(--muted);font-size:16px">Item đang mặc không bán được</span>
    </div>
    <div class="item-grid" id="equippedGrid"></div>
    <div class="panel-header" style="margin-top:12px">
      <h3>🎒 TRONG TÚI (<span id="ownedInvCount">0</span>)</h3>
      <span style="color:var(--gold);font-size:16px">Bán tại cửa hàng — 30% giá trị</span>
    </div>
    <div class="item-grid" id="ownedGrid"></div>
  </div>
```

- [ ] **Step 4.3: switchTab — thêm vào cuối hàm (dòng 849-850)**

```javascript
  if(tab === 'owned') renderOwnedGrid();
```

- [ ] **Step 4.4: Renderer — chèn ngay sau hàm `renderSellGrid` (sau dòng 955)**

```javascript
// ===== RENDER OWNED GEAR =====
function itemCardHtml(item, idx, equipped) {
  const rarity = item.rarity || 'common';
  let statsHtml = '';
  if(item.stats) {
    for(const [k, v] of Object.entries(item.stats)) {
      const display = v < 1 ? (v * 100).toFixed(0) + '%' : v;
      statsHtml += `<span class="stat-pill">+${display} ${k.toUpperCase()}</span>`;
    }
  }
  const slotInfo = SLOT_MAP[item.slot] || { name: item.slot, icon:'📦' };
  const iconSrc = getIconSrc(item.icon);
  const actionHtml = equipped
    ? `<span style="color:var(--cyan);font-weight:700">⚔️ ĐANG MẶC</span>`
    : `<button class="btn sell" onclick="sellItem(${idx}, ${calcSellPrice(item)})">💰 SELL</button>`;
  return `
    <div>
      <div class="item-header">
        <div class="item-icon-box">
          ${iconSrc ? `<img class="item-icon-img" src="${iconSrc}" alt="" onerror="this.outerHTML='<span style=&quot;font-size:22px&quot;>${slotInfo.icon}</span>'">` : `<span style="font-size:22px">${slotInfo.icon}</span>`}
        </div>
        <div style="flex:1;min-width:0">
          <div class="item-name">${esc(item.name)}</div>
          <div class="item-slot">${slotInfo.name} · <b style="color:var(--r-${rarity})">${rarity.toUpperCase()}</b></div>
        </div>
      </div>
      <div class="item-stats">${statsHtml}</div>
    </div>
    <div class="item-bottom">
      <span class="price-tag">🪙 ${equipped ? '—' : calcSellPrice(item)}</span>
      ${actionHtml}
    </div>`;
}

function renderOwnedGrid() {
  const eqGrid = $('#equippedGrid');
  const invGrid = $('#ownedGrid');
  const eq = cfg?.equipped_items || {};
  eqGrid.innerHTML = '';
  let eqCount = 0;
  for(const slot of ['weapon','armor','accessory','relic']) {
    const item = eq[slot];
    if(!item) continue;
    eqCount++;
    const card = document.createElement('div');
    card.className = `item-card r-${item.rarity || 'common'}`;
    card.innerHTML = itemCardHtml(item, -1, true);
    eqGrid.appendChild(card);
  }
  if(!eqCount) {
    eqGrid.innerHTML = '<div class="empty-state"><div class="icon">⚔️</div>Chưa mặc item nào. Item đầu tiên nhặt được sẽ tự mặc vào slot trống.</div>';
  }
  const inv = cfg?.inventory || [];
  const counter = $('#ownedInvCount');
  if(counter) counter.textContent = inv.length;
  invGrid.innerHTML = '';
  if(!inv.length) {
    invGrid.innerHTML = '<div class="empty-state"><div class="icon">🎒</div>Túi trống.</div>';
    return;
  }
  inv.forEach((item, idx) => {
    const card = document.createElement('div');
    card.className = `item-card r-${item.rarity || 'common'}`;
    card.innerHTML = itemCardHtml(item, idx, false);
    invGrid.appendChild(card);
  });
}
```

- [ ] **Step 4.5: Verify**

Mở hub → tab "🎒 OWNED GEAR": hiện đúng 4 slot đang mặc (badge "ĐANG MẶC", không có nút sell) + toàn bộ inventory (có nút SELL). Bán 1 item từ panel này → item mất khỏi BOTH tab OWNED và SELL, vàng tăng, `save.json` cập nhật.

- [ ] **Step 4.6: Commit**

```powershell
git add -A
git commit -m "feat(hub): owned gear panel with equipped/inventory view and sell"
```

---

### Task 5: Nova Shot — skill chủ động AoE (Fix 1)

**Files:**
- Modify: `taskbar_game.ps1`
- Modify: `config.json`

- [ ] **Step 5.1: config.json — trong `base_hero` (dòng 284-293), đổi dòng `"revive_seconds": 3` thành**

```json
        "revive_seconds": 3,
        "skill": {
            "name": "Nova Shot",
            "cooldown": 12.0,
            "damage_mult": 5.0,
            "radius": 140.0
        }
```

- [ ] **Step 5.2: HotkeyFilter C# — thay class (dòng 44-58)**

```csharp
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
```

- [ ] **Step 5.3: Hotkey binding — dòng 1805-1815. Sau `$script:HotkeyFilter.OnRest = ...` thêm**

```powershell
    $script:HotkeyFilter.OnSkill = [Action]{ Cast-Skill }
```
Và sau dòng `[void][Native]::RegisterHotKey($form.Handle, 3, 0x4006, 0x4A)` thêm:
```powershell
    [void][Native]::RegisterHotKey($form.Handle, 4, 0x4006, 0x4B)
```
Cập nhật comment dòng 1811 thành: `# ID 1 = Ctrl+Shift+G (Exit), ID 2 = Ctrl+Shift+H (Pause), ID 3 = Ctrl+Shift+J (Rest), ID 4 = Ctrl+Shift+K (Nova Shot)`

- [ ] **Step 5.4: Skill state — trong `Init-World`, thêm ngay sau dòng `$script:BossSpawned = @{}`**

```powershell
    $script:Skill = @{ cd = 0.0 }
```

- [ ] **Step 5.5: Tick cooldown — đầu hàm `Update-World` (dòng 1477), chèn TRƯỚC `if ($script:RestMode) {`**

```powershell
    $script:Skill.cd = [math]::Max(0.0, [double]$script:Skill.cd - $dt)
```

- [ ] **Step 5.6: `Cast-Skill` — hàm mới, chèn ngay sau hàm `Toggle-Rest` (sau dòng 1756)**

```powershell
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
```

- [ ] **Step 5.7: Pip cooldown HUD — trong `Draw-World`, ngay sau khối health bar hero (sau dòng 1684, vẫn trong `if ($null -ne $frame) {`)**

```powershell
        $pipBrush = if ($script:Skill.cd -le 0.0) { $script:Brushes.baryl } else { $script:Brushes.barbg }
        $g.FillRectangle($pipBrush, [float]($h.x - 8), [float]($script:GroundY - $frame.R.Height * $heroDisplayScale - 9), 16.0, 2.0)
```

- [ ] **Step 5.8: Tray menu — trong `New-TrayIcon` (dòng 1597-1602). Sau dòng `$miRest = ...` thêm**

```powershell
    $miSkill = New-Object Windows.Forms.ToolStripMenuItem 'Nova Shot (Ctrl+Shift+K)'
```
Đổi dòng `AddRange` thành:
```powershell
    $menu.Items.AddRange(@($miHub, $miPause, $miRest, $miSkill, $miSep, $miExit))
```
Sau block `$miRest.add_Click({...})` thêm:
```powershell
    $miSkill.add_Click({ Cast-Skill })
```

- [ ] **Step 5.9: Unregister — thêm id 4 ở HAI chỗ: `Fast-Exit` (sau dòng 1762) và cleanup cuối file (sau dòng 1856)**

```powershell
        [void][Native]::UnregisterHotKey($script:Form.Handle, 4)
```
(Trong cleanup cuối file biến là `$form.Handle` — dùng đúng biến của block đó: `[void][Native]::UnregisterHotKey($form.Handle, 4)`)

- [ ] **Step 5.10: Verify**

`verify.ps1` → SYNTAX OK. Chạy game → có quái → bấm `Ctrl+Shift+K`: vòng ring vàng tại hero, mọi quái trong bán kính ~140px quanh hero mất ~5×dmg, kill được tính EXP + vàng. Pip cạnh health bar hero: vàng khi sẵn sàng, xám trong 12s. Bấm khi hero đang chết → không có gì xảy ra. Tray menu có "Nova Shot (Ctrl+Shift+K)" → click chạy skill.

- [ ] **Step 5.11: Commit**

```powershell
git add -A
git commit -m "feat(skill): Nova Shot AoE on Ctrl+Shift+K with cooldown pip HUD"
```

---

### Task 6: Boss respawn theo chu kỳ + tier scaling (Fix 2)

**Files:**
- Modify: `taskbar_game.ps1`
- Modify: `config.json`

- [ ] **Step 6.1: config.json — cả 2 boss, đổi dòng `"drop_item": ""` thành (2 chỗ: goat_reaper dòng 245, skeleton_archmage dòng 263)**

```json
            "drop_item": "",
            "respawn_interval": 180
```

- [ ] **Step 6.2: Normalize-Config — trong vòng lặp bosses (dòng 263-273), thêm vào cuối thân foreach (cạnh `$entity['projectile_speed'] ...`)**

```powershell
            $entity['respawn_interval'] = Get-CfgNum $entity 'respawn_interval' 180.0
```

- [ ] **Step 6.3: Init-World — thay dòng `$script:BossSpawned = @{}` bằng**

```powershell
    $script:BossTier = @{}
    $script:BossNextSpawn = @{}
```

- [ ] **Step 6.4: `New-CombatEntity` — thay toàn bộ hàm (dòng 1006-1025)**

```powershell
function New-CombatEntity([hashtable]$def, [float]$x, [bool]$isBoss, [int]$tier = 0) {
    $kind = if ($isBoss) { 'boss' } else { 'monster' }
    $combat = Get-EntityCombatConfig $def $kind
    $combat.attackType = Get-EffectiveEntityAttackType -id ([string]$def['id']) -configuredType $combat.attackType
    if ($combat.attackType -eq 'melee') {
        $combat.range = if ($isBoss) { 30.0 } else { 15.0 }
    }
    $hpMult = [math]::Pow(1.6, $tier)
    $dmgMult = [math]::Pow(1.3, $tier)
    $expMult = [math]::Pow(1.5, $tier)
    return @{
        id = [string]$def['id']; name = [string]$def['name']
        x = [float]$x
        hp = [int][math]::Ceiling([int]$def['hp'] * $hpMult)
        maxHp = [int][math]::Ceiling([int]$def['hp'] * $hpMult)
        dmg = [int][math]::Ceiling([int]$def['damage'] * $dmgMult)
        speed = [double]$def['speed']
        dfn = Get-CfgNum $def 'def' 0
        exp = [int][math]::Ceiling([int]$def['exp'] * $expMult)
        flyH = Get-CfgNum $def 'fly_height' 0
        attackType = $combat.attackType; range = $combat.range
        projSpeed = $combat.projSpeed; cooldown = $combat.cooldown; cd = 0
        phase = (Get-Random -Minimum 0 -Maximum 100) / 10.0
        action = 'Move'; actT = 0; atkT = 0; touchT = 1.0; dieT = 0
        isBoss = $isBoss
    }
}
```

- [ ] **Step 6.5: `Spawn-Bosses` — thay toàn bộ hàm (dòng 1051-1065)**

```powershell
function Spawn-Bosses {
    $defs = $script:Cfg['bosses']
    if ($null -eq $defs -or $defs.Count -eq 0) { return }
    foreach ($def in $defs) {
        $id = [string]$def['id']
        if ([string]::IsNullOrEmpty($id)) { continue }
        $tier = 0
        if ($script:BossTier.ContainsKey($id)) { $tier = [int]$script:BossTier[$id] }
        if ($script:BossNextSpawn.ContainsKey($id)) {
            if ($script:TimeAccum -lt [double]$script:BossNextSpawn[$id]) { continue }
        } else {
            if (-not (Test-BossSpawnReady $def)) { continue }
        }
        if ($script:Monsters.Count -ge [int]$script:Cfg['max_monsters']) { break }
        $side = Get-Random -Minimum 0 -Maximum 2
        $x = if ($side -eq 0) { -20 } else { $script:WorldW + 20 }
        $script:Monsters.Add((New-CombatEntity $def $x $true $tier))
        $tierLabel = if ($tier -gt 0) { " (T$($tier + 1))" } else { "" }
        Add-FloatText ([float]($script:WorldW / 2)) ($script:GroundY - 40) ("BOSS: " + [string]$def['name'] + $tierLabel) ('red')
    }
}
```

- [ ] **Step 6.6: `Kill-Monster` — thêm schedule respawn ngay sau dòng `$script:KillCount++`**

```powershell
    if ($m.isBoss) {
        $bossId = [string]$m.id
        $nextTier = 1
        if ($script:BossTier.ContainsKey($bossId)) { $nextTier = [int]$script:BossTier[$bossId] + 1 }
        $script:BossTier[$bossId] = $nextTier
        $bossDef = @($script:Cfg['bosses'] | Where-Object { [string]$_['id'] -eq $bossId } | Select-Object -First 1)
        $interval = if ($bossDef.Count -gt 0) { Get-CfgNum $bossDef[0] 'respawn_interval' 180.0 } else { 180.0 }
        $script:BossNextSpawn[$bossId] = $script:TimeAccum + $interval
        Mark-SaveDirty
    }
```

- [ ] **Step 6.7: Verify**

`verify.ps1` → SYNTAX OK. Chạy game ≥ 4 phút: boss 1 xuất hiện ~60s ("BOSS: Goat Fiend Reaper"), giết nó → ~180s sau hiện lại với text "BOSS: Goat Fiend Reaper (T2)" và health bar dài hơn rõ rệt (HP 450 → 720). Vàng nhận từ boss tăng theo tier (exp ×1.5).

- [ ] **Step 6.8: Commit**

```powershell
git add -A
git commit -m "feat(boss): respawn cycle with tier scaling hp x1.6 / dmg x1.3 / exp x1.5"
```

---

### Task 7: Chết mất 20% vàng + hồi sinh theo level (S2-3)

**Files:**
- Modify: `taskbar_game.ps1`
- Modify: `config.json`

- [ ] **Step 7.1: config.json — trong `base_hero`, đổi dòng `"revive_seconds": 3,` thành**

```json
        "revive_base": 3.0,
        "revive_per_level": 0.5,
        "revive_cap": 15.0,
        "revive_seconds": 3,
```
(`revive_seconds` giữ lại làm legacy fallback.)

- [ ] **Step 7.2: `Get-HeroStats` — thay dòng 852 (`revive = [double]$b['revive_seconds']`) bằng**

```powershell
        revive = [math]::Min((Get-CfgNum $b 'revive_cap' 15.0), ((Get-CfgNum $b 'revive_base' (Get-CfgNum $b 'revive_seconds' 3.0)) + (($level - 1) * (Get-CfgNum $b 'revive_per_level' 0.5))))
```

- [ ] **Step 7.3: `Damage-Hero` — thay toàn bộ hàm (dòng 1231-1243)**

```powershell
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
```

- [ ] **Step 7.4: Verify**

`verify.ps1` → SYNTAX OK. Chạy game, cho hero chết (đứng im giữa đám quái, hoặc tạm hạ `def` về 0 để chết nhanh): thấy text "−N GOLD" + "K.O."; sau khi hồi sinh mở hub kiểm vàng = 80% trước chết. Level 1 hồi sinh 3s như cũ; test công thức: tạm sửa `revive_per_level` thành `10.0` trong config → level cao hồi sinh rõ rệt lâu hơn → sửa lại 0.5.

- [ ] **Step 7.5: Commit**

```powershell
git add -A
git commit -m "feat(death): lose 20% gold on death, revive delay scales with level"
```

---

### Task 8: Áp lực spawn tăng dần (2e)

**Files:**
- Modify: `taskbar_game.ps1`
- Modify: `config.json`

- [ ] **Step 8.1: config.json — sau dòng `"spawn_interval": 3,` (chú ý Task 3 đã chèn `economy` sau dòng này — chèn spawn keys TRƯỚC `"economy"`)**

```json
    "spawn_interval_min": 1.2,
    "spawn_shrink_per_level": 0.05,
```

- [ ] **Step 8.2: Normalize-Config — thêm cạnh dòng economy (Step 3.2)**

```powershell
    $cfg['spawn_interval_min'] = Get-CfgNum $cfg 'spawn_interval_min' 1.2
    $cfg['spawn_shrink_per_level'] = Get-CfgNum $cfg 'spawn_shrink_per_level' 0.05
```

- [ ] **Step 8.3: `Update-World` — thay khối spawn (dòng 1496-1501)**

Old:
```powershell
    $script:SpawnT -= $dt
    if ($script:SpawnT -le 0) {
        $interval = [double]$script:Cfg['spawn_interval']
        $script:SpawnT = $interval * (0.75 + (Get-Random -Minimum 0 -Maximum 100) / 200.0)
        if ($script:Monsters.Count -lt [int]$script:Cfg['max_monsters']) { Spawn-Monster }
    }
```
New:
```powershell
    $script:SpawnT -= $dt
    if ($script:SpawnT -le 0) {
        $baseInterval = [double]$script:Cfg['spawn_interval']
        $minInterval = Get-CfgNum $script:Cfg 'spawn_interval_min' 1.2
        $shrink = Get-CfgNum $script:Cfg 'spawn_shrink_per_level' 0.05
        $interval = [math]::Max($minInterval, $baseInterval - ([math]::Max(0, $script:Hero.level - 1) * $shrink))
        $script:SpawnT = $interval * (0.75 + (Get-Random -Minimum 0 -Maximum 100) / 200.0)
        if ($script:Monsters.Count -lt [int]$script:Cfg['max_monsters']) { Spawn-Monster }
    }
```

- [ ] **Step 8.4: Verify**

`verify.ps1` → SYNTAX OK. Chạy game 5 phút, lên ~level 5+ → quái xuất hiện dày hơn rõ rệt so với đầu game; đếm bằng mắt: đầu ~1 quái/3s, level 5 → ~1 quái/2.8s, level 15 → ~1 quái/2.3s, không bao giờ dưới 1.2s.

- [ ] **Step 8.5: Commit**

```powershell
git add -A
git commit -m "feat(spawn): spawn interval shrinks with hero level (min 1.2s)"
```

---

### Task 9: Kiểm chứng end-to-end theo spec

- [ ] **Step 9.1: Chạy lại toàn bộ checklist verification của spec**

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\verify.ps1
```
Sau đó lần lượt:
1. Chạy game (`powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\taskbar_game.ps1`) → 2 phút → `error.log` = `# log`.
2. Level 3 → thoát → chạy lại → vẫn level 3 (save.json).
3. 10 kills → vàng tăng đúng; hub bán item → +30%.
4. Ctrl+Shift+K → AoE; pip 12s; no-op khi chết/paused.
5. Boss T1 chết → 180s → T2 HP ×1.6; gold boss theo exp tier.
6. Chết khi có vàng → −20%; hồi sinh theo level.
7. Hub tự load save.json; editor vẫn mở/sửa config.json bình thường.

- [ ] **Step 9.2: Commit cuối**

```powershell
git add -A
git commit -m "chore: end-to-end verification pass for top3-boredom fixes"
```

---

## Phụ lục: ánh xạ spec → task

| Spec | Task |
|---|---|
| S1-2 save.json riêng (engine) | Task 1 |
| S1-2 hub trỏ nguồn | Task 2 |
| S1-1 gold faucet | Task 3 |
| S1-1 hub trang bị đang sở hữu | Task 4 |
| Fix 1 Nova Shot AoE | Task 5 |
| Fix 2 boss respawn + tier | Task 6 |
| S2-3 chết −20% vàng + revive theo level | Task 7 |
| 2e spawn curve | Task 8 |
| Verification spec | Task 9 |
| Editor.html | Không đổi (mở save.json qua picker khi cần sửa inventory) — ghi chú Task 1 |
