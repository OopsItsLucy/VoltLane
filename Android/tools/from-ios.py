#!/usr/bin/env python3
"""Optional maintainer task on macOS only. Export catalogues when Apple sources change."""
from pathlib import Path
import json,subprocess,tempfile,sys
check="--check" in sys.argv
def generated(path,data):
 if check:
  if not path.is_file() or path.read_bytes()!=data: raise SystemExit("Stale generated file: "+str(path.name))
 else: path.write_bytes(data)
base=Path(__file__).resolve().parents[1]
assets=base/"app/src/main/assets"
def public(name):return (base.parent/name).read_bytes()
strings=json.loads(public("VoltLane/Localization/Localizable.xcstrings"))["strings"]
for lang in ['de','en','fr','it','nl','es','pt']:
 m={k:v.get("localizations",{}).get(lang,{}).get("stringUnit",{}).get("value",k) for k,v in strings.items() if len(k)<230}
 generated(assets/('strings-'+lang+'.json'),json.dumps(m,ensure_ascii=False,separators=(',',':')).encode())
with tempfile.TemporaryDirectory() as t:
 scan=public("VoltLane/Model/WheelScan.swift").decode().splitlines()
 design=public("VoltLane/Model/WheelDesign.swift").decode().split('/// One photo-derived mesh.')[0]
 body=public("VoltLane/Model/Bodywork.swift").decode().split("    /// Year codes")[0]+"}\n"
 p=Path(t)/"main.swift"
 p.write_text("import Foundation\nfunc L(_ key:String)->String {key}\n"+'\n'.join(scan[34:52]+scan[454:538])+'\n'+design+body+"""
let out = WheelStyle.allCases.filter { $0 != .photo }.map { style in
 let d = WheelDesign(style)
 return ["id":style.rawValue,"title":d.title,"tint":style.tint,"form":d.sceneValue,"diameter":String(style.inches)]
}
let series = BodySeries.allCases.map { s -> [String:String] in
 let extra=s.editions.dropFirst().first
 return ["id":s.rawValue, "family":s.family, "title":s == .truck ? "" : s.name,
         "base":BodyFit(series:s).recommendedWheel.rawValue, "edition":extra?.rawValue ?? "",
         "sport":extra.map { BodyFit(series:s,edition:$0).recommendedWheel.rawValue } ?? "standard",
         "trim":s.darkTrim ? "true":"false","lip":s.canFitLip ? "true":"false"]
}
let catalog = ["Model 3":WheelStyle.classic+WheelStyle.refresh, "Model Y":WheelStyle.originalY+WheelStyle.refreshY,
               "Model S":WheelStyle.modelS,"Model X":WheelStyle.modelX, "Cybertruck": WheelStyle.truck]
let group = catalog.flatMap { name, styles in styles.map{ ["id":$0.rawValue,"name":name] } }
let codes = WheelStyle.factoryCodes.map { key,value in
    ["key":key, "normal":value.standard.rawValue, "bare":value.bare.rawValue, "covered":value.covered.rawValue]
}
let all = ["wheels":out,"series":series,"groups":group,"codes":codes]
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject:all,options:[.sortedKeys,.withoutEscapingSlashes]))
""")
 subprocess.run(['xcrun','swiftc',str(p),'-o',t+'/w'],check=True)
 data=subprocess.check_output([t+'/w'])
 payload=json.loads(data)
 wheels=payload['wheels']
 assert len(wheels)>=52
 generated(assets/'wheels.json',json.dumps(wheels,ensure_ascii=False,separators=(',',':'),sort_keys=True).encode())
 code=['// Generated from Bodywork.swift and WheelDesign.swift by Android/tools/from-ios.py.',
       'package io.github.oopsitslucy.voltlane','','val models=listOf(']
 def quote(value):return json.dumps(value,ensure_ascii=False)
 for row in payload['series']:
  args=','.join(quote(row[k]) for k in ('id','family','title','base','sport','edition'))
  code.append('    Model('+args+','+row['trim']+','+row['lip']+'),')
 code+=[')','val factoryTints=mapOf(']
 code+=['    '+quote(w['id'])+' to '+quote(w['tint'])+',' for w in wheels]
 code+=[')','val wheelFamilies=mapOf(']
 code+=['    '+quote(w['id'])+' to '+quote(w['name'])+',' for w in sorted(payload['groups'],key=lambda x:x['id'])]
 code+=[')','val factoryCodes=mapOf(']
 for row in sorted(payload['codes'],key=lambda x:x['key']):
  targets=[row[k] for k in ('normal','bare','covered')]
  assert all(t in {w['id'] for w in wheels} for t in targets)
  code.append('    '+quote(row['key'])+' to Triple('+','.join(map(quote,targets))+'),')
 code+=[')','']
 generated(base/'app/src/main/kotlin/io/github/oopsitslucy/voltlane/FactoryModels.kt','\n'.join(code).encode())
 print(len(m),"localized entries,",len(wheels),"wheel presets,",len(payload["series"]),"vehicle generations")
