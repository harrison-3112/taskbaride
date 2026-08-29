import os
import json
import time
import base64
import io
import urllib.request
from PIL import Image

API_KEY = "a2cc05e0-7e0c-4595-89e1-518d07845644"
MCP_URL = "https://api.pixellab.ai/mcp"
SRC_IDLE = "gunner_idle1_pro.png"
OUT_DIR = os.path.join("assets", "hero", "gunner")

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
                print(f"Job {job_id} completed!", flush=True)
                return text
            if "status: failed" in text or "error:" in text.lower():
                raise Exception(f"Job {job_id} failed: {text}")
            status_line = [l for l in text.splitlines() if 'status:' in l or 'eta:' in l]
            print(f"Polling {job_id}: {status_line}", flush=True)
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
            print(f"Saved: {out_path}", flush=True)
            return True
        except Exception as e:
            if attempt == max_retries - 1:
                raise e
            time.sleep(2)

def prepare_anchor_frame():
    os.makedirs(OUT_DIR, exist_ok=True)
    img = Image.open(SRC_IDLE).convert("RGBA")
    bbox = img.getbbox()
    cropped = img.crop(bbox)

    target_h = 118
    target_w = int(cropped.width * (target_h / cropped.height))
    resized = cropped.resize((target_w, target_h), Image.Resampling.LANCZOS)

    canvas = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    paste_x = (128 - target_w) // 2
    paste_y = 124 - target_h
    canvas.paste(resized, (paste_x, paste_y), resized)

    p01 = os.path.join(OUT_DIR, "01.png")
    canvas.save(p01, format="PNG")
    print(f"Prepared 01.png grounded at y=124 ({canvas.size} RGBA).", flush=True)

    buf = io.BytesIO()
    canvas.save(buf, format="PNG")
    b64_str = base64.b64encode(buf.getvalue()).decode("utf-8")
    return b64_str

def main():
    print("=== Generating Ranged Hero: Gunner (Option 1 - 20 Frames Pipeline) ===", flush=True)
    anchor_b64 = prepare_anchor_frame()

    # Step 1: Idle (02.png)
    print("\nStep 1: Generating Idle 2 (02.png)...", flush=True)
    res_idle = call_pixellab_tool("animate_image", {
        "action": "female sniper girl idle breathing and subtle heavy sniper rifle stance sway",
        "first_frame_base64": anchor_b64,
        "frame_count": 4
    })
    idle_id = extract_job_id(res_idle)
    poll_job_until_complete(idle_id)
    download_image_file(f"https://api.pixellab.ai/mcp/images/{idle_id}/download?index=1", os.path.join(OUT_DIR, "02.png"))

    # Step 2: Walk Cycle (03..09.png)
    print("\nStep 2: Generating Walk Cycle (03..09.png)...", flush=True)
    res_walk = call_pixellab_tool("animate_image", {
        "action": "female sniper girl walking forward smoothly holding long sniper rifle, stepping in combat boots cycle",
        "first_frame_base64": anchor_b64,
        "frame_count": 8
    })
    walk_id = extract_job_id(res_walk)
    poll_job_until_complete(walk_id)
    for i in range(1, 8):
        download_image_file(f"https://api.pixellab.ai/mcp/images/{walk_id}/download?index={i}", os.path.join(OUT_DIR, f"{i+2:02d}.png"))

    # Step 3: Attack Windup & Aiming (10.png)
    print("\nStep 3: Generating Attack Aim Stance (10.png)...", flush=True)
    res_aim = call_pixellab_tool("animate_image", {
        "action": "female sniper girl raising long sniper rifle to eye level and aiming down the optical scope horizontally forward",
        "first_frame_base64": anchor_b64,
        "frame_count": 4
    })
    aim_id = extract_job_id(res_aim)
    poll_job_until_complete(aim_id)
    p10_path = os.path.join(OUT_DIR, "10.png")
    download_image_file(f"https://api.pixellab.ai/mcp/images/{aim_id}/download?index=3", p10_path)

    # Step 4: Attack Firing & Recoil (11..13.png)
    print("\nStep 4: Generating Sniper Firing Recoil (11..13.png)...", flush=True)
    with open(p10_path, "rb") as f:
        p10_b64 = base64.b64encode(f.read()).decode("utf-8")

    res_fire = call_pixellab_tool("animate_image", {
        "action": "firing powerful sniper rifle forward with massive fiery muzzle flash, heavy shoulder recoil kick back, casing ejecting, then recovering",
        "first_frame_base64": p10_b64,
        "frame_count": 4
    })
    fire_id = extract_job_id(res_fire)
    poll_job_until_complete(fire_id)
    download_image_file(f"https://api.pixellab.ai/mcp/images/{fire_id}/download?index=1", os.path.join(OUT_DIR, "11.png"))
    download_image_file(f"https://api.pixellab.ai/mcp/images/{fire_id}/download?index=2", os.path.join(OUT_DIR, "12.png"))
    download_image_file(f"https://api.pixellab.ai/mcp/images/{fire_id}/download?index=3", os.path.join(OUT_DIR, "13.png"))

    # Step 5: Hurt & Death (14..16.png)
    print("\nStep 5: Generating Hurt & Death (14..16.png)...", flush=True)
    res_hd = call_pixellab_tool("animate_image", {
        "action": "female sniper flinching back from damage recoil, dropping sniper rifle, collapsing and falling dead onto the ground",
        "first_frame_base64": anchor_b64,
        "frame_count": 4
    })
    hd_id = extract_job_id(res_hd)
    poll_job_until_complete(hd_id)
    download_image_file(f"https://api.pixellab.ai/mcp/images/{hd_id}/download?index=1", os.path.join(OUT_DIR, "14.png"))
    download_image_file(f"https://api.pixellab.ai/mcp/images/{hd_id}/download?index=2", os.path.join(OUT_DIR, "15.png"))
    download_image_file(f"https://api.pixellab.ai/mcp/images/{hd_id}/download?index=3", os.path.join(OUT_DIR, "16.png"))

    # Step 6: Projectile & Impact (17..20.png)
    print("\nStep 6: Generating Sniper Bullet Base (17.png)...", flush=True)
    res_proj_base = call_pixellab_tool("create_image_pixen", {
        "description": "glowing high-caliber armor-piercing sniper bullet with supersonic crimson-gold energy streak trail, sideview flying east, 2D retro pixel art sprite, clean silhouette",
        "direction": "east",
        "view": "side",
        "width": 128,
        "height": 128,
        "no_background": True
    })
    proj_base_id = extract_job_id(res_proj_base)
    poll_job_until_complete(proj_base_id)
    proj_url = f"https://api.pixellab.ai/mcp/images/{proj_base_id}/download"

    print("Step 7: Generating Bullet Flight Loop & Impact Burst (17..20.png)...", flush=True)
    res_proj_anim = call_pixellab_tool("animate_image", {
        "action": "sniper bullet flying horizontally at supersonic speed with energy streak, then bursting into high-impact piercing shockwave explosion",
        "first_frame_url": proj_url,
        "frame_count": 4
    })
    proj_anim_id = extract_job_id(res_proj_anim)
    poll_job_until_complete(proj_anim_id)

    # 17, 18 -> Projectile
    # 19, 20 -> Impact
    for i in range(4):
        download_image_file(f"https://api.pixellab.ai/mcp/images/{proj_anim_id}/download?index={i}", os.path.join(OUT_DIR, f"{17+i:02d}.png"))

    actual_count = len([f for f in os.listdir(OUT_DIR) if f.endswith(".png")])
    print(f"\n=== Completed Gunner! {actual_count}/20 frames downloaded in {OUT_DIR} ===", flush=True)

    # Update config.json
    config_path = "config.json"
    with open(config_path, "r", encoding="utf-8") as f:
        cfg = json.load(f)

    if "heroes" not in cfg:
        cfg["heroes"] = {}

    cfg["heroes"]["gunner"] = {
        "projectile_speed": 340,
        "label": "Gunner (Crimson Sniper)",
        "atk": 28,
        "health": 95,
        "attack_range": 240,
        "def": 1,
        "sprite_scale": 2,
        "palette": "crimson",
        "atk_speed": 0.85,
        "attack_type": "range",
        "crit": 0.25,
        "speed": 68
    }
    cfg["hero_choice"] = "gunner"

    with open(config_path, "w", encoding="utf-8") as f:
        json.dump(cfg, f, indent=4, ensure_ascii=False)
    print("Updated config.json with Gunner as hero_choice!", flush=True)

if __name__ == "__main__":
    main()
