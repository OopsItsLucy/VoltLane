#!/usr/bin/env python3
"""Optional maintainer task on macOS only. Export catalogues when Apple sources change."""
from pathlib import Path
import json,subprocess,tempfile
base=Path(__file__).resolve().parents[1]
assets=base/"app/src/main/assets"
def public(name):return (base.parent/name).read_bytes()
strings=json.loads(public("VoltLane/Localization/Localizable.xcstrings"))["strings"]
for lang in ['de','en','fr','it','nl','es','pt']:
 m={k:v.get("localizations",{}).get(lang,{}).get("stringUnit",{}).get("value",k) for k,v in strings.items() if len(k)<230}
 (assets/('strings-'+lang+'.json')).write_text(json.dumps(m,ensure_ascii=False,separators=(',',':')))
with tempfile.TemporaryDirectory() as t:
 scan=public("VoltLane/Model/WheelScan.swift").decode().splitlines()
 design=public("VoltLane/Model/WheelDesign.swift").decode().split('/// One photo-derived mesh.')[0]
 p=Path(t)/"main.swift"
 p.write_text("import Foundation\nfunc L(_ key:String)->String {key}\n"+'\n'.join(scan[34:52]+scan[454:538])+'\n'+design+"""
let out = WheelStyle.allCases.filter { $0 != .photo }.map { style in
 let d = WheelDesign(style)
 return ["id":style.rawValue,"title":d.title,"tint":style.tint,"form":d.sceneValue,"diameter":String(style.inches)]
}
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject:out,options:[.sortedKeys]))
""")
 subprocess.run(['xcrun','swiftc',str(p),'-o',t+'/w'],check=True)
 data=subprocess.check_output([t+'/w'])
 assert len(json.loads(data))>=20
 (assets/'wheels.json').write_bytes(data)
print(len(m),"localized entries and",len(json.loads(data)),"wheel presets")
