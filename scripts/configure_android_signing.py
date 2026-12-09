#!/usr/bin/env python3
"""Configure the Flutter-generated Android app to use the repository's release key."""
from pathlib import Path
import re

candidates = [Path("android/app/build.gradle.kts"), Path("android/app/build.gradle")]
gradle = next((p for p in candidates if p.is_file()), None)
if gradle is None:
    raise SystemExit("No generated Android app Gradle file found")

text = gradle.read_text()
if gradle.name.endswith(".kts"):
    if "import java.util.Properties" not in text:
        text = "import java.util.Properties\nimport java.io.FileInputStream\n\n" + text
    if "keystorePropertiesFile" not in text:
        header = """val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
keystoreProperties.load(FileInputStream(keystorePropertiesFile))

"""
        text = header + text

    if 'create("release")' not in text:
        pattern = r"(\s*buildTypes\s*\{)"
        signing = '''
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
        }
    }
'''
        text, inserted = re.subn(pattern, signing + r"\1", text, count=1)
        if inserted != 1:
            raise SystemExit("Could not locate buildTypes block in Kotlin Gradle file")
    text, switched = re.subn(
        r'signingConfig\s*=\s*signingConfigs\.getByName\("debug"\)',
        'signingConfig = signingConfigs.getByName("release")',
        text,
    )
    if switched == 0 and 'signingConfig = signingConfigs.getByName("release")' not in text:
        raise SystemExit("Could not switch Kotlin release build type to release signing")
else:
    if "keystorePropertiesFile" not in text:
        header = """def keystoreProperties = new Properties()
def keystorePropertiesFile = rootProject.file('key.properties')
keystoreProperties.load(new FileInputStream(keystorePropertiesFile))

"""
        text = header + text
    if "signingConfigs {" not in text:
        pattern = r"(\s*buildTypes\s*\{)"
        signing = """
    signingConfigs {
        release {
            keyAlias keystoreProperties['keyAlias']
            keyPassword keystoreProperties['keyPassword']
            storeFile file(keystoreProperties['storeFile'])
            storePassword keystoreProperties['storePassword']
        }
    }
"""
        text, inserted = re.subn(pattern, signing + r"\1", text, count=1)
        if inserted != 1:
            raise SystemExit("Could not locate buildTypes block in Groovy Gradle file")
    text, switched = re.subn(
        r"signingConfig\s+signingConfigs\.debug",
        "signingConfig signingConfigs.release",
        text,
    )
    if switched == 0 and "signingConfig signingConfigs.release" not in text:
        raise SystemExit("Could not switch Groovy release build type to release signing")

gradle.write_text(text)
print(f"Configured persistent release signing in {gradle}")
