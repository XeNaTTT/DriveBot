"""Generate the mobile payload from repository-owned assets and native constants."""
import json
from pathlib import Path
import re
import shutil

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'godot' / 'data'
OUT.mkdir(exist_ok=True)
shutil.copyfile(ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset/1024.png', OUT/'icon.png')
for path in ('vehicles/sunset_van', 'buildings/sunset_gas', 'buildings/rally_customs', 'buildings/ocean_breeze_hotel'):
    shutil.copyfile(ROOT / 'art_pipeline' / (path+'.glb'), OUT / (path.split('/')[1]+'.glb'))
for name in ('vehicle', 'world'):
    shutil.copyfile(ROOT / 'shared' / (name+'_schema') / 'example.json', OUT / (name+'.json'))
src = (ROOT / 'ios/DriveBotJolt/Sources/RallyTires.h').read_text().split('struct ArcadeDrift {')[1]
values = {}
for key in ('chargeTicks','duration','bonus'):
    raw = re.search(key+r'\[\] = \{([^}]+)',src)[1]
    values[key] = [float(n.strip().rstrip('f')) for n in raw.split(',')]
values['minForward'] = float(re.search(r'minForward = ([.0-9]+)',src)[1])*130
(OUT/'drift.json').write_bytes((json.dumps(values,sort_keys=True)+'\n').encode())
for effect in ('best','tap','boost','bank','pickup','siren','crunch','trick'):
    shutil.copyfile(ROOT / 'ios/Runner/RallyAssets' / (effect+'.wav'), OUT/'ar'/(effect+'.wav'))
