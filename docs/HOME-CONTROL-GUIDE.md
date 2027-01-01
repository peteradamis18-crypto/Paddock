# Unified Home, Office & Sim Rig Control Guide (Windows · Mac · iPhone · Siri)

Your Dell Home Assistant OS server (`http://192.168.7.45`) is now the **single source of truth** across your Office, Home, and Sim Rig.

---

## 1. Architecture Overview

| Layer | Role | Endpoint / Hardware |
|---|---|---|
| **Dell HAOS (24/7 Core)** | Single source of truth: lighting zones, canonical scenes, Lutron Picos, HomeKit Bridge, Wake-on-LAN, Tailscale remote tunnel | `http://192.168.7.45` (Dashboard: `/office-control`) |
| **Apple Home & Siri** | Native voice + Mac/iPhone/Watch Control Center via `HASS Bridge:21064` | 3 real RGB/CT zones + 6 canonical scenes + `Sim Rig Wake` |
| **Lutron Caseta Bridge** | Instant zero-cloud physical wall remotes (`Office Desk` & `Office Main` Picos) | `192.168.7.46` -> direct 3-zone & scene control |
| **Windows Sim Rig PC** | Paddock Cockpit OS (`:8199`), Pit Radio (`:8198`), Showroom Mode V2, Stream Deck XL | `192.168.7.13` (MAC `FC:9D:05:05:D0:F7`) |
| **CLI (`tools/home-ctl.py`)** | Zero-dependency Python 3 CLI (works on Windows PC, Antigravity, AND macOS) | `tools/home-ctl.py status \| scene \| light \| music \| ac \| rig \| doctor` |

---

## 2. What Siri & Apple Home Can Control Right Now

All 10 accessories exposed by `HASS Bridge:21064` are real, properly named, and assigned to the **Office** area in HA:

### Real Light Zones (Full Brightness + Color Temp + RGB)
- **Office Overhead** (`light.office_overhead` — Govee Overhead Left + Right)
- **Office Desk** (`light.office_desk_lights` — Govee Desk Left + Right)
- **Office Ambient** (`light.office_ambient` — Oasis Ambient 1, 2, 3)

**Native Siri commands that now work:**
- *"Hey Siri, turn off the office lights"* / *"Turn on the office lights"*
- *"Hey Siri, dim the office lights to 30%"*
- *"Hey Siri, set office lights to warm white"*
- *"Hey Siri, turn off Office Overhead"*
- *"Hey Siri, set Office Desk to red / gold / 40%"*

### Canonical Scene Switches & Sim Rig Wake
- **Office Bright** (`script.office_scene_bright`)
- **Office Ignition** (`script.office_scene_ignition`)
- **Office Race** (`script.office_scene_race`)
- **Office Dim** (`script.office_scene_dim`)
- **Office Warm** (`script.office_scene_warm`)
- **Office Off** (`script.office_scene_off`)
- **Sim Rig Wake** (`script.sim_rig_wake` — Wake-on-LAN to `FC:9D:05:05:D0:F7`)

**Tip for natural Siri phrases (e.g., *"Hey Siri, Office Race"* without saying "turn on"):**
In the Apple Home app on iPhone/Mac, create an Apple Home Scene named **"Office Race"** that toggles the **Office Race** switch ON (or create an Apple Shortcut — see Section 4 below).

---

## 3. Lutron Pico Wall Remotes (Updated Mapping)

- **Desk Pico:** `On` = Desk On · `Off` = Desk Off · `▲/▼` = Desk ±15% · **Center button** = **Office Race** (kills overhead glare instantly)
- **Main Pico:** `On` = **Office Ignition** · `Off` = **Office Off** (all 3 zones) · `▲/▼` = Overhead + Ambient ±15% · **Center button** = Cycle `Bright → Warm → Dim`

---

## 4. Control From Your Mac & iPhone (Home AND Away)

### A. Home Assistant Companion App (iOS + macOS)
1. Open the Home Assistant app on iPhone / Mac and connect to `http://192.168.7.45` (or your Tailscale MagicDNS URL once you tap the Tailscale sign-in link).
2. Open the **`Office & Home`** dashboard in the sidebar (`/office-control`) and set it as default on your phone & Mac.

### B. Apple Shortcuts (Mac Menu Bar + iPhone Widgets + Direct Siri Backup)
Shortcuts bypass HomeKit mDNS completely and work over both LAN and Tailscale:
- **Action:** `Get Contents of URL`
  - **URL:** `http://192.168.7.45/api/services/script/office_scene_race` *(swap `office_scene_race` for `bright`, `ignition`, `dim`, `warm`, `off`, or `sim_rig_wake`)*
  - **Method:** `POST`
  - **Headers:** `Authorization: Bearer <your HA Long-Lived Token>` and `Content-Type: application/json`
  - **Body:** `{}`
- Pin the Shortcut to your **Mac Menu Bar** (`Shortcut Details → Pin in Menu Bar`) and **iPhone Control Center / Lock Screen**.

### C. macOS Terminal CLI (Optional)
Copy `tools/home-ctl.py` to your Mac (zero dependencies — uses built-in Python 3) and set:
```bash
export HA_URL="http://192.168.7.45"
export HA_TOKEN="<your HA token>"
python3 home-ctl.py status
python3 home-ctl.py scene race
python3 home-ctl.py light overhead off
```

---

## 5. Two Quick 30-Second One-Time Sign-Ins (Only You Can Tap)

1. **Enable Away-From-Home Access (Tailscale — already installed & set to auto-boot on Dell HA):**
   - Open your Tailscale auth link (or **HA → Settings → Apps/Add-ons → Tailscale → Open Web UI**) and sign in to your Tailscale account. Install the free Tailscale app on your Mac & iPhone for encrypted control from anywhere.
2. **Add Office Midea AC natively into HA (24/7 Siri + Mac + iPhone AC control even when PC is off):**
   - HA already auto-discovered your AC on LAN (`151732607855164`).
   - Open **HA → Settings → Devices & Services → Add Integration → Midea → Search (`auto`) → Select `151732607855164` → Account** and enter your Midea Air / MSmartHome email & password once.
   - Once added, assign it to the **Office** area and include `climate.*` in `HASS Bridge:21064` (or ask me here and I'll add it to HomeKit & the `Office & Home` dashboard automatically!).
3. **Apple Home Room Sync (if Siri still shows old accessories):**
   - Open Apple Home on iPhone/Mac → move `Office Overhead`, `Office Desk`, and `Office Ambient` into the **Office** room (delete any stale "Office Main Lights" tile if cached).
