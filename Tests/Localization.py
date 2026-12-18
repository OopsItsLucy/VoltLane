"""Static regression checks for all local languages. No remote services."""
import json
import plistlib
import re
from collections import Counter
from pathlib import Path

root = Path(__file__).resolve().parents[1]
src = root / 'VoltLane'
languages = set('de en fr es it nl pt'.split())
info = plistlib.loads((root / 'Support/Info.plist').read_bytes())
assert set(info['CFBundleLocalizations']) == languages
assert info['CFBundleDisplayName'] == info['CFBundleName'] == 'VoltLane'
app_name = '$' + '{applicationName}'


def placeholders(text):
    return Counter(re.findall(r'\{[0-9]+\}|\$\{applicationName\}', text))


def catalog(name):
    data = json.loads((src / 'Localization' / (name + '.xcstrings')).read_text())
    assert data['sourceLanguage'] == 'de' and data['strings']
    for key, entry in data['strings'].items():
        loc = entry['localizations']
        assert set(loc) == languages, (name, key, set(loc))
        for lang, item in loc.items():
            value = item['stringUnit']['value']
            assert item['stringUnit']['state'] == 'translated' and value.strip(), (lang, key)
            assert placeholders(key) == placeholders(value), (lang, key, value)
            if name == 'AppShortcuts':
                assert value.count(app_name) == 1, (lang, key)
            if lang == 'de' and name != 'InfoPlist':
                assert value == key, (name, key, value)
    return data['strings']


ui = catalog('Localizable')
system_labels = catalog('InfoPlist')
phrases = catalog('AppShortcuts')
assert len(phrases) == 8
assert 'NSFaceIDUsageDescription' in system_labels
assert 'NSLocalNetworkUsageDescription' in system_labels
assert 'NSBluetoothAlwaysUsageDescription' in system_labels
assert 'bluetooth-central' in info['UIBackgroundModes']
assert 'bluetooth-peripheral' not in info['UIBackgroundModes']
assert info['NSBluetoothAlwaysUsageDescription'] == system_labels['NSBluetoothAlwaysUsageDescription']['localizations']['de']['stringUnit']['value']
sources = '\n'.join(path.read_text() for path in sorted(src.rglob('*.swift')))
calls = re.findall(r'(?<![\w.])L\(\s*("(?:\\.|[^"\\])*")', sources)
assert len(calls) >= 800
for literal in calls:
    # Formatted values and names must be arguments, never part of a lookup key.
    assert r'\(' not in literal, literal
    key = json.loads(literal)
    assert key in ui, ('missing localization', key)
for key in phrases:
    assert key.replace(app_name, r'\(.applicationName)') in sources, key

titles = set()
for lang in sorted(languages):
    file = 'Anleitung.md' if lang == 'de' else 'Guide-' + lang + '.md'
    guide = (src / 'Renderer' / file).read_text()
    chapter = re.findall(r'^#{2,3} (.*)$', guide, re.MULTILINE)
    assert len(chapter) == 15 and chapter[0] not in titles, (file, chapter[:1])
    titles.add(chapter[0])
    assert not re.search(r'@\d{2,}|##?SITE#|#[A-Z]+#', guide), file
    for term in ('vehicle_device_data', 'vehicle_cmds', 'vehicle_charging_cmds', 'vehicle_location',
                 'https://auto.example.org/snowflake/return.html', '.well-known/appspecific/com.tesla.3p.public-key.pem',
                 'iPhone-aktualisieren.command', 'VoltLane-Studio'):
        assert term in guide, (file, term)
    for key in ('Namen übernehmen','Schild ansehen','Not a Tesla App verbinden','Fertig','Türen',
                'Einrichtung starten','Mit Tesla anmelden','Bereits angemeldet? Jetzt prüfen'):
        assert ui[key]['localizations'][lang]['stringUnit']['value'] in guide, (file,key)
print(f"{len(languages)} languages · {len(ui)} UI keys, {len(system_labels)} system texts, "
      f"{len(phrases) * len(languages)} Siri phrases, {len(calls)} lookups and 105 offline chapters checked.")
