from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
manifest = root / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
if manifest.exists():
    source = manifest.read_text(encoding="utf-8")
    updated, count = re.subn(r'android:label="[^"]+"', 'android:label="Buxel"', source, count=1)
    if count:
        manifest.write_text(updated, encoding="utf-8")

print("Buxel platform metadata patched where generated platform files were present.")
