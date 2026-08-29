---
name: sideview-sprite-pipeline
description: Use when creating, generating, or adding a new 2D sideview character, hero, creep, monster, or boss from scratch with automated frame generation, config registration, and validation.
---

# End-to-End 2D Sideview Character Pipeline (PixelLab MCP)

## Overview

This skill automates the complete **A-to-Z creation** of 2D sideview game characters (Heroes, Creeps/Monsters, Bosses) using **PixelLab MCP**. It orchestrates the full pipeline:
1. **Interactive requirement clarification** (Category, Type, Class).
2. **Anchor pose & animation frame generation** (16 frames for Melee, 20 frames for Ranged).
3. **Automated registration into game `config.json`**.
4. **Layout & integrity verification** via `sprite_frame_layout.ps1`.

---

## Phase 1: Input Validation & Interactive Clarification

Before calling any generation tools, the agent MUST verify that all 3 core parameters are known:
1. **Name & Theme**: Display name and visual description (e.g., "Red Long - Dynasty Red Dragon", "Ancient Stone Golem").
2. **Category**: `hero`, `creep`, or `boss`.
3. **Attack Type**: `melee` (16 frames) or `ranged` (20 frames with projectile).

> [!IMPORTANT]
> **Clarification Rule**: If the user has not explicitly provided the **Category** (`hero`/`creep`/`boss`) or **Attack Type** (`melee`/`ranged`), **STOP and ASK** before generating anything:
> - *"Bạn muốn tạo nhân vật này thuộc nhóm nào (Hero, Creep hay Boss)?"*
> - *"Kiểu tấn công là Melee (cận chiến - 16 frame) hay Ranged (đánh xa có đạn - 20 frame)?"*

---

## Phase 2: Specifications & Frame Layout

### Directory Mapping
* `id` = `snake_case` of the character name (e.g., `red_long`, `ancient_golem`, `katty`).
* Target path: `assets/<category>/<id>/` (`assets/hero/<id>`, `assets/creep/<id>`, `assets/boss/<id>`).

### Standard Frame Breakdown

| Frame | Animation State | Count | Generation Rule |
| :--- | :--- | :---: | :--- |
| `01.png` | **Idle 1** | 1 | **Anchor Frame**: Base standing pose from `create_image_pixen`. |
| `02.png` | **Idle 2** | 1 | Idle breathing sway (`animate_image`, `frame_count: 4`, take `index=1`). |
| `03.png` – `09.png` | **Walk Cycle** | 7 | Seamless stepping cycle (`animate_image`, `frame_count: 8`, take `index=1..7`). |
| `10.png` | **Attack 1** | 1 | **Windup Start**: MUST be exact copy of `01.png` for zero-lag trigger. |
| `11.png` | **Attack 2** | 1 | **Anticipation**: Pulling back fist/weapon (`animate_image`, `index=1`). |
| `12.png` | **Attack 3** | 1 | **Impact Strike**: Full forward strike extension (`animate_image`, `index=2` or `3`). |
| `13.png` | **Attack 4** | 1 | **Recovery**: Retracting strike (`animate_image`, follow-through index). |
| `14.png` | **Get Hit** | 1 | **Hurt Recoil**: Peak flinch reaction (`animate_image`, `index=1`). |
| `15.png` | **Death 1** | 1 | **Collapse**: Dropping down / losing balance (`animate_image`, `index=2`). |
| `16.png` | **Death 2** | 1 | **Ground Defeat**: Defeated pose on the floor (`animate_image`, `index=3`). |
| `17.png` – `20.png` | **Projectile** | 4 | *(Ranged only)* 4-frame flying projectile & impact loop. |

---

## Phase 3: Step-by-Step Execution Workflow

### Step 1: Generate Anchor Frame (`01.png`)
Call `create_image_pixen`:
```json
{
  "description": "<detailed appearance>, sideview facing east, 2D retro pixel art sprite, clean silhouette",
  "direction": "east",
  "view": "side",
  "width": 128,
  "height": 128,
  "no_background": true
}
```
* Poll with `get_image(job_id)`.
* Download frame and save as `assets/<category>/<id>/01.png`.
* Extract `anchor_url` (`https://api.pixellab.ai/mcp/images/<job_id>/download`).

### Step 2: Dispatch Animation Jobs in Parallel
Dispatch all remaining animation sequences using `first_frame_url = anchor_url`:

1. **Idle Sway (`02.png`)**:
   ```json
   { "action": "<name> idle breathing and subtle stance sway", "first_frame_url": "<anchor_url>", "frame_count": 4 }
   ```
2. **Walk Cycle (`03.png` - `09.png`)**:
   ```json
   { "action": "<name> walking forward smoothly, moving legs stepping cycle", "first_frame_url": "<anchor_url>", "frame_count": 8 }
   ```
3. **Attack Sequence (`11.png` - `13.png`)**:
   ```json
   { "action": "<name> winding up and delivering powerful forward strike, extending arm/weapon straight forward", "first_frame_url": "<anchor_url>", "frame_count": 4 }
   ```
4. **Hurt & Death Sequence (`14.png` - `16.png`)**:
   ```json
   { "action": "<name> flinching back from heavy damage recoil, collapsing and falling dead onto the ground motionless", "first_frame_url": "<anchor_url>", "frame_count": 4 }
   ```
5. *(If Ranged)* **Projectile (`17.png` - `20.png`)**:
   ```json
   { "action": "<projectile description> flying horizontally forward with magic particle trail and impact burst", "frame_count": 4, "no_background": true }
   ```

### Step 3: Download & Assemble Frames
Run a Python script to assemble the files:
- `10.png` = Copy of `01.png`.
- Download all other indices from their respective job URLs into zero-padded `01.png` to `16.png` (or `20.png`).

---

## Phase 4: Automated `config.json` Registration

Once all frames are downloaded and verified, immediately update `config.json`:

### For Hero (`category == "hero"`):
Add under `heroes.<id>`:
```json
"<id>": {
    "label": "<Display Name>",
    "health": 100,
    "atk": 15,
    "def": 1,
    "speed": 72,
    "atk_speed": 1.2,
    "attack_type": "<melee|range>",
    "attack_range": 36,
    "projectile_speed": 220,
    "crit": 0.1,
    "palette": "crimson"
}
```
*(Note: If `attack_type == "range"`, set `attack_range: 180`, `projectile_speed: 220`)*.

### For Creep / Monster (`category == "creep"`):
Append to `monsters` array:
```json
{
    "id": "<id>",
    "name": "<Display Name>",
    "hp": 40,
    "damage": 5,
    "def": 1,
    "speed": 25,
    "exp": 20,
    "fly_height": 0,
    "attack_type": "<melee|range>",
    "attack_range": 30,
    "projectile_speed": 180,
    "atk_speed": 1.0
}
```

### For Boss (`category == "boss"`):
Append to `bosses` array:
```json
{
    "id": "<id>",
    "name": "<Display Name>",
    "hp": 450,
    "damage": 22,
    "def": 4,
    "speed": 25,
    "exp": 300,
    "fly_height": 0,
    "sprite_scale": 2,
    "attack_type": "<melee|range>",
    "attack_range": 40,
    "projectile_speed": 180,
    "atk_speed": 0.8,
    "spawn_type": "after_time",
    "spawn_value": 60,
    "drop_item": ""
}
```

---

## Phase 5: Verification & Quality Checklist

Run automated layout validation:
```powershell
powershell -ExecutionPolicy Bypass -Command "& { . .\sprite_frame_layout.ps1; Get-CanonicalSpriteFrameFiles -directory 'assets/<category>/<id>' -expectedCount <16|20> }"
```

### Checklist
- [ ] All frames have transparent backgrounds (`RGBA`) at $128 \times 128$.
- [ ] `10.png` matches `01.png` in stance for seamless attack startup.
- [ ] Melee has 16 frames (`01.png` - `16.png`); Ranged has 20 frames (`01.png` - `20.png`).
- [ ] `config.json` updated and validated with valid JSON syntax.
- [ ] `sprite_frame_layout.ps1` returns `IsComplete: True`.
