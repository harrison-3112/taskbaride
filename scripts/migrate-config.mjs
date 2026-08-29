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
