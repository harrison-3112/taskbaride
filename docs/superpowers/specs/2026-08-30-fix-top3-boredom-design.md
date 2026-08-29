# Fix Top 3 Boredom Issues — Design (plan-only) — v2

- **Ngày:** 2026-08-30 (v2 — cập nhật theo quyết định của user)
- **Trạng thái:** Chờ user review. Deliverable = kế hoạch chi tiết, KHÔNG hiện thực trong vòng này.
- **Mục tiêu:** 3 điều nhàm chán: (1) zero agency, (2) mọi đợt combat giống nhau + độ khó sụp đổ, (3) vòng lặp phần thưởng yếu.

**Thay đổi v2 so với v1 (theo user):**
- ❌ Bỏ ranged creep (frost_skeleton giữ nguyên melee).
- ❌ Bỏ flying creep.
- ❌ Bỏ Elite hoàn toàn (không roll, không khai def).
- ✅ Giữ: Boss respawn chu kỳ 180s + tier scaling.
- ❌ Bỏ toàn bộ Fix 3 cũ (affix/dead-stats, feedback balloon, persistence trong config.json).
- ✅ Thêm S1-1: gold faucet + hub "trang bị đang sở hữu" bán được ở cửa hàng (KHÔNG auto-sell common).
- ✅ Thêm S1-2: file save game riêng trong folder game (tách khỏi config.json).
- ✅ Thêm S2-3: chết mất 20% vàng + thời gian hồi sinh theo level.
- ✅ Nova Shot xác nhận dạng AoE. ✅ Gộp gold faucet vào phạm vi.

---

## Constraint inventory

```
CONSTRAINTS (từ code hiện tại):
- Engine: 1 file WinForms/GDI+ (taskbar_game.ps1), tick 33ms (line 1819), data-driven qua config.json.
- Hotkey đã đăng ký: id 1/2/3 = G/H/J (1813-1815), HotkeyFilter (44-58) có OnExit/OnPause/OnRest.
- Save-Config atomic pattern (tmp + move, 277-282) — tái dùng cho save.json.
- Hub (hub.html) đọc/ghi config.json cho gold/inventory/equipped_items; đã có tab SELL 30% giá
  (renderSellGrid, calcSellPrice) và gacha 200 vàng (line 1010).
- Editor (editor.html) làm việc trên config.json (templates/monsters/bosses).
- Test-BossSpawnReady (1040-1049) hỗ trợ after_time/after_level/after_kills; boss hiện spawn
  1 lần/session qua BossSpawned dict (1051-1065).
- Hero chết: Damage-Hero (1231-1243) → hồi sinh sau revive_seconds full HP, KHÔNG mất gì (1249-1258).
- Kill-Monster (1214-1229) chỉ cộng EXP — không có vàng.
- Get-HeroStats (797-854) tính revive từ base_hero.revive_seconds tĩnh (config 292).
- Normalize-Config (223-275) là điểm chèn default cho mọi field mới.
- Hero dmg +10%/level lũy tiến (config 286-289) — boss tier scaling phải đuổi kịp mũ này.

UNKNOWN / UNVERIFIED:
- editor.html có ghi inventory/equipped_items không (cần kiểm tra khi làm S1-2).
- Conflict hotkey Ctrl+Shift+K (hiếm; fallback tray menu).
```

---

## S1-2 — File save game riêng (làm đầu tiên, nền cho mọi thứ khác)

**File:** `save.json` ở game root, cạnh config.json.

**Nội dung:**
```json
{
  "gold": 0,
  "hero": { "level": 1, "exp": 0, "kills": 0 },
  "inventory": [],
  "equipped_items": { "weapon": null, "armor": null, "accessory": null, "relic": null }
}
```

**Engine (taskbar_game.ps1):**
- Hàm mới `Load-SaveGame` / `Save-SaveGame` — chép pattern atomic của `Save-Config` (277-282).
- `Normalize-Config` (223-275) **một lần migration**: nếu chưa có save.json → tạo từ `config.json` hiện tại (gold/inventory/equipped_items) + level 1 → ghi save.json → **xóa 3 field đó khỏi config.json** (sau khi hub+editor đã trỏ sang save.json trong cùng bước).
- Engine đọc gold/inventory/equipped từ save.json; `Collect-LootItem` (1145-1163) ghi vào save.json thay vì config.
- **Throttle ghi:** dirty-flag; timer tick ghi tối đa 1 lần/10s khi có thay đổi + luôn ghi trong `Fast-Exit` (1758) trước `Form.Close()`. (Không ghi mỗi kill — tránh churn.)

**Hub (hub.html):** đổi load/save từ config.json sang save.json cho gold/inventory/equipped (hiện dùng `cfg.gold`, `cfg.inventory` — tìm/đổi nguồn). Templates/monsters/bosses vẫn config.json.
**Editor (editor.html):** config.json giữ nguyên cho templates/entities; nếu có chức năng sửa inventory/equipped thì trỏ sang save.json (kiểm tra lúc làm).

---

## S1-1 — Gold faucet + hub trang bị đang sở hữu

**Công thức một dòng, boss tự scale theo tier vì dựa trên exp:**
```json
"economy": { "gold_per_exp": 0.2 }
```
- `Kill-Monster` (1214-1229): `gold += max(1, round(m.exp × gold_per_exp))` → creep exp 20-28 = 4-6 vàng/kill (~80-100 vàng/phút ở nhịp spawn hiện tại → 1 gacha/2-2.5 phút). Boss exp 300+ = 60+ vàng, tier cao tự nhân theo `exp ×1.5^tier`.
- Cộng vào `save.json.gold` qua dirty-flag (S1-2).
- Tuỳ chọn polish: 1 dòng text vàng nhỏ góc overlay (không bắt buộc — vàng đã thấy ở hub).

**Hub — "Trang bị đang sở hữu":**
- Giữ nguyên KHÔNG auto-sell common.
- Panel tổng hợp: 4 slot equipped + toàn bộ inventory, item đang mặc được đánh dấu, mỗi item có nút 💰 SELL (30% giá — dùng lại `calcSellPrice`). Tab SELL hiện có chỉ là selling view; panel mới là view quản lý (xem stat/rarity/slot, quyết định bán gì).

---

## Fix 1 — Skill chủ động "Nova Shot" (AoE — đã chốt)

**Hành vi:** 1 phím → AoE nổ quanh hero, damage mọi quái sống trong bán kính, cooldown. Phần còn lại giữ tự động.

**Config:**
```json
"base_hero": { "skill": { "name": "Nova Shot", "cooldown": 12.0, "damage_mult": 5.0, "radius": 140.0 } }
```

**Engine touch points (taskbar_game.ps1):**
| Vị trí | Thay đổi |
|---|---|
| `HotkeyFilter` (44-58) | Thêm `public Action OnSkill;` + nhánh `id == 4` |
| `RegisterHotKey` (1813-1815) | id 4, vk `0x4B` (K), flag `0x4006`; unregister ở `Fast-Exit` (1760-1763) + cleanup (1854-1858) |
| `Init-World` (869-896) | `$script:Skill = @{ cd = 0.0 }` |
| `Cast-Skill` (hàm mới) | Guard: hero alive + không Paused. Với mọi quái action ≠ 'Die' và `abs(m.x − hero.x) ≤ radius`: `dmg = max(1, hero.dmg × mult − m.dfn)`; reuse `Add-Spark`/`Add-FloatText`/`Kill-Monster` (1214-1229); FX `Add-Ring` tại hero; set cd |
| `Update-World` (1477) | `Skill.cd -= dt` đặt ở ĐẦU hàm, trước early-return RestMode (1478-1493) để cooldown vẫn chạy khi rest |
| `Draw-World` khu hero (1671-1684) | Pip cooldown 6×3px cạnh health bar (xanh = sẵn sàng, xám = đang hồi) — bắt buộc, không có HUD thì không ai biết khi nào bấm |
| Tray menu (1597-1602) | Item "Nova Shot (Ctrl+Shift+K)" |

**Balance:** cooldown 12s vs spawn 3s → giá trị cao nhất khi dồn ~5+ quái ⇒ ra quyết định "bấm bây giờ hay chờ". Nova ×5 = 75 dmg level 1; boss T1 450 HP → ~1/6 máu. Scale theo hero.dmg nên không mai một.

---

## Fix 2 — Boss respawn theo chu kỳ + tier scaling (áp dụng — đã chốt)

- Config mỗi boss thêm `"respawn_interval": 180`.
- `Spawn-Bosses` (1051-1065): thay `BossSpawned[id] = $true` bằng `BossNextSpawn[id]` (TimeAccum lần kế). Spawn đầu vẫn theo `spawn_type/after_time` (60s/120s). Khi boss chết (`Kill-Monster` thấy `isBoss`) → hẹn `TimeAccum + respawn_interval`, `BossTier[id]++`.
- `New-CombatEntity` (1006-1025) nhận `tier`: **HP ×1.6^tier**, dmg ×1.3^tier, exp ×1.5^tier; text spawn `"BOSS: name (T2)"`. Gold rơi từ boss tự theo exp (S1-1).
- **Đối trọng độ khó:** boss HP mũ 1.6/tier đuổi kịp hero dmg mũ 1.1/level — hết sụp đổ.

### 2e. Áp lực spawn tăng dần (đã chốt: giữ)
- `Update-World` block spawn (1496-1501): `interval = max(spawn_interval_min, spawn_interval − level × shrink)`.
- Config: `"spawn_interval_min": 1.2`, `"spawn_shrink_per_level": 0.05`. ~15 dòng. Nếu muốn gọn tối đa có thể bỏ — boss tier đã đủ chống sụp đổ.

**Đã loại khỏi Fix 2 (theo user):** ranged creep (2a), flying creep (2b), elite (2c).

---

## S2-3 — Chết có cái giá

**Penalty vàng:** trong `Damage-Hero` (1231-1243) khi hp ≤ 0: `gold = max(0, floor(gold × 0.8))`, float text "−20% GOLD", dirty-flag save. (Penalty theo % nên tự cân với gold faucet — không phá economy.)

**Hồi sinh theo level:** `Get-HeroStats` (797-854) thay `revive` tĩnh bằng:
```json
"revive_base": 3.0, "revive_per_level": 0.5, "revive_cap": 15.0
```
`revive = clamp(revive_base + (level−1) × revive_per_level, revive_base, revive_cap)` — level 1 = 3s (như hiện tại), level 10 = 7.5s, trần 15s. Reset tự chạy qua `Reset-HeroStats` khi level-up. Config cũ có `revive_seconds: 3` (config 292) → mapping sang `revive_base`, sau đó deprecated.

> ✅ **Đã chốt (user):** level càng cao → hồi sinh **càng lâu** (`revive_per_level: +0.5`) — chết càng đắt khi tài sản càng lớn, khớp penalty 20% vàng.

---

## Thứ tự triển khai

| # | Việc | Effort | Lý do |
|---|---|---|---|
| 1 | S1-2 save.json + migration + hub/editor trỏ nguồn | ~80 dòng | Nền — từ đây mọi thứ persist đúng chỗ |
| 2 | S1-1 gold faucet + panel trang bị ở hub | ~30 + ~60 dòng UI | Vòng lặp kinh tế sống lại |
| 3 | Fix 1 Nova Shot AoE | ~60 dòng | Agency tức thì |
| 4 | Fix 2 boss respawn + tier | ~40 dòng | Chống sụp đổ độ khó |
| 5 | S2-3 death penalty + revive scaling | ~20 dòng | Chết giờ có ý nghĩa |
| 6 | 2e spawn curve | ~15 dòng | Đã chốt: giữ |

## Verification

1. `pwsh -File .\taskbar_game.ps1`; `error.log` rỗng sau khởi động + 2 phút.
2. S1-2: chạy lần 1 → save.json sinh ra với gold/inventory migrate từ config.json; lên level 3, thoát, chạy lại → vẫn level 3; config.json không còn field inventory/equipped.
3. S1-1: giết 10 quái → vàng tăng đúng công thức trong hub; bán 1 item ở hub → vàng +30% giá.
4. Fix 1: Ctrl+Shift+K → AoE trúng quái trong bán kính; pip đầy sau 12s; bấm khi chết/paused → no-op.
5. Fix 2: boss T1 chết → 180s sau "BOSS: … (T2)" với HP ≈ ×1.6; gold boss nhận đúng exp tier mới.
6. S2-3: chết khi có 100 vàng → còn 80, text "−20% GOLD"; hồi sinh lâu hơn khi level cao hơn.
7. Hub/editor sau S1-2: mở hub → vàng/inventory đúng từ save.json; editor sửa template vẫn lưu config.json hoạt động.

## Rủi ro

- **Nhiều writer trên save.json** (engine + hub + editor): cùng pattern atomic write; hub/editor chỉ ghi khi user thao tác nên xung đột thực tế thấp — nhưng KHÔNG để hub mở khi engine đang ghi là an toàn nhất (ghi nhận, out of scope).
- Migration một lần: phải chạy đúng 1 lần — guard bằng sự tồn tại của save.json, không dựa vào field config.
- Hotkey K conflict (hiếm) → tray menu fallback.
- Boss tier + respawn 180s: nếu gold faucet làm game cuốn quá, tune `respawn_interval`/`gold_per_exp` — cả hai đều là config.

## Còn lại ngoài phạm vi (ghi nhận)

- "Phần thưởng phẳng" (rarity chỉ là multiplier, desc giống nhau) **vẫn còn** — user đã chủ động bỏ affix/feedback. Vòng lặp chính giờ là: giết quái → vàng → hub (mua/gacha/bán) → mạnh hơn → boss tier cao hơn.
- 4 stat chết (lifesteal/exp_pct/gold_pct/drop_rate trên item) vẫn là no-op — hub bán chúng vẫn lừa người chơi cho tới khi kích hoạt (việc đã bị loại).
