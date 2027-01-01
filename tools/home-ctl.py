#!/usr/bin/env python3
r"""
Unified Home + Office + Sim Rig Controller (C:\Users\peter\iRacingDeck\tools\home-ctl.py)
Talks directly to Dell Home Assistant (192.168.7.45) + Paddock (127.0.0.1:8199) + Office Midea AC.
Works from Windows PC, Antigravity, Stream Deck, or copied to Mac (just set HA_TOKEN env var).

Usage:
  home-ctl.py status
  home-ctl.py scene <bright|ignition|race|dim|warm|off|showroom>
  home-ctl.py light <overhead|desk|ambient|all> <on|off|1..100> [kelvin]
  home-ctl.py music <play|pause|toggle|next|vol> [0..100] [--sonos]
  home-ctl.py ac <status|on|off|cooler|warmer|auto>
  home-ctl.py rig <wake|showroom|stop>
  home-ctl.py doctor
"""
import json, os, subprocess, sys, urllib.request, urllib.error

HA_URL = os.environ.get('HA_URL', 'http://192.168.7.45').rstrip('/')
PADDOCK_URL = os.environ.get('PADDOCK_URL', 'http://127.0.0.1:8199').rstrip('/')
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def get_token():
    tok = os.environ.get('HA_TOKEN', '').strip()
    if tok:
        return tok
    p = os.path.join(ROOT, 'dash', 'ha.token')
    if os.path.exists(p):
        return open(p, encoding='utf-8').read().strip()
    raise RuntimeError('Missing HA token (set HA_TOKEN or dash/ha.token)')

def ha(path, method='GET', body=None):
    data = json.dumps(body).encode('utf-8') if body is not None else None
    req = urllib.request.Request(
        HA_URL + path, data=data, method=method,
        headers={'Authorization': 'Bearer ' + get_token(), 'Content-Type': 'application/json'}
    )
    with urllib.request.urlopen(req, timeout=10) as r:
        raw = r.read().decode('utf-8', 'replace')
        return json.loads(raw) if raw.strip() else {}

def paddock_do(cmd, arg=''):
    url = f'{PADDOCK_URL}/api/do?c={urllib.request.quote(cmd)}&a={urllib.request.quote(arg)}'
    req = urllib.request.Request(url, headers={'X-Paddock': '1'})
    with urllib.request.urlopen(req, timeout=8) as r:
        return r.read().decode('utf-8', 'replace')

ZONES = {
    'overhead': ['light.office_overhead'],
    'desk': ['light.office_desk_lights'],
    'ambient': ['light.office_ambient'],
    'all': ['light.office_overhead', 'light.office_desk_lights', 'light.office_ambient'],
}

SCENES = {
    'bright': 'office_scene_bright',
    'ignition': 'office_scene_ignition',
    'race': 'office_scene_race',
    'dim': 'office_scene_dim',
    'warm': 'office_scene_warm',
    'off': 'office_scene_off',
}

def cmd_status():
    states = {s['entity_id']: s for s in ha('/api/states')}
    print('=== OFFICE & HOME STATUS ===')
    for label, eid in [
        ('Office Overhead', 'light.office_overhead'),
        ('Office Ambient ', 'light.office_ambient'),
        ('Office Desk    ', 'light.office_desk_lights'),
        ('Office HomePod ', 'media_player.office_office'),
        ('Living Sonos   ', 'media_player.living_room_living_room'),
        ('Family LG OLED ', 'media_player.family_room_tv'),
    ]:
        s = states.get(eid)
        if not s:
            print(f'  {label}: (not found)')
            continue
        a = s.get('attributes', {})
        extra = []
        if a.get('brightness') is not None:
            extra.append(f"{round(a['brightness'] / 255 * 100)}%")
        if a.get('color_temp_kelvin'):
            extra.append(f"{a['color_temp_kelvin']}K")
        if a.get('media_title'):
            extra.append(str(a['media_title']))
        if a.get('volume_level') is not None:
            extra.append(f"vol {round(a['volume_level']*100)}%")
        print(f"  {label}: {s['state']:10} {' | '.join(extra)}")
    # Check native HA climate entities if present, else local Midea state.json
    climates = [s for eid, s in states.items() if eid.startswith('climate.')]
    if climates:
        for c in climates:
            a = c.get('attributes', {})
            print(f"  AC ({c['entity_id']}): {c['state']} | cur={a.get('current_temperature')} target={a.get('temperature')}")
    else:
        st_path = os.path.join(ROOT, 'ac', 'state.json')
        if os.path.exists(st_path):
            ac = json.load(open(st_path, encoding='utf-8'))
            print(f"  Office AC (PC) : {ac.get('text') or ac.get('line') or ac}")

def cmd_scene(name):
    n = name.lower()
    if n == 'showroom':
        print('Showroom:', paddock_do('showroom', 'start'))
        return
    sid = SCENES.get(n)
    if not sid:
        raise SystemExit(f'Unknown scene "{name}". Valid: {", ".join(sorted(list(SCENES) + ["showroom"]))}')
    ha(f'/api/services/script/{sid}', 'POST', {})
    print(f'OK: script.{sid}')

def cmd_light(zone, val, kelvin=None):
    eids = ZONES.get(zone.lower())
    if not eids:
        raise SystemExit(f'Unknown zone "{zone}". Valid: overhead, desk, ambient, all')
    v = val.lower()
    if v in ('off', '0'):
        ha('/api/services/light/turn_off', 'POST', {'entity_id': eids})
        print(f'OK: {zone} OFF')
        return
    data = {'entity_id': eids}
    if v != 'on':
        data['brightness_pct'] = max(1, min(100, int(v)))
    if kelvin is not None:
        k = int(kelvin)
        # Respect Oasis 2000..4000 K limit when ambient is included
        if zone.lower() in ('ambient', 'all'):
            k = max(2000, min(4000, k))
        data['color_temp_kelvin'] = k
    ha('/api/services/light/turn_on', 'POST', data)
    print(f'OK: {zone} -> {data}')

def cmd_music(action, val=None, sonos=False):
    eid = 'media_player.living_room_living_room' if sonos else 'media_player.office_office'
    a = action.lower()
    if a == 'play': ha('/api/services/media_player/media_play', 'POST', {'entity_id': eid})
    elif a == 'pause': ha('/api/services/media_player/media_pause', 'POST', {'entity_id': eid})
    elif a == 'toggle': ha('/api/services/media_player/media_play_pause', 'POST', {'entity_id': eid})
    elif a == 'next': ha('/api/services/media_player/media_next_track', 'POST', {'entity_id': eid})
    elif a == 'vol' and val is not None:
        ha('/api/services/media_player/volume_set', 'POST', {'entity_id': eid, 'volume_level': max(0.0, min(1.0, float(val)/100.0))})
    else:
        raise SystemExit('Usage: music <play|pause|toggle|next|vol <0-100>> [--sonos]')
    print(f'OK: {eid} {a}')

def cmd_ac(action):
    py = os.path.join(ROOT, 'tools', 'python', 'python.exe')
    acpy = os.path.join(ROOT, 'ac', 'ac.py')
    if not os.path.exists(acpy):
        raise SystemExit('ac/ac.py not found')
    r = subprocess.run([py if os.path.exists(py) else sys.executable, acpy, action], capture_output=True, text=True, timeout=25)
    print((r.stdout or r.stderr).strip())

def cmd_rig(action):
    a = action.lower()
    if a == 'wake':
        ha('/api/services/script/sim_rig_wake', 'POST', {})
        print('OK: Wake-on-LAN sent to Sim Rig')
    elif a == 'showroom':
        print('Showroom:', paddock_do('showroom', 'start'))
    elif a == 'stop':
        print('Showroom:', paddock_do('showroom', 'stop'))
    else:
        raise SystemExit('Usage: rig <wake|showroom|stop>')

def cmd_doctor():
    cfg = ha('/api/config')
    print(f"HA Core {cfg.get('version')} | internal_url={cfg.get('internal_url')} | external_url={cfg.get('external_url')}")
    states = ha('/api/states')
    bad = [s['entity_id'] for s in states if s['state'] == 'unavailable' and s['entity_id'].split('.')[0] in ('light', 'climate', 'media_player', 'switch')]
    print(f"Unavailable core entities: {len(bad)} {bad[:10]}")
    diag = ha('/api/diagnostics/config_entry/01M78ZP5ACDQFKA8JQ2XHP0BHH').get('data', {})
    inc = diag.get('config-entry', {}).get('options', {}).get('filter', {}).get('include_entities', [])
    print(f"HomeKit Bridge status={diag.get('status')} | exposed={len(inc)}: {inc}")

def main():
    args = [a for a in sys.argv[1:] if a != '--sonos']
    sonos = '--sonos' in sys.argv[1:]
    if not args or args[0] == 'status': return cmd_status()
    c = args[0].lower()
    if c == 'scene' and len(args) >= 2: return cmd_scene(args[1])
    if c == 'light' and len(args) >= 3: return cmd_light(args[1], args[2], args[3] if len(args) >= 4 else None)
    if c == 'music' and len(args) >= 2: return cmd_music(args[1], args[2] if len(args) >= 3 else None, sonos=sonos)
    if c == 'ac' and len(args) >= 2: return cmd_ac(args[1])
    if c == 'rig' and len(args) >= 2: return cmd_rig(args[1])
    if c == 'doctor': return cmd_doctor()
    print(__doc__)

if __name__ == '__main__':
    main()
