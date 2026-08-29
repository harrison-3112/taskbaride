# Thiết kế: Tab Items trong editor — khai báo item + tỉ lệ rơi theo hạng

- **Ngày:** 2026-08-30
- **Phạm vi file:** `editor.html`, `config.json`, `taskbar_game.ps1`, `hub.html`
- **Trạng thái:** Đã duyệt (người dùng xác nhận trong hội thoại)

## 1. Bối cảnh & vấn đề

Tab hiện tại "🎒 Item & Trang Bị" trong `editor.html` gồm 3 khu: Trang bị đang mặc
(`equipped_items`), Kho hành trang (`inventory`), Cấu hình tỉ lệ rơi. Người chơi muốn
tab này trở thành nơi **khai báo item trong config**: tạo mới / xóa item, khai báo công
dụng (chỉ số), và cấu hình **tỉ lệ rơi theo từng hạng độ hiếm**.

Các vấn đề hiện trạng phát hiện khi khảo sát:

1. Item "gốc" thật sự nằm ở `item_templates` (13 mục) — game dùng nó để sinh đồ rơi,
   nhưng editor **không có UI nào** quản lý nó.
2. Bộ soạn thảo `cfg.items` (item tiêu hao: heal/buff/shield/exp_boost) tồn tại trong
   JS (`KINDS.item`) nhưng **không có DOM nào gắn vào** — mã chết; game cũng không đọc
   `cfg.items`. Field `drop_item` của boss (select từ `cfg.items`) cũng bị game bỏ qua.
3. Bảng phân bố hạng trong game (`New-RandomLootItem`) **hardcode**:
   - Quái thường: 70% common / 24% magic / 5.5% epic / 0.5% legendary
   - Boss: 45% magic / 45% epic / 10% legendary / 0% common
   `loot_system.rarities[*].weight` trong config chỉ mang hình thức — game không đọc.
4. Tên hạng hiện dùng `common / magic / epic / legendary`; người dùng chuẩn hóa thành
   `common / uncommon / rare / legendary` (đổi hẳn, không chỉ đổi nhãn).

Game engine chỉ hỗ trợ **7 loại chỉ số** equipment: `atk, health, def, crit, speed,
atk_speed, exp_pct`; template khai báo tương ứng qua key `base_*`.

## 2. Mục tiêu

- Tab Items = nơi khai báo item trong config: **tạo mới / sửa / xóa** `item_templates`,
  khai báo **công dụng** (chỉ số) của từng item.
- Khu tỉ lệ rơi: giữ tỉ lệ rơi quái/boss, thêm **% phân bố hạng** chỉnh được và game
  đọc thật (thay hardcode).
- Chuẩn hóa tên hạng: `common / uncommon / rare / legendary` đồng bộ cả 4 file.
- Bỏ khỏi editor: khu Trang bị đang mặc, Kho hành trang (chức năng vẫn còn trong game
  và hub — chỉ editor không còn quản lý).

## 3. Thiết kế chi tiết

### 3.1 Tab "🎒 Items" (thay thế panel-item)

Hai khu vực, không còn phần khác:

**A. Khai báo Item (`item_templates`)** — Hướng A đã chọn: danh sách bên trái +
form bên phải, tái dùng trọn bộ máy list/form sẵn có của editor (mô hình `KINDS`):

| Nhóm | Field | Ghi config |
|---|---|---|
| Thông tin | ID (tự chuẩn hóa, chống trùng, kiểu `id`) | `id` |
| Thông tin | Tên hiển thị (text) | `name` |
| Thông tin | Slot — select: Weapon/Armor/Accessory/Relic | `slot` |
| Thông tin | Icon — dropdown 13 PNG hiện có trong `assets/item/` + ô nhập đường dẫn thủ công | `icon` |
| Công dụng | 7 ô số cố định: ATK, HEALTH, DEF, CRIT (0–1), SPEED, ATK SPEED, EXP% | `base_atk`, `base_health`, `base_def`, `base_crit`, `base_speed`, `base_atk_speed`, `base_exp_pct` |

- Ô công dụng **bỏ trống = không khai báo** — editor chỉ ghi `base_*` key khi có giá
  trị (không ghi `0` rác), khớp cách game kiểm tra `ContainsKey`.
- Thêm item mới: template mặc định `item_moi_<n>`, slot `weapon`, không có công dụng.
- Xóa item: confirm; xóa khỏi `item_templates`. Bản thể đồ đã rơi trong `inventory`
  là dữ liệu độc lập, không bị đụng tới.
- Badge trong danh sách: tên + tóm tắt công dụng + slot (vd `ATK 12 · CRIT 5% · Weapon`).
- Icon dropdown lấy từ danh sách tĩnh trong editor (13 file hiện biết) — đủ dùng vì
  icon mới phải được copy vào `assets/item/` bằng tay trước; ô text cho phép đường
  dẫn tùy chỉnh.

**B. Tỉ lệ rơi & phân bố hạng (`loot_system`)**

- Giữ 2 ô cũ: `creep_drop_rate`, `boss_drop_rate` (0–1) — xác suất có rơi đồ.
- Thêm bảng **% phân bố hạng 2 hàng × 4 cột** (hàng: Quái thường / Boss; cột:
  Common/Uncommon/Rare/Legendary). Mặc định trùng khớp hành vi hardcode hiện tại:
  - Quái thường: `70 / 24 / 5.5 / 0.5`
  - Boss: `0 / 45 / 45 / 10`
- Config lưu tại `loot_system.rarity_rates.creep.<hạng>` và
  `loot_system.rarity_rates.boss.<hạng>` — đơn vị % (số thập phân 1 chữ số).
- Game (`New-RandomLootItem`) đọc `rarity_rates` qua `Get-CfgNum` với fallback bằng
  đúng các giá trị mặc định trên → chỉnh % trong editor tác động thật.
- Tổng % mỗi hàng ≠ 100 → editor **cảnh báo** (hiển thị tổng) nhưng vẫn cho lưu; game
  dùng phân bố tương đối nên không lỗi.
- Bỏ hiển thị "💰 Vàng" trong tab (gold do hub quản lý; `cfg.gold` giữ nguyên).

### 3.2 Đổi tên hạng độ hiếm (migrate một lần, idempotent)

`magic → uncommon`, `epic → rare` tại:

1. **`config.json`**
   - Mọi `rarity` trong `inventory` và `equipped_items` (giá trị `magic`/`epic`).
   - Thay block `loot_system.rarities` (label/color/affix/weight — game không đọc)
     bằng `loot_system.rarity_rates` (mục 3.1).
   - Dọn các key `base_lifesteal`, `base_gold_pct`, `base_drop_rate` trong templates
     (game bỏ qua — gây ảo giác khai báo được).
   - **Backup `config.json` → `config.json.bak`** trước khi migrate.
2. **`taskbar_game.ps1`**
   - Bảng hệ số nhân: `'uncommon' { 1.4 }`, `'rare' { 1.9 }` (giữ `legendary` 2.6,
     `common` 1.0).
   - Tiền tố tên giữ nguyên ý nghĩa: `Mystic` (uncommon), `Radiant` (rare),
     `Celestial` (legendary), `Sturdy` (common).
   - Roll rarity chuyển sang đọc `rarity_rates` (mục 3.1), bỏ hardcode.
3. **`editor.html`** — hằng RARITIES, map mult/prefix còn sót, class CSS
   `r-magic`/`r-epic` → `r-uncommon`/`r-rare`.
4. **`hub.html`** — biến CSS `--r-magic`/`--r-epic` → `--r-uncommon`/`--r-rare`, mọi
   map `{magic:…, epic:…}` (mult bán đồ, prefix gacha, roll gacha 25/35/30/10 — giữ
   nguyên tỉ lệ gacha, chỉ đổi tên key), template literal `r-${rarity}` tự theo.

### 3.3 Dọn dẹp editor

- Xóa section HTML Trang bị + Kho hành trang trong `panel-item`; xóa JS:
  `renderEquipmentDashboard`, `equipInventoryItem`, `unequipSlot`,
  `discardInventoryItem`, `autoEquipBest`, `scrapCommonItems`, `addTestLoot`,
  `getItemScore` + event listeners kèm theo + CSS `.equip-*`, `.inv-*`. Giữ lại
  `SLOT_LABELS` (badge của danh sách template vẫn dùng tên slot).
- Xóa `KINDS.item` (`cfg.items`), field `drop_item` trong `KINDS.boss`, type
  `selItems` trong `buildField`, `normalizeEntityArray(cfg.items, …)`.
- `normalize()` giữ `item_templates` + khi load file cũ chưa migrate thì tự migrate
  idempotent: đổi giá trị `rarity` (`magic→uncommon`, `epic→rare`) trong
  `inventory`/`equipped_items`, thay `rarities` cũ bằng `rarity_rates` mặc định nếu
  thiếu, dọn `base_lifesteal`/`base_gold_pct`/`base_drop_rate` khỏi templates.

## 4. Luồng dữ liệu

```
editor.html ──sửa──> config.json (item_templates, loot_system.rarity_rates, rarity)
                        │                │
         taskbar_game.ps1 đọc─┘        hub.html đọc (gacha/shop/inventory)
```

- Editor mở config qua File System Access API, ghi thẳng file (giữ nguyên luồng hiện có).
- Game đọc config khi khởi động; loot rơi → `inventory`/`equipped_items` ghi ngược
  config (luồng hiện có, không đổi).

## 5. Kiểm thử (thủ công — project không có test tự động)

1. Mở `config.json` trong editor → tab Items hiện đúng 13 template hiện có.
2. Tạo item mới, đặt 2 chỉ số → Lưu (Ctrl+S) → mở JSON xem `item_templates` có mục
   mới đúng key `base_*`, không có key rác.
3. Sửa/Xóa template → JSON cập nhật đúng; template không có công dụng nào vẫn hợp lệ.
4. Sửa % phân bố hạng (để tổng ≠ 100) → hiện cảnh báo tổng; lưu ok.
5. Chạy `taskbar_game.ps1` → diệt quái nhiều lần: đồ rơi có hạng; với % đặt cực đoan
   (vd legendary 100%) mọi đồ rơi đều legendary → chứng tỏ game đọc config thật.
6. Mở `hub.html`: inventory đồ cũ (đã migrate) hiển thị đúng màu/tên hạng uncommon/
   rare; bán đồ tính đúng mult; gacha chạy được.
7. Mở config cũ (bản `.bak` chưa migrate) trong editor → không lỗi, normalize migrate
   im lặng khi load.

## 6. Rủi ro & biện pháp

| Rủi ro | Biện pháp |
|---|---|
| Config localStorage cũ của editor (file handle + tên file) | Không đụng — luồng mở file giữ nguyên |
| File config cũ chưa migrate mở vào editor | `normalize()` migrate idempotent khi load |
| Mất dữ liệu khi migrate | Backup `config.json.bak` trước khi ghi |
| Game đang chạy giữ config trong bộ nhớ | Người dùng khởi động lại game sau khi đổi config (quy trình hiện có) |
| Sót chuỗi `magic`/`epic` | Grep toàn repo sau khi sửa: `magic|epic` chỉ còn trong `hub.html` phần copy StoryNS (nếu có) hoặc không còn |

## 7. Ngoài phạm vi (YAGNI)

- Gacha của hub giữ tỉ lệ riêng 25/35/30/10 (chỉ đổi tên key) — không nối vào
  `rarity_rates`.
- Không thêm UI quản lý `inventory`/`equipped_items` mới; không đổi luật stat hero.
- Không thêm chỉ số mới ngoài 7 loại game hỗ trợ.
