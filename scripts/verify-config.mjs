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
