#!/usr/bin/env python3
"""Apply persistent Android release signing to the Flutter-generated app."""
from pathlib import Path
import re
import sys

candidates = [Path("android/app/build.gradle.kts"), Path("android/app/build.gradle")]
gradle = next((p for p in candidates if p.exists()), None)
if gradle is None:
    raise SystemExit("No generated Android app Gradle file found")

text = gradle.read_text()
if gradle.suffix == ".kts":
    signing = """
val keystoreProperties = java.util.Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(java.io.FileInputStream(keystorePropertiesFile))
}
"""
    if "keystorePropertiesFile" not in text:
        text = signing + "\n" + text
    if 'create("release")' not in text:
        text = re.sub(
            r'(android\\s*\\{)',
            r'''\\1
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it as String) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }''',
            text,
            count=1,
        )
    text = re.sub(
        r'(buildTypes\\s*\\{\\s*release\\s*\\{)',
        r'\\1\\n            signingConfig = signingConfigs.getByName("release")',
        text,
        count=1,
    )
else:
    signing = """
def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(new FileInputStream(keystorePropertiesFile))
}
"""
    if "keystorePropertiesFile" not in text:
        text = signing + "\n" + text
    if "create("release")" not in text and "release {" not in text:
        text = re.sub(
            r'(android\\s*\\{)',
            r'''\\1
    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile keystoreProperties['storeFile'] ? file(keystoreProperties['storeFile']) : null
            storePassword keystoreProperties['storePassword']
        }
    }''',
            text,
            count=1,
        )
    text = re.sub(
        r'(buildTypes\\s*\\{\\s*release\\s*\\{)',
        r'\\1\\n            signingConfig signingConfigs.release',
        text,
        count=1,
    )

gradle.write_text(text)
print(f"Configured persistent release signing in {gradle}")
