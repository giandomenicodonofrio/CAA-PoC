"""Pin Android build inputs compatible with the Health Connect AAR."""
from pathlib import Path
import re

AGP = "8.10.1"
GRADLE = "8.11.1"
KOTLIN = "2.2.20"
COMPILE_SDK = 36
NDK = "27.0.12077973"


def replace_required(text, pattern, replacement, name):
    updated, count = re.subn(pattern, replacement, text, count=1)
    if count != 1:
        raise ValueError(f"Missing expected Flutter scaffold field: {name}")
    return updated


def patch_settings(text):
    text = replace_required(text,
        r'''(id\s*\(?\s*["']com\.android\.application["']\s*\)?\s+version\s+["'])[^"']+(["'])''',
        lambda m: m[1] + AGP + m[2], "Android Gradle Plugin")
    return replace_required(text,
        r'''(id\s*\(?\s*["']org\.jetbrains\.kotlin\.android["']\s*\)?\s+version\s+["'])[^"']+(["'])''',
        lambda m: m[1] + KOTLIN + m[2], "Kotlin Gradle Plugin")


def patch_wrapper(text):
    return replace_required(text, r"gradle-[0-9.]+-(?:all|bin)\.zip",
                            f"gradle-{GRADLE}-bin.zip", "Gradle wrapper")


def patch_app(text, kotlin_dsl):
    if kotlin_dsl:
        text = replace_required(text, r"(?m)^[ \t]*compileSdk\s*=\s*(?:flutter\.compileSdkVersion|\d+)",
                                f"    compileSdk = {COMPILE_SDK}", "compileSdk")
        text = replace_required(text, r'(?m)^[ \t]*ndkVersion\s*=\s*(?:flutter\.ndkVersion|"[^"]+")',
                                f'    ndkVersion = "{NDK}"', "ndkVersion")
    else:
        text = replace_required(text, r"(?m)^[ \t]*compileSdk(?:Version)?\s+(?:flutter\.compileSdkVersion|\d+)",
                                f"    compileSdkVersion {COMPILE_SDK}", "compileSdk")
        text = replace_required(text, r'''(?m)^[ \t]*ndkVersion\s+(?:flutter\.ndkVersion|["'][^"']+["'])''',
                                f'    ndkVersion "{NDK}"', "ndkVersion")
    return text


def apply(android: Path):
    settings = android / "settings.gradle.kts"
    if not settings.exists():
        settings = android / "settings.gradle"
    wrapper = android / "gradle/wrapper/gradle-wrapper.properties"
    app = android / "app/build.gradle.kts"
    if not app.exists():
        app = android / "app/build.gradle"
    for path, patch in [(settings, patch_settings), (wrapper, patch_wrapper),
                        (app, lambda text: patch_app(text, app.suffix == ".kts"))]:
        path.write_text(patch(path.read_text(encoding="utf-8")), encoding="utf-8")
