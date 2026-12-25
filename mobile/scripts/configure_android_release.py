from pathlib import Path

GRADLE_FILE = Path("android/app/build.gradle.kts")
EXPECTED_APPLICATION_ID = 'applicationId = "edu.seas.seas_mobile"'


def main() -> None:
    if not GRADLE_FILE.exists():
        raise SystemExit("Android Gradle file is missing. Run flutter create first.")

    source = GRADLE_FILE.read_text(encoding="utf-8")
    if EXPECTED_APPLICATION_ID not in source:
        raise SystemExit(
            "Unexpected Android applicationId. Refusing to sign an artifact with a different identity."
        )

    if "keystorePropertiesFile" not in source:
        imports = "import java.util.Properties\n\n"
        properties = (
            'val keystorePropertiesFile = rootProject.file("key.properties")\n'
            "require(keystorePropertiesFile.exists()) { \"Android release key.properties is missing.\" }\n"
            "val keystoreProperties = Properties().apply {\n"
            "    keystorePropertiesFile.inputStream().use { load(it) }\n"
            "}\n\n"
        )
        if source.startswith("import "):
            source = imports + source
        else:
            source = imports + source
        marker = "android {"
        if marker not in source:
            raise SystemExit("Could not locate the android {} block in Gradle file.")
        source = source.replace(marker, properties + marker, 1)

    signing = '''    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String
            keyPassword = keystoreProperties["keyPassword"] as String
            storeFile = file(keystoreProperties["storeFile"] as String)
            storePassword = keystoreProperties["storePassword"] as String
        }
    }

'''
    if 'create("release")' not in source:
        source = source.replace("    defaultConfig {", signing + "    defaultConfig {", 1)

    source = source.replace(
        'signingConfig = signingConfigs.getByName("debug")',
        'signingConfig = signingConfigs.getByName("release")',
    )

    if 'signingConfig = signingConfigs.getByName("release")' not in source:
        raise SystemExit("Could not bind the generated release build type to the release signing config.")

    GRADLE_FILE.write_text(source, encoding="utf-8")


if __name__ == "__main__":
    main()
