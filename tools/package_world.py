"""Build the offline WKWebView payload. No server, downloads or JIT entitlement."""
import base64
import hashlib
import json
from pathlib import Path
import shutil
import sys

root = Path(__file__).resolve().parents[1]
src = root/'godot/build'
dest = Path(sys.argv[1]) if len(sys.argv)>1 else root/'ios/Runner/RallyAssets/Digital'
dest.mkdir(exist_ok=True,parents=True)
shutil.copyfile(root/'assets/showroom/sunset.jpg', dest/'sunset.jpg')
html = (src/'index.html').read_text(encoding='utf8')
assert 'GODOT_THREADS_ENABLED = false' in html and '<script src="index.js">' in html
manifest = {}
for name in ['index.wasm','index.pck']:
    path = src/name
    size = path.stat().st_size
    assert 0 < size < 64*1024*1024
    chunks = []
    with path.open('rb') as f:
        while block := f.read(768*1024):
            chunk = f'{name}.{len(chunks)}.js'
            (dest/chunk).write_bytes(b'window.rrLoad("'+base64.b64encode(block)+b'");')
            chunks.append(chunk)
    manifest[name] = [size,chunks]
for item in src.glob('index.*'):
    if item.suffix in ('.js','.png'): shutil.copyfile(item,dest/item.name)
loader = (root/'tools/offline_world.js').read_text(encoding='utf8').replace('WORLD_FILES',json.dumps(manifest))
(dest/'offline.js').write_text(loader,encoding='utf8')
html = html.replace('</head>', '<style>canvas{touch-action:none;-webkit-touch-callout:none;user-select:none}</style></head>')
html = html.replace('<script src="index.js">','<script src="offline.js"></script><script src="index.js">')
(dest/'index.html').write_text(html,encoding='utf8')
print('Digital World',[(k,v[0]) for k,v in manifest.items()])
