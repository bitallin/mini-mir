"""Export a signed Android debug APK using an isolated Godot editor configuration."""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


def validate_manifest(manifest):
    if "android.intent.action.MAIN" not in manifest or "android.intent.category.LAUNCHER" not in manifest:
        raise RuntimeError("APK does not expose a launcher activity")
    authorities = re.findall(r'android:authorities\([^\n]*?\)="([^"]+)"', manifest)
    if not authorities or len(authorities) != len(set(authorities)):
        raise RuntimeError(f"APK contains missing or duplicate provider authorities: {authorities}")


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def run(command, environment, timeout=300):
    print("+ " + " ".join(str(part) for part in command), flush=True)
    result = subprocess.run(command, env=environment, text=True, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=timeout)
    print(result.stdout, end="", flush=True)
    if result.returncode or re.search(r"(^ERROR:|SCRIPT ERROR|Parse Error:)", result.stdout, re.MULTILINE):
        raise RuntimeError(f"command failed (exit {result.returncode}): {command[0]}")
    return result.stdout


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True, type=Path)
    parser.add_argument("--project", required=True, type=Path)
    parser.add_argument("--java", required=True, type=Path, help="JDK 17 directory")
    parser.add_argument("--sdk", required=True, type=Path, help="Android SDK directory")
    parser.add_argument("--templates", required=True, type=Path, help="Godot 4.7.2.stable template directory")
    parser.add_argument("--work", required=True, type=Path, help="isolated editor settings and debug keystore")
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--gradle-archive", type=Path, help="optional verified Gradle 8.11.1 binary ZIP")
    args = parser.parse_args()
    resolved_godot = shutil.which(str(args.godot))
    if resolved_godot:
        args.godot = Path(resolved_godot)
    for name in ("godot", "project", "java", "sdk", "templates", "work", "output"):
        setattr(args, name, getattr(args, name).resolve())

    required = [args.godot, args.java / "bin/java", args.java / "bin/keytool",
                args.sdk / "platform-tools/adb", args.sdk / "build-tools/36.1.0/apksigner",
                args.sdk / "build-tools/36.1.0/aapt", args.sdk / "build-tools/36.1.0/zipalign",
                args.sdk / "platforms/android-36/android.jar", args.templates / "android_source.zip",
                args.templates / "android_debug.apk", args.templates / "version.txt"]
    missing = [str(path) for path in required if not path.is_file()]
    if missing:
        raise RuntimeError("required tool or template missing: " + ", ".join(missing))
    if (args.templates / "version.txt").read_text().strip() != "4.7.2.stable":
        raise RuntimeError("Android export templates must match Godot 4.7.2.stable")

    environment = os.environ.copy()
    environment.update({"XDG_CONFIG_HOME": str(args.work / "config"),
                        "XDG_DATA_HOME": str(args.work / "data"),
                        "JAVA_HOME": str(args.java),
                        "ANDROID_HOME": str(args.sdk),
                        "GRADLE_USER_HOME": str(args.work / "gradle"),
                        "GODOT_SILENCE_ROOT_WARNING": "1",
                        "PATH": str(args.java / "bin") + os.pathsep + environment.get("PATH", "")})
    environment.setdefault("GRADLE_OPTS", "-Dorg.gradle.daemon=false -Dorg.gradle.workers.max=2 -Dorg.gradle.jvmargs=-Xmx2g -Djava.net.preferIPv4Stack=true")
    if args.gradle_archive:
        expected = "f397b287023acdba1e9f6fc5ea72d22dd63669d59ed4a289a29b1a76eee151c6"
        if sha256(args.gradle_archive) != expected:
            raise RuntimeError("Gradle 8.11.1 archive SHA-256 mismatch")
        # Gradle Wrapper's URL-derived cache key for its fixed upstream distribution URL.
        cache = args.work / "gradle/wrapper/dists/gradle-8.11.1-bin/bpt9gzteqjrbo1mjrsomdt32c"
        cache.mkdir(parents=True, exist_ok=True)
        cached_zip = cache / "gradle-8.11.1-bin.zip"
        if cached_zip.exists() and sha256(cached_zip) != expected:
            raise RuntimeError(f"cached Gradle distribution SHA-256 mismatch: {cached_zip}")
        if not cached_zip.exists():
            shutil.copyfile(args.gradle_archive, cached_zip)
    version = run([str(args.godot), "--version"], environment)
    if not version.startswith("4.7.2.stable."):
        raise RuntimeError("Godot 4.7.2 stable is required")
    jdk_version = run([str(args.java / "bin/java"), "-version"], environment)
    if not re.search(r'version "17(?:\.|\")', jdk_version):
        raise RuntimeError("OpenJDK 17 is required")

    template_dir = args.work / "data/godot/export_templates/4.7.2.stable"
    template_dir.mkdir(parents=True, exist_ok=True)
    for name in ("android_debug.apk", "android_source.zip", "version.txt"):
        link = template_dir / name
        target = args.templates / name
        if link.is_symlink():
            if link.resolve() != target:
                link.unlink()
            else:
                continue
        elif link.exists():
            raise RuntimeError(f"refusing to replace non-symlink template: {link}")
        link.symlink_to(target)

    run([str(args.godot), "--headless", "--editor", "--path", str(args.project), "--quit"], environment)
    settings = args.work / "config/godot/editor_settings-4.7.tres"
    content = settings.read_text()
    for key, value in (("export/android/java_sdk_path", args.java),
                       ("export/android/android_sdk_path", args.sdk)):
        pattern = rf"^{re.escape(key)} = .*?$"
        content, count = re.subn(pattern, lambda _: key + " = " + json.dumps(str(value)), content,
                                 flags=re.MULTILINE)
        if count != 1:
            raise RuntimeError(f"could not configure {key}")
    settings.write_text(content)

    keystore = args.work / "data/godot/keystores/debug.keystore"
    keystore.parent.mkdir(parents=True, exist_ok=True)
    if not keystore.exists():
        run([str(args.java / "bin/keytool"), "-genkeypair", "-keystore", str(keystore),
             "-storepass", "android", "-keypass", "android", "-alias", "androiddebugkey",
             "-dname", "CN=Android Debug,O=Android,C=US", "-keyalg", "RSA", "-keysize", "2048",
             "-validity", "10000"], environment)
    run([str(args.java / "bin/keytool"), "-list", "-keystore", str(keystore), "-storepass", "android",
         "-alias", "androiddebugkey"], environment)

    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="android-export-", dir=args.output.parent) as tmp:
        candidate = Path(tmp) / "debug.apk"
        build_version = args.project / "android/.build_version"
        if build_version.exists() and build_version.read_text().strip() != "4.7.2.stable":
            raise RuntimeError("existing Android build template has a different Godot version")
        if build_version.is_file() and not (args.project / "android/build/gradlew").is_file():
            raise RuntimeError("existing Android build template is incomplete")
        install = [] if build_version.is_file() else ["--install-android-build-template"]
        run([str(args.godot), "--headless", "--path", str(args.project), *install, "--export-debug", "Android",
             str(candidate)], environment, timeout=1200)
        if not candidate.is_file() or candidate.stat().st_size == 0:
            raise RuntimeError("Godot did not produce an APK")
        run([str(args.sdk / "build-tools/36.1.0/apksigner"), "verify", "--verbose", str(candidate)], environment)
        badging = run([str(args.sdk / "build-tools/36.1.0/aapt"), "dump", "badging", str(candidate)], environment)
        permissions = run([str(args.sdk / "build-tools/36.1.0/aapt"), "dump", "permissions", str(candidate)], environment)
        manifest = run([str(args.sdk / "build-tools/36.1.0/aapt"), "dump", "xmltree", str(candidate),
                        "AndroidManifest.xml"], environment)
        if "package: name='org.example.minilegend.phase1'" not in badging or "application-debuggable" not in badging:
            raise RuntimeError("APK is not the expected debuggable Phase 1 package")
        if "android.permission.INTERNET" not in permissions:
            raise RuntimeError("APK does not request Android network permission")
        validate_manifest(manifest)
        os.replace(candidate, args.output)
    print(f"PASS signed debug APK: {args.output} ({args.output.stat().st_size} bytes)")


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        print(f"FAIL Android debug export: {exc}", file=sys.stderr)
        sys.exit(1)
