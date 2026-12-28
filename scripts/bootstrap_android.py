"""Generate Flutter Android scaffold without touching authored Dart sources."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
android = ROOT / "android"
flutter = shutil.which("flutter")
if flutter is None:
    raise SystemExit("Install Flutter and add flutter to PATH.")

if not android.exists():
    with tempfile.TemporaryDirectory() as tmp:
        target = Path(tmp) / "aac_adaptive_poc"
        subprocess.run(
            [flutter, "create", "--platforms=android", "--org",
             "com.giandomenicodonofrio", "--project-name", "aac_adaptive_poc",
             "--no-pub", str(target)],
            check=True,
        )
        shutil.copytree(target / "android", android)

manifest = android / "app/src/main/AndroidManifest.xml"
text = manifest.read_text(encoding="utf-8")
if 'android.permission.NFC' not in text:
    text = text.replace("<application", '<uses-permission android:name="android.permission.NFC" />\n    <uses-feature android:name="android.hardware.nfc" android:required="false" />\n    <application', 1)
if 'android.permission.INTERNET' not in text:
    text = text.replace("<application", '<uses-permission android:name="android.permission.INTERNET" />\n    <application', 1)
if 'android.permission.RECORD_AUDIO' not in text:
    text = text.replace("<application", '<uses-permission android:name="android.permission.RECORD_AUDIO" />\n    <application', 1)
if 'android.intent.action.TTS_SERVICE' not in text:
    tts = '<intent><action android:name="android.intent.action.TTS_SERVICE" /></intent>'
    if "<queries>" in text:
        text = text.replace("<queries>", "<queries>\n        " + tts, 1)
    else:
        text = text.replace("</manifest>", "<queries>" + tts + "</queries>\n</manifest>")
text = re.sub(r'android:label="[^"]+"', 'android:label="Comunicatore"', text, count=1)
# Exclude experimental telemetry from standard Android cloud/device transfer backups.
for attribute, resource in [
    ("android:fullBackupContent", "@xml/caa_backup_rules"),
    ("android:dataExtractionRules", "@xml/caa_data_extraction_rules"),
]:
    if attribute not in text:
        text = text.replace("<application", f'<application {attribute}="{resource}"', 1)
manifest.write_text(text, encoding="utf-8")
xml_dir = android / "app/src/main/res/xml"
xml_dir.mkdir(parents=True, exist_ok=True)
for name in ("caa_backup_rules.xml", "caa_data_extraction_rules.xml"):
    shutil.copyfile(ROOT / "android_native" / name, xml_dir / name)

gradle = android / "app/build.gradle.kts"
if not gradle.exists():
    gradle = android / "app/build.gradle"
source = gradle.read_text(encoding="utf-8")
source = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24', source)
source = re.sub(r'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 24', source)
gradle.write_text(source, encoding="utf-8")
activity = android / "app/src/main/kotlin/com/giandomenicodonofrio/aac_adaptive_poc/MainActivity.kt"
activity.parent.mkdir(parents=True, exist_ok=True)
shutil.copyfile(ROOT / "android_native/MainActivity.kt", activity)
print("Android scaffold ready. Run flutter pub get, then flutter run.")
