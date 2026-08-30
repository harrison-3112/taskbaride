import os
import json
import time
import base64
import io
import urllib.request
from PIL import Image

API_KEY = "a2cc05e0-7e0c-4595-89e1-518d07845644"
MCP_URL = "https://api.pixellab.ai/mcp"

HEROES_SPECS = [
    {
        "id": "katty_rebel",
        "label": "Katty (Rebel Classic)",
        "source_img": "katty_idle1_pure_sideview.png",
        "action_desc_prefix": "katty anime rebel gunner girl in black crop top and open jacket",
        "stats": {
            "projectile_speed": 260,
            "atk": 18,
            "health": 110,
            "attack_range": 180,
            "def": 2,
            "sprite_scale": 2,
            "palette": "crimson",
            "atk_speed": 1.35,
            "attack_type": "range",
            "crit": 0.12,
            "speed": 75
        }
    },
    {
        "id": "katty_tactical",
        "label": "Katty (Tactical SpecOps)",
        "source_img": "katty_idle1_pure_sideview_cand1.png",
        "action_desc_prefix": "katty anime tactical specops gunner girl in tactical black vest and jacket",
        "stats": {
            "projectile_speed": 280,
            "atk": 20,
            "health": 120,
            "attack_range": 190,
            "def": 3,
            "sprite_scale": 2,
            "palette": "crimson",
            "atk_speed": 1.25,
            "attack_type": "range",
            "crit": 0.15,
            "speed": 72
        }
    },
    {
        "id": "katty_combat",
        "label": "Katty (Anime Combat)",
        "source_img": "katty_idle1_pure_sideview_cand2.png",
        "action_desc_prefix": "katty anime combat gunner girl in black crop top and holster strap",
        "stats": {
            "projectile_speed": 270,
            "atk": 22,
            "health": 105,
            "attack_range": 185,
            "def": 2,
            "sprite_scale": 2,
            "palette": "crimson",
            "atk_speed": 1.4,
            "attack_type": "range",
            "crit": 0.18,
            "speed": 78
        }
    },
    {
        "id": "katty_bomber",
        "label": "Katty (Bomber Jacket)",
        "source_img": "katty_idle1_pure_sideview_cand3.png",
        "action_desc_prefix": "katty anime gunner girl in zipped black bomber jacket",
        "stats": {
            "projectile_speed": 250,
            "atk": 17,
            "health": 130,
            "attack_range": 175,
            "def": 4,
            "sprite_scale": 2,
            "palette": "crimson",
            "atk_speed": 1.2,
            "attack_type": "range",
            "crit": 0.1,
            "speed": 70
        }
    }
]

HEADERS = {
    "Authorization": f"Bearer {API_KEY}",
    "Content-Type": "application/json",
    "Accept": "application/json, text/event-stream"
}

def call_pixellab_tool(tool_name, arguments, retries=8):
    payload = {
        "jsonrpc": "2.0",
        "id": int(time.time() * 1000) % 1000000,
        "method": "tools/call",
        "params": {
            "name": tool_name,
            "arguments": arguments
        }
    }
    data = json.dumps(payload).encode("utf-8")
    for attempt in range(retries):
        try:
            req = urllib.request.Request(MCP_URL, data=data, headers=HEADERS)
            with urllib.request.urlopen(req, timeout=60) as resp:
                resp_text = resp.read().decode("utf-8")
                for line in resp_text.splitlines():
                    if line.startswith("data:"):
                        res_json = json.loads(line[5:].strip())
                        if res_json.get("error"):
                            err_msg = str(res_json["error"])
                            if "rate limit" in err_msg.lower():
                                print(f"Rate limit hit, waiting 12s... (attempt {attempt+1}/{retries})", flush=True)
                                time.sleep(12)
                                continue
                            raise Exception(f"MCP error: {res_json['error']}")
                        content = res_json.get("result", {}).get("content", [])
                        for item in content:
                            if "rate limit" in item.get("text", "").lower():
                                print(f"Rate limit in content, waiting 12s... (attempt {attempt+1}/{retries})", flush=True)
                                time.sleep(12)
                                continue
                        return res_json
        except Exception as e:
            if "rate limit" in str(e).lower():
                print(f"Rate limit exception, waiting 12s... (attempt {attempt+1}/{retries})", flush=True)
                time.sleep(12)
                continue
            if attempt == retries - 1:
                raise e
            time.sleep(4)
    raise Exception(f"Failed calling {tool_name} after {retries} retries")

def extract_job_id(tool_result):
    if not tool_result or "result" not in tool_result:
        raise Exception(f"Invalid tool result: {tool_result}")
    content = tool_result["result"].get("content", [])
    for item in content:
        text = item.get("text", "")
        for line in text.splitlines():
            line_str = line.strip()
            if line_str.startswith("id:"):
                return line_str.split(":", 1)[1].strip()
            if 'job_id="' in line_str:
                return line_str.split('job_id="')[1].split('"')[0]
    raise Exception(f"Could not find job_id in: {tool_result}")

def poll_job_until_complete(job_id, timeout=300, interval=5):
    start_time = time.time()
    while time.time() - start_time < timeout:
        res = call_pixellab_tool("get_image", {"job_id": job_id})
        content = res["result"].get("content", [])
        for item in content:
            text = item.get("text", "")
            if "status: completed" in text or "download:" in text:
                return text
            if "status: failed" in text or "error:" in text.lower():
                raise Exception(f"Job {job_id} failed: {text}")
        time.sleep(interval)
    raise Exception(f"Job {job_id} timed out after {timeout}s")

def download_image_file(url, out_path, max_retries=3):
    for attempt in range(max_retries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "TaskbarGame/1.0"})
            with urllib.request.urlopen(req, timeout=30) as resp:
                data = resp.read()
                with open(out_path, "wb") as f:
                    f.write(data)
            with Image.open(out_path) as img:
                img = img.convert("RGBA")
                if img.size != (128, 128):
                    img = img.resize((128, 128), Image.Resampling.NEAREST)
                img.save(out_path, format="PNG")
            return True
        except Exception as e:
            if attempt == max_retries - 1:
                raise e
            time.sleep(2)

def prepare_anchor_frame(src_path, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    img = Image.open(src_path).convert("RGBA")
    bbox = img.getbbox()
    cropped = img.crop(bbox)

    target_h = 118
    target_w = int(cropped.width * (target_h / cropped.height))
    resized = cropped.resize((target_w, target_h), Image.Resampling.LANCZOS)

    canvas = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    paste_x = (128 - target_w) // 2
    paste_y = 124 - target_h
    canvas.paste(resized, (paste_x, paste_y), resized)

    p01 = os.path.join(out_dir, "01.png")
    canvas.save(p01, format="PNG")

    buf = io.BytesIO()
    canvas.save(buf, format="PNG")
    b64_str = base64.b64encode(buf.getvalue()).decode("utf-8")
    return b64_str

def generate_hero_frames(hero):
    hid = hero["id"]
    hlabel = hero["label"]
    src_img = hero["source_img"]
    prefix = hero["action_desc_prefix"]
    out_dir = os.path.join("assets", "hero", hid)

    print(f"\n=======================================================", flush=True)
    print(f"Generating 20 Frames for Hero: {hlabel} ({hid})...", flush=True)
    print(f"=======================================================", flush=True)

    anchor_b64 = prepare_anchor_frame(src_img, out_dir)
    print(f"[{hid}] Grounded 01.png prepared.", flush=True)

    # 1. Idle (02.png)
    print(f"[{hid}] Step 1: Generating Idle 2 (02.png)...", flush=True)
    res_idle = call_pixellab_tool("animate_image", {
        "action": f"{prefix} idle breathing and subtle handgun stance sway",
        "first_frame_base64": anchor_b64,
        "frame_count": 4
    })
    idle_id = extract_job_id(res_idle)
    poll_job_until_complete(idle_id)
    download_image_file(f"https://api.pixellab.ai/mcp/images/{idle_id}/download?index=1", os.path.join(out_dir, "02.png"))

    # 2. Walk Cycle (03..09.png)
    print(f"[{hid}] Step 2: Generating Walk Cycle (03..09.png)...", flush=True)
    res_walk = call_pixellab_tool("animate_image", {
        "action": f"{prefix} walking forward smoothly, stepping in combat boots cycle",
        "first_frame_base64": anchor_b64,
        "frame_count": 8
    })
    walk_id = extract_job_id(res_walk)
    poll_job_until_complete(walk_id)
    for i in range(1, 8):
        download_image_file(f"https://api.pixellab.ai/mcp/images/{walk_id}/download?index={i}", os.path.join(out_dir, f"{i+2:02d}.png"))

    # 3. Attack Windup & Aiming (10.png)
    print(f"[{hid}] Step 3: Generating Attack Aim Stance (10.png)...", flush=True)
    res_aim = call_pixellab_tool("animate_image", {
        "action": f"{prefix} raising right arm with handgun straight forward to aim directly at enemy target",
        "first_frame_base64": anchor_b64,
        "frame_count": 4
    })
    aim_id = extract_job_id(res_aim)
    poll_job_until_complete(aim_id)
    p10_path = os.path.join(out_dir, "10.png")
    download_image_file(f"https://api.pixellab.ai/mcp/images/{aim_id}/download?index=3", p10_path)

    # 4. Attack Firing & Recoil (11..13.png)
    print(f"[{hid}] Step 4: Generating Firing Recoil with Muzzle Flash (11..13.png)...", flush=True)
    with open(p10_path, "rb") as f:
        p10_b64 = base64.b64encode(f.read()).decode("utf-8")

    res_fire = call_pixellab_tool("animate_image", {
        "action": f"{prefix} firing handgun straight forward with bright orange-red muzzle flash burst, gun recoil kick back, then recovering to aim stance",
        "first_frame_base64": p10_b64,
        "frame_count": 4
    })
    fire_id = extract_job_id(res_fire)
    poll_job_until_complete(fire_id)
    download_image_file(f"https://api.pixellab.ai/mcp/images/{fire_id}/download?index=1", os.path.join(out_dir, "11.png"))
    download_image_file(f"https://api.pixellab.ai/mcp/images/{fire_id}/download?index=2", os.path.join(out_dir, "12.png"))
    download_image_file(f"https://api.pixellab.ai/mcp/images/{fire_id}/download?index=3", os.path.join(out_dir, "13.png"))

    # 5. Hurt & Death (14..16.png)
    print(f"[{hid}] Step 5: Generating Hurt & Death (14..16.png)...", flush=True)
    res_hd = call_pixellab_tool("animate_image", {
        "action": f"{prefix} flinching back from damage recoil, collapsing and falling dead onto the ground motionless",
        "first_frame_base64": anchor_b64,
        "frame_count": 4
    })
    hd_id = extract_job_id(res_hd)
    poll_job_until_complete(hd_id)
    download_image_file(f"https://api.pixellab.ai/mcp/images/{hd_id}/download?index=1", os.path.join(out_dir, "14.png"))
    download_image_file(f"https://api.pixellab.ai/mcp/images/{hd_id}/download?index=2", os.path.join(out_dir, "15.png"))
    download_image_file(f"https://api.pixellab.ai/mcp/images/{hd_id}/download?index=3", os.path.join(out_dir, "16.png"))

    # 6. Copy standard Handgun Projectiles (17..20.png) from assets/hero/katty/
    katty_base = os.path.join("assets", "hero", "katty")
    for f in ["17.png", "18.png", "19.png", "20.png"]:
        src_f = os.path.join(katty_base, f)
        dst_f = os.path.join(out_dir, f)
        if os.path.exists(src_f):
            with Image.open(src_f) as img:
                img.save(dst_f, format="PNG")
        else:
            # Fallback copy
            pass

    actual_count = len([f for f in os.listdir(out_dir) if f.endswith(".png")])
    print(f"[{hid}] Successfully completed {actual_count}/20 frames in {out_dir}!", flush=True)

def main():
    print("=== Generating All 4 Katty Hero Variants (80 Frames Total) ===", flush=True)

    for hero in HEROES_SPECS:
        generate_hero_frames(hero)

    # Update config.json
    print("\nUpdating config.json with all 4 heroes...", flush=True)
    config_path = "config.json"
    with open(config_path, "r", encoding="utf-8") as f:
        cfg = json.load(f)

    if "heroes" not in cfg:
        cfg["heroes"] = {}

    for hero in HEROES_SPECS:
        hid = hero["id"]
        cfg["heroes"][hid] = {
            "label": hero["label"]
        }
        cfg["heroes"][hid].update(hero["stats"])

    cfg["hero_choice"] = "katty_combat"

    with open(config_path, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=4, ensure_ascii=False)
    print("Updated config.json with all 4 Katty heroes!", flush=True)

if __name__ == "__main__":
    main()
