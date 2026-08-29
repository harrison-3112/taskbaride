---
name: item-creation-pipeline
description: Use when creating, generating, or adding new items, equipment, weapons, armor, relics, or accessories to the game from natural language descriptions of item concept and effects.
---

# End-to-End Item Creation Pipeline (PixelLab MCP)

## Overview

This skill automates the complete creation of game items, equipment, and relics from simple user descriptions of **general theme/name** and **effects/utility**. It handles:
1. **Intelligent slot & stat mapping**: Automatically derives the item slot (`weapon`, `armor`, `accessory`, `relic`) and balanced base stats from the described utility.
2. **Pixel art icon generation**: Generates a transparent pixel art icon via PixelLab MCP (`create_image_pixen`) and saves to `assets/item/<id>.png`.
3. **Automated `config.json` registration**: Registers the item template into the game's `item_templates` array.
4. **Verification**: Verifies image dimensions (128x128 RGBA) and valid JSON syntax.

---

## Phase 1: Slot & Stat Mapping Engine

When the user describes an item's concept and effects, map them to the game's supported slots and stats:

### 1. Slot Determination

| Described Concept / Function | Item Slot | Primary Focus |
| :--- | :---: | :--- |
| Swords, daggers, bows, guns, staves, offensive bracelets | `weapon` | ATK, Crit, Attack Speed |
| Shields, armor, mail, vests, helms, gauntlets, cloaks | `armor` | Health, DEF, Damage reduction |
| Rings, amulets, boots, coins, necklaces, pendants | `accessory` | Speed, EXP %, Gold %, Health |
| Magic orbs, crystals, hourglasses, totems, fangs, charms | `relic` | Lifesteal, Crit, ATK Speed, Drop Rate |

### 2. Supported Base Stat Keys & Ranges

| Stat Key | Description | Typical Value Range | Example Effect |
| :--- | :--- | :---: | :--- |
| `base_atk` | Flat attack damage bonus | `5` – `25` | "Tăng sát thương", "Chém mạnh" |
| `base_health` | Flat maximum HP bonus | `30` – `80` | "Tăng máu", "Tăng sức sống" |
| `base_def` | Flat damage reduction | `1` – `5` | "Tăng giáp", "Giảm sát thương" |
| `base_speed` | Movement speed bonus | `6` – `16` | "Tăng tốc chạy", "Di chuyển nhanh" |
| `base_atk_speed` | Attack speed percentage bonus | `0.10` – `0.30` (+10%–30%) | "Tăng tốc đánh", "Bắn nhanh" |
| `base_crit` | Critical strike chance | `0.05` – `0.15` (+5%–15%) | "Tăng tỉ lệ bạo kích" |
| `base_lifesteal` | Lifesteal percentage | `0.04` – `0.10` (+4%–10%) | "Hút máu khi đánh" |
| `base_exp_pct` | Bonus EXP gain percentage | `0.10` – `0.25` (+10%–25%) | "Tăng điểm kinh nghiệm" |
| `base_gold_pct` | Bonus gold gain percentage | `0.15` – `0.35` (+15%–35%) | "Tăng tỉ lệ rơi vàng" |
| `base_drop_rate` | Bonus loot drop chance | `0.03` – `0.08` (+3%–8%) | "Tăng tỉ lệ rớt đồ" |

---

## Phase 2: Step-by-Step Execution Workflow

### Step 1: Generate Icon via PixelLab MCP

Call `create_image_pixen`:
```json
{
  "description": "<detailed visual description of the item>, RPG equipment item icon, 2D retro pixel art sprite, clean silhouette, centered on transparent background",
  "direction": "east",
  "view": "side",
  "width": 128,
  "height": 128,
  "no_background": true
}
```

1. Extract `job_id` and poll with `get_image(job_id)` until `status: completed`.
2. Download the frame from `https://api.pixellab.ai/mcp/images/<job_id>/download?index=0`.
3. Save to `assets/item/<id>.png` (ensuring 128x128 RGBA).

### Step 2: Register into `config.json`

Read `config.json`, find `item_templates`, and append or update the item entry:
```json
{
    "id": "<id>",
    "name": "<Display Name>",
    "slot": "<weapon|armor|accessory|relic>",
    "icon": "assets/item/<id>.png",
    "base_atk": 15,
    "base_crit": 0.08
}
```
*(Only include non-zero stats relevant to the item's utility)*.

---

## Phase 3: Python Automation Script Template

When executing this skill, use this standalone script to generate the icon and register the item automatically:

```python
import os
import json
import time
import urllib.request
from PIL import Image

API_KEY = "a2cc05e0-7e0c-4595-89e1-518d07845644"
MCP_URL = "https://api.pixellab.ai/mcp"

def create_item(item_id, item_name, slot, visual_desc, stats):
    out_path = os.path.join("assets", "item", f"{item_id}.png")
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    headers = {
        "Authorization": f"Bearer {API_KEY}",
        "Content-Type": "application/json",
        "Accept": "application/json, text/event-stream"
    }

    # 1. Generate icon
    payload = {
        "jsonrpc": "2.0", "id": 1, "method": "tools/call",
        "params": {
            "name": "create_image_pixen",
            "arguments": {
                "description": f"{visual_desc}, RPG equipment item icon, 2D retro pixel art sprite, clean silhouette",
                "width": 128, "height": 128, "no_background": True
            }
        }
    }
    req = urllib.request.Request(MCP_URL, data=json.dumps(payload).encode("utf-8"), headers=headers)
    with urllib.request.urlopen(req) as resp:
        body = resp.read().decode("utf-8")
        job_id = [l.split("id:")[1].strip() for l in body.splitlines() if l.strip().startswith("id:")][0]

    # Poll
    while True:
        p_poll = {"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "get_image", "arguments": {"job_id": job_id}}}
        req_poll = urllib.request.Request(MCP_URL, data=json.dumps(p_poll).encode("utf-8"), headers=headers)
        with urllib.request.urlopen(req_poll) as resp:
            text = resp.read().decode("utf-8")
            if "completed" in text:
                break
        time.sleep(4)

    # Download
    dl_url = f"https://api.pixellab.ai/mcp/images/{job_id}/download?index=0"
    urllib.request.urlretrieve(dl_url, out_path)
    with Image.open(out_path) as img:
        img.convert("RGBA").resize((128, 128)).save(out_path, format="PNG")

    # 2. Register to config.json
    with open("config.json", "r", encoding="utf-8") as f:
        cfg = json.load(f)
    if "item_templates" not in cfg:
        cfg["item_templates"] = []

    item_entry = {"id": item_id, "name": item_name, "slot": slot, "icon": f"assets/item/{item_id}.png"}
    item_entry.update(stats)

    # Replace or append
    cfg["item_templates"] = [t for t in cfg["item_templates"] if t["id"] != item_id] + [item_entry]
    with open("config.json", "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=4, ensure_ascii=False)
    print(f"Created and registered {item_name} successfully!")
```

---

## Phase 4: Quality Checklist

- [ ] Item `id` is clean snake_case (`phoenix_feather`, `dragon_scale_shield`).
- [ ] Icon is saved at `assets/item/<id>.png` with transparent background RGBA ($128 \times 128$).
- [ ] `slot` is one of `weapon`, `armor`, `accessory`, `relic`.
- [ ] Base stats are balanced and aligned with the user's described utility.
- [ ] `item_templates` in `config.json` is updated with valid JSON formatting.
