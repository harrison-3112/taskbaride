# Editor Items Tab — Khai báo Item + Tỉ lệ rơi theo hạng — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Biến tab "🎒 Item & Trang Bị" trong `editor.html` thành nơi khai báo item (`item_templates`: tạo/sửa/xóa + 7 chỉ số công dụng) và cấu hình tỉ lệ rơi theo hạng độ hiếm (game đọc thật từ config), đồng thời chuẩn hóa tên hạng `magic→uncommon`, `epic→rare` trên cả 4 file.

**Architecture:** Editor giữ nguyên mô hình list/form generic (`KINDS`) — thêm kind `template` gắn với `cfg.item_templates` + field type `icon` mới. Tỉ lệ phân bố hạng lưu `loot_system.rarity_rates.{creep,boss}.<tier>` (%); `taskbar_game.ps1` bỏ roll hardcode, đọc từ đây với fallback giữ đúng hành vi cũ. Migration config một lần bằng Node script + `normalize()` idempotent trong editor. Hub chỉ đổi tên key/class.

**Tech Stack:** Vanilla HTML/JS (single-file editor + hub), PowerShell 5.1-compatible game script (KHÔNG dùng ternary `? :` hay `??` trong PS), Node.js cho migration/verify, git (repo mới init ở Task 1).

**Spec:** `docs/superpowers/specs/2026-08-30-editor-items-declaration-design.md`

**Quy ước quan trọng:**
- File `taskbar_game.ps1` phải tương thích PowerShell 5.1 — cấm `? :`, `??`, `||` trong PowerShell.
- `editor.html` có MỘT khối `<script>` duy nhất (dòng ~410–2409). Sau mỗi task sửa editor, chạy syntax check (lệnh có sẵn trong từng task).
- Không dùng số dòng làm anchor khi edit — dùng chuỗi văn bản duy nhất (nội dung line có thể trôi vì các task xóa/thêm code).
- Editor là file tĩnh — không test tự động; mỗi task có syntax check + grep thay thế.

---

### Task 1: Git baseline (điểm rollback)

**Files:**
- Create: `.git/` (repo mới trong `C:\Users\PC\Downloads\taskbar`)

- [ ] **Step 1: Init repo + commit baseline**

```bash
cd C:\Users\PC\Downloads\taskbar
git init
git add -A
git commit -m "chore: baseline before items-tab rework"
```

- [ ] **Step 2: Verify**

Run: `git status --porcelain`
Expected: output rỗng (working tree clean).

---

### Task 2: Migrate `config.json` (đổi tên hạng + rarity_rates + dọn template)

**Files:**
- Create: `.gitignore`, `config.json.bak`, `scripts/migrate-config.mjs`, `scripts/verify-config.mjs`
- Modify: `config.json`

- [ ] **Step 1: Backup + gitignore**

```powershell
Copy-Item config.json config.json.bak
Set-Content -Path .gitignore -Value "config.json.bak" -Encoding utf8
```

- [ ] **Step 2: Write migration script — `scripts/migrate-config.mjs`**

```js
import { readFileSync, writeFileSync } from 'node:fs';

const path = new URL('../config.json', import.meta.url);
const cfg = JSON.parse(readFileSync(path, 'utf8'));

// 1. loot_system.rarities (game không đọc) -> rarity_rates (mặc định = hành vi hardcode cũ)
cfg.loot_system ??= {};
delete cfg.loot_system.rarities;
cfg.loot_system.rarity_rates = {
  creep: { common: 70, uncommon: 24, rare: 5.5, legendary: 0.5 },
  boss:  { common: 0,  uncommon: 45, rare: 45,  legendary: 10 },
};

// 2. Đổi tên hạng: magic -> uncommon, epic -> rare (cả giá trị lẫn chuỗi desc)
const rename = (r) => (r === 'magic' ? 'uncommon' : r === 'epic' ? 'rare' : r);
const renameDesc = (s) =>
  typeof s === 'string' ? s.replace(/\bmagic\b/g, 'uncommon').replace(/\bepic\b/g, 'rare') : s;
for (const it of cfg.inventory ?? []) {
  if (!it) continue;
  it.rarity = rename(it.rarity);
  it.desc = renameDesc(it.desc);
}
for (const it of Object.values(cfg.equipped_items ?? {})) {
  if (!it) continue;
  it.rarity = rename(it.rarity);
  it.desc = renameDesc(it.desc);
}

// 3. Dọn key template mà game bỏ qua
const dropKeys = ['base_lifesteal', 'base_gold_pct', 'base_drop_rate'];
for (const t of cfg.item_templates ?? []) {
  if (!t || typeof t !== 'object') continue;
  for (const k of dropKeys) delete t[k];
}

writeFileSync(path, JSON.stringify(cfg, null, 4) + '\n', 'utf8');
console.log(
  `migrated: inventory=${(cfg.inventory ?? []).length}, ` +
  `templates=${(cfg.item_templates ?? []).length}, ` +
  `rarity_rates=${JSON.stringify(cfg.loot_system.rarity_rates.creep)}`,
);
```

- [ ] **Step 3: Run migration**

Run: `node scripts/migrate-config.mjs`
Expected: `migrated: inventory=..., templates=13, rarity_rates={"common":70,"uncommon":24,"rare":5.5,"legendary":0.5}`

- [ ] **Step 4: Write verify script — `scripts/verify-config.mjs`**

```js
import { readFileSync } from 'node:fs';

const cfg = JSON.parse(readFileSync(new URL('../config.json', import.meta.url), 'utf8'));
const raw = JSON.stringify(cfg);

if (/\b(magic|epic)\b/.test(raw)) throw new Error('rarity rename leftover (magic/epic)');
if (!cfg.loot_system?.rarity_rates?.creep || !cfg.loot_system?.rarity_rates?.boss)
  throw new Error('loot_system.rarity_rates missing');
for (const row of ['creep', 'boss'])
  for (const t of ['common', 'uncommon', 'rare', 'legendary'])
    if (typeof cfg.loot_system.rarity_rates[row][t] !== 'number')
      throw new Error(`rarity_rates.${row}.${t} not a number`);
for (const t of cfg.item_templates ?? [])
  for (const k of ['base_lifesteal', 'base_gold_pct', 'base_drop_rate'])
    if (k in t) throw new Error(`${k} leftover in template ${t.id}`);
console.log('config migration verified ✔');
```

- [ ] **Step 5: Run verify**

Run: `node scripts/verify-config.mjs`
Expected: `config migration verified ✔`

- [ ] **Step 6: Commit**

```bash
git add .gitignore scripts/ config.json
git commit -m "feat(config): rename rarity tiers magic/epic to uncommon/rare, add rarity_rates, strip dead template keys"
```

---

### Task 3: Editor — thêm kind `template`, type `icon`, renderRarityRates, migration trong normalize, panel HTML mới

**Files:**
- Modify: `editor.html`

- [ ] **Step 1: Thay hằng `RARITIES` bằng bộ hằng mới**

Tìm dòng duy nhất:
```js
const RARITIES = ['common','rare','epic','legendary'];
```
Thay bằng:
```js
const RARITY_TIERS = ['common','uncommon','rare','legendary'];
const RARITY_LABELS = { common:'Common', uncommon:'Uncommon', rare:'Rare', legendary:'Legendary' };
const RARITY_RATE_DEFAULTS = {
  creep:{ common:70, uncommon:24, rare:5.5, legendary:0.5 },
  boss:{ common:0, uncommon:45, rare:45, legendary:10 }
};
const ICON_CHOICES = [
  'assets/item/iron_talisman.png','assets/item/crimson_bracelet.png','assets/item/thorn_gloves.png',
  'assets/item/wind_boots.png','assets/item/vampire_fang.png','assets/item/heart_amulet.png',
  'assets/item/lucky_coin.png','assets/item/magnet_stone.png','assets/item/hourglass.png',
  'assets/item/wishing_star.png','assets/item/goth_chelsea_boots.png','assets/item/goth_leather_gloves.png',
  'assets/item/goth_leather_belt.png'
];
```

- [ ] **Step 2: Đổi dòng `sel`**

Tìm:
```js
const sel = { hero:null, monster:null, boss:null, item:null };
```
Thay bằng:
```js
const sel = { hero:null, monster:null, boss:null, template:null };
```

- [ ] **Step 3: Đổi tên nút tab**

Tìm:
```html
  <button data-tab="item">🎒 Item & Trang Bị</button>
```
Thay bằng:
```html
  <button data-tab="item">🎒 Items</button>
```

- [ ] **Step 4: Thay toàn khối `<section class="panel" id="panel-item">…</section>`**

Tìm khối (từ dòng `  <section class="panel" id="panel-item">` đến `</section>` ngay trước `  <section class="panel" id="panel-slicer">`) — gồm 3 section-card: "🛡️ Trang Bị Đang Mặc", "🎒 Kho Đồ Hành Trang", "⚙️ Cấu hình Tỉ lệ Rơi & Tự Nhặt". Thay toàn bộ bằng:
```html
  <section class="entity-panel col" id="panel-item">
    <div class="ent-grid">
      <aside class="side">
        <div class="side-head"><button class="btn small primary" data-add="template">＋ Thêm Item</button></div>
        <div class="listWrap"><div id="list-template"></div></div>
      </aside>
      <div class="editor" id="editor-template"></div>
    </div>
    <div class="section-card slim">
      <h3>⚙️ Tỉ lệ Rơi & Phân bố Hạng (Loot System)</h3>
      <div class="form-grid" id="form-loot"></div>
      <div id="rarityRates"></div>
    </div>
  </section>
```

- [ ] **Step 5: Xóa field `drop_item` của Boss (mã chết — game không đọc)**

Trong `KINDS.boss`, xóa hai dòng:
```js
      {group:'Phần thưởng'},
      {key:'drop_item', label:'Rơi item khi chết', type:'selItems'}
```
(Khối `fields` của boss kết thúc sau dòng `atk_speed` — giữ nguyên dấu `}` của fields.)

- [ ] **Step 6: Xóa cả kind `item` (mã chết, sẽ thay bằng `template`)**

Xóa nguyên block sau (nằm giữa `},` của `boss` và `};` đóng `KINDS`):
```js
  item: {
    title:'Item',
    fields:[
      {key:'id', label:'ID (không dấu cách)', type:'id'},
      {key:'name', label:'Tên hiển thị', type:'text'},
      {group:'Hiệu ứng'},
      {key:'type', label:'Loại item', type:'select',
        options:()=>Object.keys(ITEM_TYPES), labels:()=>ITEM_TYPES},
      {key:'value', label:'Giá trị hiệu ứng', type:'num',
        dynHint:v=>({heal:'Lượng HP hồi được.',damage_buff:'% tăng damage.',speed_buff:'% tăng tốc độ.',shield:'Lượng HP khiên.',exp_boost:'% EXP nhận thêm.'}[v.type])},
      {key:'duration', label:'Thời lượng buff (giây)', type:'num', min:0, hintDyn:()=>v=>v.duration>0?'Buff tạm thời, hết giờ tự mất.':'0 = dùng ngay lập tức.'},
      {group:'Rơi / độ hiếm'},
      {key:'drop_rate', label:'Tỉ lệ rơi từ quái (0–1)', type:'num', step:0.05, clamp:[0,1]},
      {key:'rarity', label:'Độ hiếm', type:'select', options:()=>RARITIES}
    ],
    arr:'items',
    badge(e){ const d=e.obj; return `${ITEM_TYPES[d.type]||d.type} ${d.value} · ${Math.round((d.drop_rate??0)*100)}%`; }
  }
```
Đồng thời xóa const `ITEM_TYPES` (chỉ kind vừa xóa dùng):
```js
const ITEM_TYPES = {
  heal:'Hồi máu', damage_buff:'+ Damage (%)', speed_buff:'+ Tốc độ (%)',
  shield:'Khiên (HP ảo)', exp_boost:'+ EXP (%)'
};
```
Chú ý dấu phẩy: sau khi xóa, block `boss` là phần tử cuối của `KINDS` — không để lại dấu `,` thừa trước `};`.

- [ ] **Step 7: Thêm kind `template` vào `KINDS` (chèn ngay trước `};` đóng KINDS)**

```js
  template: {
    title:'Item',
    fields:[
      {key:'id', label:'ID (không dấu cách)', type:'id'},
      {key:'name', label:'Tên hiển thị', type:'text'},
      {group:'Thông tin'},
      {key:'slot', label:'Slot trang bị', type:'select',
        options:()=>Object.keys(SLOT_LABELS),
        labels:()=>Object.fromEntries(Object.entries(SLOT_LABELS).map(([k,v])=>[k,v.name]))},
      {key:'icon', label:'Icon', type:'icon',
        hint:'Chọn PNG có sẵn hoặc nhập đường dẫn assets/item/... mới'},
      {group:'Công dụng (bỏ trống = không khai báo)'},
      {key:'base_atk', label:'ATK — +sát thương', type:'num', min:0},
      {key:'base_health', label:'HEALTH — +máu tối đa', type:'num', min:0},
      {key:'base_def', label:'DEF — +giảm damage nhận vào', type:'num', min:0},
      {key:'base_crit', label:'CRIT — +tỉ lệ chí mạng (0–1)', type:'num', step:0.01, clamp:[0,1]},
      {key:'base_speed', label:'SPEED — +tốc độ di chuyển', type:'num', min:0},
      {key:'base_atk_speed', label:'ATK SPEED — +số đánh/giây', type:'num', step:0.01, min:0},
      {key:'base_exp_pct', label:'EXP% — +kinh nghiệm nhận thêm', type:'num', step:0.01, min:0}
    ],
    arr:'item_templates',
    badge(e){
      const d=e.obj, parts=[];
      if(d.base_atk) parts.push('ATK '+d.base_atk);
      if(d.base_health) parts.push('HP '+d.base_health);
      if(d.base_def) parts.push('DEF '+d.base_def);
      if(d.base_crit) parts.push('CRIT '+Math.round(d.base_crit*100)+'%');
      if(d.base_speed) parts.push('SPD '+d.base_speed);
      if(d.base_atk_speed) parts.push('ASPD '+d.base_atk_speed);
      if(d.base_exp_pct) parts.push('EXP '+Math.round(d.base_exp_pct*100)+'%');
      const slot = SLOT_LABELS[d.slot]?.name || d.slot || '';
      return (parts.join(' · ')||'Không có công dụng') + (slot?' · '+slot:'');
    }
  }
```
(`SLOT_LABELS` đã có sẵn ở phần dưới file — hoisting không áp dụng cho `const`, nhưng `options()`/`badge` chỉ chạy lúc render, sau khi toàn script đã evaluate → an toàn.)

- [ ] **Step 8: Thêm branch `icon` vào `buildField` (chèn TRƯỚC dòng `else if(f.type==='select' …)`)**

```js
  else if(f.type==='icon'){
    const row=document.createElement('div'); row.style.cssText='display:flex;gap:6px;align-items:center';
    const sel_=document.createElement('select'); sel_.style.flex='1';
    const choices = (cur && !ICON_CHOICES.includes(cur)) ? [...ICON_CHOICES, cur] : ICON_CHOICES;
    for(const p of choices){
      const op=document.createElement('option'); op.value=p; op.textContent=p;
      sel_.appendChild(op);
    }
    const custom=document.createElement('input'); custom.type='text'; custom.placeholder='hoặc đường dẫn icon...'; custom.style.flex='1';
    if(cur && ICON_CHOICES.includes(cur)) sel_.value=cur;
    if(cur && !ICON_CHOICES.includes(cur)) custom.value=cur;
    const apply=()=>{
      const v=(custom.value.trim()||sel_.value||'').trim();
      if(v) setPath(obj,'icon',v);
    };
    sel_.addEventListener('change',()=>{ custom.value=''; apply(); markDirty(); });
    custom.addEventListener('change',()=>{ apply(); markDirty(); });
    row.appendChild(sel_); row.appendChild(custom);
    const hint=document.createElement('span'); hint.className='hint'; if(f.hint) hint.textContent=f.hint;
    wrap.appendChild(row); wrap.appendChild(hint);
    inp=sel_; inp._field=f; inp._hint=hint;
    return wrap;
  }
```

- [ ] **Step 9: Viết lại branch select (bỏ `selItems`)**

Tìm block hiện tại (bắt đầu `else if(f.type==='select' || f.type==='selItems' || f.type==='selHeroes'){` đến dấu `}` đóng trước `const hint=document.createElement('span');`) — thay toàn bộ bằng:
```js
  else if(f.type==='select' || f.type==='selHeroes'){
    inp=document.createElement('select');
    let opts=[];
    if(f.type==='selHeroes') opts=Object.keys(cfg.heroes);
    else opts=f.options();
    for(const o of opts){
      const op=document.createElement('option'); op.value=o;
      op.textContent = f.labels ? f.labels()[o]
        : f.type==='selHeroes' ? (cfg.heroes[o]?.label ?? o)
        : o;
      inp.appendChild(op);
    }
    const val = cur ?? opts[0];
    if([...inp.options].some(o=>o.value===String(val))) inp.value=val;
    inp.addEventListener('change',()=>{
      setPath(obj,f.key,inp.value);
      markDirty(); updateHints(kind);
    });
  }
```

- [ ] **Step 10: Đổi `defaultTemplate` fallback (kind `template`)**

Tìm:
```js
  return {id:sanitizeId('item_moi_'+n), name:'Vật Phẩm Mới '+n, type:'heal', value:30, duration:0, drop_rate:0.2, rarity:'common'};
```
Thay bằng:
```js
  return {id:sanitizeId('item_moi_'+n), name:'Item Mới '+n, slot:'weapon', icon:ICON_CHOICES[0]};
```

- [ ] **Step 11: Thêm `renderRarityRates` (chèn ngay TRƯỚC `const SLOT_LABELS = {`)**

```js
const RARITY_ROWS = [
  { key:'creep', title:'Phân bố hạng — Quái thường (%)' },
  { key:'boss',  title:'Phân bố hạng — Boss (%)' }
];

function renderRarityRates(){
  const box=$('#rarityRates');
  if(!box || !cfg) return;
  cfg.loot_system ??= {};
  const rates = cfg.loot_system.rarity_rates ??= structuredClone(RARITY_RATE_DEFAULTS);
  for(const row of ['creep','boss']){
    rates[row] ??= structuredClone(RARITY_RATE_DEFAULTS[row]);
    for(const t of RARITY_TIERS){
      if(typeof rates[row][t] !== 'number') rates[row][t] = RARITY_RATE_DEFAULTS[row][t];
    }
  }
  box.innerHTML='';
  const grid=document.createElement('div'); grid.className='form-grid';
  const sumWarn=document.createElement('div');
  sumWarn.style.cssText='grid-column:1/-1;font-size:12.5px;font-weight:700';
  const warn=(s)=>Math.abs(s-100)>0.05;
  const updateSumWarn=()=>{
    const s1=RARITY_TIERS.reduce((a,t)=>a+(Number(rates.creep[t])||0),0);
    const s2=RARITY_TIERS.reduce((a,t)=>a+(Number(rates.boss[t])||0),0);
    const one=(name,s)=> warn(s)
      ? `<span style="color:var(--warn)">⚠️ ${name}: tổng ${s.toFixed(1)}% ≠ 100% (vẫn lưu được — game dùng tỷ lệ tương đối)</span>`
      : `<span style="color:var(--muted)">✔ ${name}: tổng ${s.toFixed(1)}%</span>`;
    sumWarn.innerHTML = one('Quái',s1) + ' · ' + one('Boss',s2);
  };
  for(const r of RARITY_ROWS){
    const h=document.createElement('h3'); h.className='group-title'; h.textContent=r.title;
    grid.appendChild(h);
    for(const t of RARITY_TIERS){
      const wrap=document.createElement('div'); wrap.className='field';
      const lab=document.createElement('label'); lab.textContent=RARITY_LABELS[t]+' (%)';
      wrap.appendChild(lab);
      const inp=document.createElement('input');
      inp.type='number'; inp.step='0.1'; inp.min='0'; inp.max='100';
      inp.value=rates[r.key][t];
      inp.addEventListener('input',()=>{
        const v=parseFloat(inp.value);
        if(isNaN(v)) return;
        rates[r.key][t]=Math.max(0,v);
        markDirty(); updateSumWarn();
      });
      wrap.appendChild(inp);
      grid.appendChild(wrap);
    }
  }
  box.appendChild(grid);
  box.appendChild(sumWarn);
  updateSumWarn();
}
```

- [ ] **Step 12: Sửa `normalize()` — bỏ `cfg.items`, thêm migration idempotent**

Tìm dòng:
```js
  cfg.items    = normalizeEntityArray(cfg.items, 'item');
```
Thay bằng:
```js
  delete cfg.items;
```
Ngay sau dòng `cfg.item_templates ??= [];` chèn:
```js

  // Migration idempotent: đổi tên hạng magic→uncommon, epic→rare.
  const rarityRename = { magic:'uncommon', epic:'rare' };
  const renameOne = (it) => {
    if(!it || typeof it!=='object') return;
    if(rarityRename[it.rarity]) it.rarity = rarityRename[it.rarity];
    if(typeof it.desc==='string') it.desc = it.desc.replace(/\bmagic\b/g,'uncommon').replace(/\bepic\b/g,'rare');
  };
  for(const it of (cfg.inventory||[])) renameOne(it);
  for(const it of Object.values(cfg.equipped_items||{})) renameOne(it);

  // Migration idempotent: rarities cũ (game không đọc) -> rarity_rates.
  delete cfg.loot_system.rarities;
  cfg.loot_system.rarity_rates ??= structuredClone(RARITY_RATE_DEFAULTS);
  for(const row of ['creep','boss']){
    cfg.loot_system.rarity_rates[row] ??= structuredClone(RARITY_RATE_DEFAULTS[row]);
    for(const t of RARITY_TIERS){
      if(typeof cfg.loot_system.rarity_rates[row][t] !== 'number')
        cfg.loot_system.rarity_rates[row][t] = RARITY_RATE_DEFAULTS[row][t];
    }
  }

  // Dọn key template mà game bỏ qua.
  for(const t of (cfg.item_templates||[])){
    if(t && typeof t==='object'){ delete t.base_lifesteal; delete t.base_gold_pct; delete t.base_drop_rate; }
  }
```

- [ ] **Step 13: Sửa `buildAll` + `initEmptyStates`**

`buildAll` — tìm:
```js
function buildAll(){
  renderGlobalForms();
  renderEquipmentDashboard();
  for(const k of ['hero','monster','boss']){ renderList(k); renderEditor(k); }
  refreshStatus();
}
```
Thay bằng:
```js
function buildAll(){
  renderGlobalForms();
  for(const k of ['hero','monster','boss','template']){ renderList(k); renderEditor(k); }
  renderRarityRates();
  refreshStatus();
}
```
`initEmptyStates` — tìm:
```js
  for(const k of ['hero','monster','boss']){
```
Thay bằng:
```js
  for(const k of ['hero','monster','boss','template']){
```

- [ ] **Step 14: Syntax check**

```powershell
$html = Get-Content 'C:\Users\PC\Downloads\taskbar\editor.html' -Raw
$m = [regex]::Matches($html, '(?s)<script>(.*?)</script>')
$i = 0
foreach ($b in $m) { $i++; $f = "$env:TEMP\editor-script-$i.js"; Set-Content -Path $f -Value $b.Groups[1].Value -Encoding UTF8; node --check $f; if ($LASTEXITCODE -ne 0) { "SYNTAX FAIL block $i" } }
"checked $i script block(s)"
```
Expected: `checked 1 script block(s)`, không có `SYNTAX FAIL`.

- [ ] **Step 15: Commit**

```bash
git add editor.html
git commit -m "feat(editor): add item-template declaration kind, icon field, rarity-rate grid, idempotent config migration"
```

---

### Task 4: Editor — xóa code cũ (trang bị / kho đồ / rương test / CSS)

**Files:**
- Modify: `editor.html`

- [ ] **Step 1: Xóa các hàm JS (nguyên hàm, kể cả dòng trống ngăn cách)**

Xóa các hàm sau (tên hàm là anchor duy nhất trong file; xóa từ dòng `function <tên>(` đến dấu `}` đóng hàm):
1. `function getItemScore(it){` — thân trả về công thức score, kết thúc trước `function renderEquipmentDashboard`.
2. `function renderEquipmentDashboard(){` — toàn bộ (render equip grid + inventory grid).
3. `function equipInventoryItem(idx){`
4. `function unequipSlot(slot){`
5. `function discardInventoryItem(idx){`
6. `function autoEquipBest(){`
7. `function scrapCommonItems(){`
8. `function addTestLoot(){`

- [ ] **Step 2: Xóa block event listeners cũ**

Tìm và xóa:
```js
// Hook button click events
$('#btnAutoEquip')?.addEventListener('click', autoEquipBest);
$('#btnScrapCommon')?.addEventListener('click', scrapCommonItems);
$('#btnTestLoot')?.addEventListener('click', addTestLoot);
```

- [ ] **Step 3: Xóa CSS của equip/inventory**

Grep từng selector trong `editor.html` và xóa nguyên rule (kể cả biến thể `.r-*`): `.equip-grid`, `.equip-slot` (+ `.equipped`, `.r-common`, `.r-uncommon`/`.r-magic`, `.r-rare`/`.r-epic`, `.r-legendary`), `.equip-icon`, `.equip-info`, `.equip-stats`, `.inv-grid`, `.inv-card` (+ `.r-*`), `.inv-top`, `.inv-actions`, `.stat-pill`.
Anchor đã xác nhận: `.equip-slot` (~137), `.equip-icon` (~143), `.equip-slot.r-magic/.r-epic` (140-141), `.stat-pill` (~149), `.inv-card.r-magic/.r-epic` (154-155), `.inv-top` (~157).

- [ ] **Step 4: Verify không còn tham chiếu quấn**

```bash
grep -nE "renderEquipmentDashboard|equipInventoryItem|unequipSlot|discardInventoryItem|autoEquipBest|scrapCommonItems|addTestLoot|getItemScore|ITEM_TYPES|RARITIES[^_]|selItems|lblGold|invCount|btnAutoEquip|btnScrapCommon|btnTestLoot|equipGrid|invGrid|rarityRates.*null" editor.html
```
Expected: chỉ còn match liên quan `rarityRates` trong code mới (renderRarityRates/`$('#rarityRates')`); không còn tên hàm đã xóa, không `ITEM_TYPES`, không `selItems`, không `RARITIES` cũ.
Sau đó chạy lại syntax check (lệnh ở Task 3 Step 14). Expected: pass.

- [ ] **Step 5: Commit**

```bash
git add editor.html
git commit -m "refactor(editor): remove equipment/inventory/test-chest UI and dead consumable-item code"
```

---

### Task 5: Game — đọc `rarity_rates` từ config + đổi tên hạng (PowerShell 5.1-safe)

**Files:**
- Modify: `taskbar_game.ps1` (hàm `New-RandomLootItem`, khối roll rarity ~1072–1109)

- [ ] **Step 1: Thay khối roll rarity**

Tìm (bên trong `New-RandomLootItem`, sau dòng `$tmpl = $templates[...]`):
```powershell
    # Roll Rarity: Boss -> 10% Leg, 45% Epic, 45% Magic; Creep -> 0.5% Leg, 5.5% Epic, 24% Magic, 70% Common
    $rRoll = Get-Random -Minimum 0 -Maximum 1000
    $rarity = 'common'
    if ($isBoss) {
        if ($rRoll -lt 100) { $rarity = 'legendary' }
        elseif ($rRoll -lt 550) { $rarity = 'epic' }
        else { $rarity = 'magic' }
    } else {
        if ($rRoll -lt 5) { $rarity = 'legendary' }
        elseif ($rRoll -lt 60) { $rarity = 'epic' }
        elseif ($rRoll -lt 300) { $rarity = 'magic' }
        else { $rarity = 'common' }
    }
```
Thay bằng:
```powershell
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
```

- [ ] **Step 2: Đổi bảng hệ số nhân**

Tìm:
```powershell
    $scale = switch ($rarity) {
        'legendary' { 2.6 }
        'epic'      { 1.9 }
        'magic'     { 1.4 }
        default     { 1.0 }
    }
```
Thay bằng:
```powershell
    $scale = switch ($rarity) {
        'legendary' { 2.6 }
        'rare'      { 1.9 }
        'uncommon'  { 1.4 }
        default     { 1.0 }
    }
```

- [ ] **Step 3: Đổi bảng tiền tố**

Tìm:
```powershell
    $prefix = switch ($rarity) {
        'legendary' { 'Celestial' }
        'epic'      { 'Radiant' }
        'magic'     { 'Mystic' }
        default     { 'Sturdy' }
    }
```
Thay bằng:
```powershell
    $prefix = switch ($rarity) {
        'legendary' { 'Celestial' }
        'rare'      { 'Radiant' }
        'uncommon'  { 'Mystic' }
        default     { 'Sturdy' }
    }
```
(Giữ nguyên `$itemName = "$prefix " + ...` và `desc = "A $rarity [$slot] item..."` — tự theo tên hạng mới.)

- [ ] **Step 4: Parse check (PS 5.1-compatible syntax)**

```powershell
$errs = $null
[void][System.Management.Automation.Language.Parser]::ParseFile('C:\Users\PC\Downloads\taskbar\taskbar_game.ps1', [ref]$null, [ref]$errs)
"Parse errors: $($errs.Count)"
$errs | ForEach-Object { $_.Message }
```
Expected: `Parse errors: 0`

- [ ] **Step 5: Grep không còn hạng cũ**

```bash
grep -nE "'(magic|epic)'|\"(magic|epic)\"" taskbar_game.ps1
```
Expected: không có match nào.

- [ ] **Step 6: Commit**

```bash
git add taskbar_game.ps1
git commit -m "feat(game): read rarity distribution from config rarity_rates, rename tiers to uncommon/rare"
```

---

### Task 6: Hub — đổi tên hạng trong CSS, gacha, bán đồ

**Files:**
- Modify: `hub.html`

- [ ] **Step 1: Đổi biến CSS**

Tìm (khối `:root`):
```css
  --r-magic: #48b8ff;
  --r-epic: #c56eff;
```
Thay bằng:
```css
  --r-uncommon: #48b8ff;
  --r-rare: #c56eff;
```

- [ ] **Step 2: Đổi class selectors**

Từng cặp old→new (giữ nguyên giá trị màu):
- `.item-card.r-magic` → `.item-card.r-uncommon`; `var(--r-magic)` → `var(--r-uncommon)`
- `.item-card.r-epic` → `.item-card.r-rare`; `var(--r-epic)` → `var(--r-rare)`
- `.gacha-result-card.r-magic` → `.gacha-result-card.r-uncommon` (+ `var(--r-magic)` trong cùng rule)
- `.gacha-result-card.r-epic` → `.gacha-result-card.r-rare` (+ `var(--r-epic)`)

- [ ] **Step 3: Đổi text hiển thị tỉ lệ gacha**

Tìm:
```html
        <span style="color:var(--r-magic)">Magic: 35%</span> ·
        <span style="color:var(--r-epic)">Epic: 30%</span> ·
```
Thay bằng:
```html
        <span style="color:var(--r-uncommon)">Uncommon: 35%</span> ·
        <span style="color:var(--r-rare)">Rare: 30%</span> ·
```

- [ ] **Step 4: Đổi map giá bán**

Tìm:
```js
  const rarityMult = {common:1, magic:1.4, epic:1.9, legendary:2.6}[item.rarity || 'common'] || 1;
```
Thay bằng:
```js
  const rarityMult = {common:1, uncommon:1.4, rare:1.9, legendary:2.6}[item.rarity || 'common'] || 1;
```

- [ ] **Step 5: Đổi map roll + mult + prefix trong gacha**

Tìm:
```js
    // Roll rarity: 25% common, 35% magic, 30% epic, 10% legendary
```
và dòng roll ngay sau nó:
```js
    const rarity = roll < 0.10 ? 'legendary' : (roll < 0.40 ? 'epic' : (roll < 0.75 ? 'magic' : 'common'));
```
Thay dòng roll bằng (giữ comment, cập nhật tên):
```js
    // Roll rarity: 25% common, 35% uncommon, 30% rare, 10% legendary
    const rarity = roll < 0.10 ? 'legendary' : (roll < 0.40 ? 'rare' : (roll < 0.75 ? 'uncommon' : 'common'));
```
Tìm:
```js
    const mult = {legendary:2.6, epic:1.9, magic:1.4, common:1.0}[rarity];
```
Thay bằng:
```js
    const mult = {legendary:2.6, rare:1.9, uncommon:1.4, common:1.0}[rarity];
```
Tìm:
```js
    const prefix = {legendary:'Celestial', epic:'Radiant', magic:'Mystic', common:'Sturdy'}[rarity];
```
Thay bằng:
```js
    const prefix = {legendary:'Celestial', rare:'Radiant', uncommon:'Mystic', common:'Sturdy'}[rarity];
```

- [ ] **Step 6: Đổi emoji ternary của gacha result**

Tìm:
```js
          ${rarity === 'legendary' ? '🌟' : rarity === 'epic' ? '✨' : rarity === 'magic' ? '💫' : '⭐'}
```
Thay bằng:
```js
          ${rarity === 'legendary' ? '🌟' : rarity === 'rare' ? '✨' : rarity === 'uncommon' ? '💫' : '⭐'}
```

- [ ] **Step 7: Syntax check toàn bộ script block trong hub**

```powershell
$html = Get-Content 'C:\Users\PC\Downloads\taskbar\hub.html' -Raw
$m = [regex]::Matches($html, '(?s)<script>(.*?)</script>')
$i = 0
foreach ($b in $m) { $i++; $f = "$env:TEMP\hub-script-$i.js"; Set-Content -Path $f -Value $b.Groups[1].Value -Encoding UTF8; node --check $f; if ($LASTEXITCODE -ne 0) { "SYNTAX FAIL block $i" } }
"checked $i script block(s)"
```
Expected: không có `SYNTAX FAIL`.

- [ ] **Step 8: Grep hạng cũ trong hub**

```bash
grep -nE "\b(magic|epic)\b" hub.html
```
Expected: không có match (chữ "magical" trong dialogue không khớp `\b(magic|epic)\b`).

- [ ] **Step 9: Commit**

```bash
git add hub.html
git commit -m "feat(hub): rename rarity tiers to uncommon/rare across css, gacha, sell pricing"
```

---

### Task 7: Kiểm tra xuyên file + bàn giao checklist thủ công

**Files:**
- No file changes (verification only), trừ khi phát hiện sót — khi đó sửa + commit riêng.

- [ ] **Step 1: Repo-wide grep (loại trừ backup + docs)**

```bash
grep -rnE "\b(magic|epic)\b" --include="*.json" --include="*.html" --include="*.ps1" . | grep -v config.json.bak | grep -v node_modules
```
Expected: rỗng. (Nếu còn match: sửa theo Task 3–6 rồi commit `fix: rename leftover rarity tier references`.)

- [ ] **Step 2: Kiểm tra config lần cuối**

Run: `node scripts/verify-config.mjs`
Expected: `config migration verified ✔`

- [ ] **Step 3: Commit (nếu có sửa) hoặc xác nhận sạch**

```bash
git status --porcelain
```
Expected: rỗng.

- [ ] **Step 4: Bàn giao checklist thủ công cho user (spec §5)**

1. Mở `editor.html` (Chrome/Edge) → Mở `config.json` → tab **🎒 Items** hiện đủ 13 template, badge có tóm tắt công dụng.
2. Thêm item mới, khai 2 chỉ số (vd ATK 12, CRIT 0.05) → `Ctrl+S` → mở `config.json` xem `item_templates` có mục mới, không có key `base_*` rỗng.
3. Sửa/Xóa template → JSON cập nhật đúng.
4. Sửa % phân bố hạng cho lệch tổng 100 → hiện cảnh báo ⚠️, vẫn lưu được.
5. Chạy `taskbar_game.ps1` → diệt quái: đồ rơi đúng hạng theo %; thử đặt `legendary = 100` cho Quái thường → mọi đồ rơi là legendary (chứng tỏ game đọc config).
6. Mở `hub.html`: đồ cũ hiển thị đúng màu uncommon/rare, bán đồ đúng giá, gacha chạy được.
7. Mở `config.json.bak` (file cũ) trong editor → không lỗi, tự migrate khi load.

---

## Self-Review (đã chạy)

1. **Spec coverage:** §3.1 khai báo item → Task 3 (Steps 1–10, kind `template`, icon, badge); §3.1/3.2 tỉ lệ rơi + rarity_rates → Task 3 Step 11 + Task 5; §3.2 đổi tên hạng 4 file → Task 2 (config), 5 (game), 6 (hub), 3–4 (editor); §3.3 dọn dẹp → Task 3 Steps 5–6, Task 4; backup → Task 2 Step 1; test thủ công → Task 7 Step 4. Không còn gap.
2. **Placeholder scan:** không có TBD/TODO; mọi step sửa code đều có code đầy đủ; các step xóa dùng anchor hàm/selector đã xác nhận tồn tại.
3. **Type consistency:** `RARITY_TIERS`/`RARITY_LABELS`/`RARITY_RATE_DEFAULTS`/`ICON_CHOICES`/`renderRarityRates`/`RARITY_ROWS` dùng thống nhất giữa Step 1/11/12 và `buildAll`; kind key `template` thống nhất ở `sel`, `data-add`, `buildAll`, `initEmptyStates`, `defaultTemplate`; config key `rarity_rates.{creep,boss}.{common,uncommon,rare,legendary}` thống nhất giữa Task 2/3/5.
