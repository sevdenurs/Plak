"""Çeviri denetimi: ./Tests/run.sh çalıştırır.

- Koddaki her arayüz metni Shared/Localizable.xcstrings'te var mı, katalogda kullanılmayan metin kaldı mı?
- Her metnin her dilde çevirisi var mı, %@ gibi yer tutucular aynı mı?
- InfoPlist.xcstrings'teki İngilizce metin Info.plist'tekiyle aynı mı?

Yeni bir dil eklemek için kataloğa o dilin çevirilerini ekle (Xcode'da Localizable.xcstrings → + → dil)
ve aşağıdaki LANGUAGES listesine dil kodunu yaz.
"""
import json
import pathlib
import plistlib
import re
import sys

LANGUAGES = ["en", "tr"]
ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = [*ROOT.glob("App/*.swift"), *ROOT.glob("Widget/*.swift"), *ROOT.glob("Shared/*.swift")]

LITERAL = r'"((?:[^"\\\n]|\\.)*)"'
PATTERNS = [
    # SwiftUI: ilk argümanı düz metin olan görünümler (LocalizedStringKey)
    re.compile(r'\b(?:Text|Button|Toggle|Picker|Label)\(\s*' + LITERAL + r'\s*[,)]'),
    re.compile(r'\.(?:configurationDisplayName|description)\(\s*' + LITERAL + r'\s*\)'),
    re.compile(r'String\(localized:\s*' + LITERAL + r'\s*[,)]'),
    re.compile(r'LocalizedStringResource\s*=\s*' + LITERAL),
]
INTERPOLATION = re.compile(r'\\\((?:[^()]|\([^()]*\))*\)')
SPECIFIER = re.compile(r'%(?:\d+\$)?(?:@|lld|ld|d|f|\.\d+f)')

errors = []


def key_for(literal):
    # Swift: "\(x) is closed" → "%@ is closed" (koddaki bütün ara değerler metin)
    return INTERPOLATION.sub("%@", literal).replace('\\"', '"')


def check_units(name, key, entry, english):
    units = entry.get("localizations", {})
    want = sorted(SPECIFIER.findall(english))
    for lang in LANGUAGES:
        unit = units.get(lang, {}).get("stringUnit", {})
        value = unit.get("value", "")
        if unit.get("state") != "translated" or not value.strip():
            errors.append(f"{name}: '{key}' için {lang} çevirisi yok")
        elif sorted(SPECIFIER.findall(value)) != want:
            errors.append(f"{name}: '{key}' {lang} çevirisinde yer tutucular farklı: '{value}'")


used = {}
for path in SOURCES:
    text = path.read_text()
    for pattern in PATTERNS:
        for m in pattern.finditer(text):
            line = text.count("\n", 0, m.start()) + 1
            used.setdefault(key_for(m.group(1)), f"{path.relative_to(ROOT)}:{line}")

catalog = json.loads((ROOT / "Shared/Localizable.xcstrings").read_text())
strings = catalog["strings"]
for key, where in sorted(used.items()):
    if key not in strings:
        errors.append(f"Localizable.xcstrings: '{key}' yok ({where})")
for key, entry in strings.items():
    if key not in used:
        errors.append(f"Localizable.xcstrings: '{key}' kodda kullanılmıyor")
    check_units("Localizable.xcstrings", key, entry, key)

info = plistlib.loads((ROOT / "App/Info.plist").read_bytes())
for key, entry in json.loads((ROOT / "App/InfoPlist.xcstrings").read_text())["strings"].items():
    english = entry.get("localizations", {}).get("en", {}).get("stringUnit", {}).get("value")
    if info.get(key) != english:
        errors.append(f"InfoPlist.xcstrings: '{key}' İngilizcesi Info.plist'tekiyle aynı değil")
    check_units("InfoPlist.xcstrings", key, entry, english or "")

if errors:
    print("\n".join("  ✗ " + e for e in errors))
    sys.exit(1)
print(f"  ✓ {len(strings)} metin, diller: {', '.join(LANGUAGES)}")
