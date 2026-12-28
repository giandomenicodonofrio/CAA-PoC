"""Generate Flutter Android scaffold without touching authored Dart sources."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from android_toolchain import apply as pin_android_toolchain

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

pin_android_toolchain(android)

manifest = android / "app/src/main/AndroidManifest.xml"
text = manifest.read_text(encoding="utf-8")
for permission in ("READ_HEART_RATE", "READ_HEART_RATE_VARIABILITY"):
    name = f"android.permission.health.{permission}"
    if name not in text:
        text = text.replace("<application", f'<uses-permission android:name="{name}" />\n    <application', 1)
if "com.google.android.apps.healthdata" not in text:
    package = '<package android:name="com.google.android.apps.healthdata" />'
    if "<queries>" in text:
        text = text.replace("<queries>", "<queries>\n        " + package, 1)
    else:
        text = text.replace("</manifest>", "<queries>" + package + "</queries>\n</manifest>")
if ".PermissionsRationaleActivity" not in text:
    text = text.replace("</application>", """
        <activity android:name=".PermissionsRationaleActivity" android:exported="true">
            <intent-filter>
                <action android:name="androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE" />
            </intent-filter>
        </activity>
        <activity-alias android:name=".ViewPermissionUsageActivity"
            android:exported="true"
            android:targetActivity=".PermissionsRationaleActivity"
            android:permission="android.permission.START_VIEW_PERMISSION_USAGE">
            <intent-filter>
                <action android:name="android.intent.action.VIEW_PERMISSION_USAGE" />
                <category android:name="android.intent.category.HEALTH_PERMISSIONS" />
            </intent-filter>
        </activity-alias>
    </application>""", 1)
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
for permission in ("FOREGROUND_SERVICE", "FOREGROUND_SERVICE_MICROPHONE",
                   "POST_NOTIFICATIONS", "WAKE_LOCK", "FOREGROUND_SERVICE_CONNECTED_DEVICE",
                   "BLUETOOTH_CONNECT"):
    name = f"android.permission.{permission}"
    if f'android:name="{name}"' not in text:
        text = text.replace("<application", f'<uses-permission android:name="{name}" />\n    <application', 1)
if 'android:name="android.permission.BLUETOOTH_SCAN"' not in text:
    text = text.replace("<application", '<uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />\n    <application', 1)
if 'android:name="android.hardware.bluetooth_le"' not in text:
    text = text.replace("<application", '<uses-feature android:name="android.hardware.bluetooth_le" android:required="false" />\n    <application', 1)
text = text.replace('android:foregroundServiceType="microphone"', 'android:foregroundServiceType="microphone|connectedDevice"')
if ".SensoryService" not in text:
    text = text.replace("</application>", """
        <service android:name=".SensoryService" android:exported="false"
            android:foregroundServiceType="microphone|connectedDevice" android:stopWithTask="false" />
    </application>""", 1)
manifest.write_text(text, encoding="utf-8")
xml_dir = android / "app/src/main/res/xml"
xml_dir.mkdir(parents=True, exist_ok=True)
for name in ("caa_backup_rules.xml", "caa_data_extraction_rules.xml"):
    shutil.copyfile(ROOT / "android_native" / name, xml_dir / name)

gradle = android / "app/build.gradle.kts"
if not gradle.exists():
    gradle = android / "app/build.gradle"
source = gradle.read_text(encoding="utf-8")
source = re.sub(r'minSdk\s*=\s*(?:flutter\.minSdkVersion|24)', 'minSdk = 26', source)
source = re.sub(r'minSdkVersion\s+(?:flutter\.minSdkVersion|24)', 'minSdkVersion 26', source)
if "androidx.health.connect:connect-client" not in source:
    if gradle.suffix == ".kts":
        source += '\n dependencies {\n    implementation("androidx.health.connect:connect-client:1.1.0")\n    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")\n}\n'
    else:
        source += '\n dependencies {\n    implementation "androidx.health.connect:connect-client:1.1.0"\n    implementation "org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1"\n}\n'
if "junit:junit:4.13.2" not in source:
    if gradle.suffix == ".kts":
        source += '\n dependencies {\n    testImplementation("junit:junit:4.13.2")\n}\n'
    else:
        source += '\n dependencies {\n    testImplementation "junit:junit:4.13.2"\n}\n'
if "androidx.test:runner:" not in source:
    if gradle.suffix == ".kts":
        source += '\n dependencies {\n    androidTestImplementation("androidx.test:runner:1.6.2")\n    androidTestImplementation("androidx.test.ext:junit:1.2.1")\n}\n'
    else:
        source += '\n dependencies {\n    androidTestImplementation "androidx.test:runner:1.6.2"\n    androidTestImplementation "androidx.test.ext:junit:1.2.1"\n}\n'
if "testInstrumentationRunner" not in source:
    runner = ('testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"'
              if gradle.suffix == ".kts" else 'testInstrumentationRunner "androidx.test.runner.AndroidJUnitRunner"')
    source = source.replace("defaultConfig {", "defaultConfig {\n        " + runner, 1)
gradle.write_text(source, encoding="utf-8")
activity = android / "app/src/main/kotlin/com/giandomenicodonofrio/aac_adaptive_poc/MainActivity.kt"
activity.parent.mkdir(parents=True, exist_ok=True)
for name in ("MainActivity.kt", "HealthBridge.kt", "PermissionsRationaleActivity.kt",
             "SensoryEngine.kt", "SensorySession.kt", "SensoryService.kt",
             "HeartRateMeasurement.kt", "BleHeartClient.kt", "TelemetryArchive.kt", "LiveShadow.kt", "ShadowJson.kt"):
    shutil.copyfile(ROOT / "android_native" / name, activity.parent / name)
test_dir = android / "app/src/test/kotlin/com/giandomenicodonofrio/aac_adaptive_poc"
test_dir.mkdir(parents=True, exist_ok=True)
for name in ("SensoryEngineTest.kt", "HeartRateMeasurementTest.kt", "LiveShadowTest.kt"):
    shutil.copyfile(ROOT / "android_native/tests" / name, test_dir / name)
instrumentation_dir = android / "app/src/androidTest/kotlin/com/giandomenicodonofrio/aac_adaptive_poc"
instrumentation_dir.mkdir(parents=True, exist_ok=True)
shutil.copyfile(ROOT / "android_native/tests/TelemetryArchiveDeviceTest.kt",
                instrumentation_dir / "TelemetryArchiveDeviceTest.kt")
print("Android scaffold ready. Run flutter pub get, then flutter run.")
