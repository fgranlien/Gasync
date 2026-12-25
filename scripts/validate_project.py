from pathlib import Path
import plistlib
import re
import sys
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parents[1]
project = (root / "Gasync.xcodeproj/project.pbxproj").read_text(encoding="utf-8")
errors = []

app_sources = sorted((root / "Gasync").rglob("*.swift"))
test_sources = sorted((root / "GasyncTests").rglob("*.swift"))
for source in app_sources + test_sources:
    marker = f"{source.name} in Sources"
    if project.count(marker) < 2:
        errors.append(f"{source.relative_to(root)} mangler i Sources build phase")

lines = project.splitlines()
definitions = []
for index, line in enumerate(lines):
    match = re.match(r"^\s*([A-Z0-9]{24})(?: /\*.*?\*/)? = \{", line)
    if not match:
        continue
    nearby = "\n".join(lines[index:index + 4])
    if "isa =" in nearby:
        definitions.append(match.group(1))
duplicates = sorted({value for value in definitions if definitions.count(value) > 1})
if duplicates:
    errors.append(f"Dupliserte Xcode-objekt-ID-er: {', '.join(duplicates)}")

defined = set(definitions)
referenced = set(re.findall(r"\b[A-Z0-9]{24}\b", project))
missing = sorted(referenced - defined)
if missing:
    errors.append(f"Xcode-referanser uten definisjon: {', '.join(missing)}")

with (root / "Gasync/Info.plist").open("rb") as handle:
    info = plistlib.load(handle)
ET.parse(root / "Gasync.xcodeproj/xcshareddata/xcschemes/Gasync.xcscheme")

background_id = info.get("BGTaskSchedulerPermittedIdentifiers", [])
if background_id != ["no.fgranlien.Gasync.sync"]:
    errors.append("Uventet BGTaskSchedulerPermittedIdentifiers")
if "fetch" not in info.get("UIBackgroundModes", []):
    errors.append("Mangler fetch background mode")
for key in ["NSHealthShareUsageDescription", "NSHealthUpdateUsageDescription"]:
    if not info.get(key):
        errors.append(f"Mangler {key}")

background_source = (root / "Gasync/Services/BackgroundSyncManager.swift").read_text(encoding="utf-8")
if background_id and background_id[0] not in background_source:
    errors.append("Background-identifikator er ikke lik i Info.plist og Swift-kilde")
if 'PRODUCT_BUNDLE_IDENTIFIER = no.fgranlien.Gasync;' not in project:
    errors.append("Uventet bundle identifier")
if "IPHONEOS_DEPLOYMENT_TARGET = 26.0;" not in project:
    errors.append("Prosjektet må targete iOS 26")
if project.count("SDKROOT = iphoneos;") != 2:
    errors.append("Debug og Release må bruke iOS SDK")
healthkit_source = (root / "Gasync/Services/HealthKitStore.swift").read_text(encoding="utf-8")
if ".heartRateVariabilityRMSSD" in healthkit_source:
    errors.append("RMSSD må slås opp via rå identifikator for Xcode 26-kompatibilitet")

for path in [root / "README.md", root / "Gasync/Info.plist", *app_sources, *test_sources]:
    text = path.read_text(encoding="utf-8")
    for forbidden in ["-----BEGIN PRIVATE KEY-----", "GARMIN_PERSONAL_API_KEY="]:
        if forbidden in text:
            errors.append(f"Mulig hemmelighet i {path.relative_to(root)}")

if errors:
    print("Prosjektvalidering feilet:", file=sys.stderr)
    for error in errors:
        print(f"- {error}", file=sys.stderr)
    raise SystemExit(1)

print(f"OK: {len(app_sources)} app-filer, {len(test_sources)} testfiler, Info.plist og delt scheme validert.")
