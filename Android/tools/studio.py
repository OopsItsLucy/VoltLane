#!/usr/bin/env python3
"""Stage the same renderer used by iOS with Android's isolated WebView bridge."""
from pathlib import Path
import shutil

base = Path(__file__).resolve().parents[1]
repo = base.parent
shared = repo / 'VoltLane/Renderer'
main = base / 'app/src/main'
assets = main / 'assets'
studio = assets / 'studio'
studio.mkdir(parents=True, exist_ok=True)
for path in ['Studio.js', *[f'Body-{code}.js' for code in ('CT','HL','J','SA','SP','X2','XF','Y')]]:
    source = shared / path
    if not source.is_file() or source.stat().st_size < 10000:
        raise SystemExit('Missing renderer files. Run bash prepare.sh in Android/.')
    shutil.copyfile(source, studio / path)
html = (shared / 'Studio.html').read_text(encoding="utf-8")
html = html.replace(" 'wasm-unsafe-eval' file:", " 'wasm-unsafe-eval'").replace(
    '<script src="Studio.js">','<script src="android.js"></script>\n<script src="Studio.js">')
if 'file:' in html or html.count('src="android.js"') != 1:
    raise SystemExit("Check WebView markup before shipping")
(studio / 'Studio.html').write_text(html, encoding="utf-8")
shutil.copyfile(shared / 'Report.js', assets / 'Report.js')
for name in ['SDK-Lizenzen.txt', 'Lizenzen.txt']:
    shutil.copyfile(shared / name, assets / 'credits' / name)
shutil.copyfile(repo / 'RenderSource/Quellen.md', assets / 'credits/Quellen.md')
shutil.copyfile(repo / 'VoltLane/Assets/Assets.xcassets/AppIcon.appiconset/iOS.png', main / 'res/drawable-nodpi/voltlane.png')
