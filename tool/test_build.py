"""Run the build scripts in a temporary checkout with recorded tools in place
of Gradle, the JDK, Flutter, Dart and Git."""
from datetime import datetime, timezone
import os
from pathlib import Path
import platform
import plistlib
import shutil
import stat
import subprocess
import tempfile
import unittest

tools = Path(__file__).resolve().parent

DATA = """#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
echo "data ${IRIS_DATA:-} ${IRIS_HOME:-}" >> "$CALLS"
printf "const String irisVersion = '%s';\\nconst String minecraftVersion = '%s';\\nconst String irisCommit = 'abc';\\n" \\
  "$IRIS" "$MINECRAFT" > app/lib/iris_release.dart
echo "${MAPS:-one}" > app/lib/iris_options.dart
mkdir -p build/iris
echo "${REGISTRIES:-one}" > build/iris/registries.json
"""
GRADLE = """#!/usr/bin/env bash
set -euo pipefail
echo "gradle $*" >> "$CALLS"
lib=$2/probe/build/install/probe/lib
mkdir -p "$lib/training/dimensions"
rm -f "$lib"/core-*.jar
echo "$ENGINE_JAR" > "$lib/core-$ENGINE.jar"
echo one > "$lib/asm-9.5.jar"
echo "${TRAINING:-one}" > "$lib/training/dimensions/training.json"
"""
JLINK = """#!/usr/bin/env bash
set -euo pipefail
if [[ $1 == --version ]]; then echo 25; exit; fi
echo jlink >> "$CALLS"
for last; do :; done
mkdir -p "$last/bin" "$last/lib"
cat > "$last/bin/java" <<'END'
#!/usr/bin/env bash
echo "java $*" >> "$CALLS"
if [[ -n ${JAVA_FAILS:-} ]]; then echo "The training ended."; exit 1; fi
for word; do case $word in -XX:AOTCacheOutput=*) echo cache > "${word#*=}" ;; esac; done
END
chmod +x "$last/bin/java"
[[ -z ${JLINK_FAILS:-} ]]
"""
RECORDED = """#!/usr/bin/env bash
echo "$(basename "$0") $*" >> "$CALLS"
"""
FLUTTER = """#!/usr/bin/env bash
echo "flutter $*" >> "$CALLS"
if [[ $1 == build ]]; then mkdir -p "build/$2/x64/release/bundle"; fi
"""
DART = """#!/usr/bin/env bash
echo "dart $*" >> "$CALLS"
if [[ $1 == compile ]]; then touch "$5"; chmod +x "$5"; fi
if [[ $1 == test && -n ${TESTS_FAIL:-} ]]; then exit 1; fi
"""
GIT = """#!/usr/bin/env bash
case "$*" in
  hash-object*) exec "$REAL_GIT" "$@" ;;
  "-C iris status --porcelain") printf '%s' "${CHANGED:-}" ;;
  *) echo "git $*" >> "$CALLS" ;;
esac
"""


@unittest.skipIf(os.name == "nt", "The recorded tools are shell scripts.")
class BuildScripts(unittest.TestCase):
    def setUp(self):
        self.work = tempfile.TemporaryDirectory()
        self.addCleanup(self.work.cleanup)
        self.root = Path(self.work.name).resolve() / "studio"
        self.bin = self.root.parent / "bin"
        shutil.copytree(tools, self.root / "tool", ignore=shutil.ignore_patterns("*.cjs", "__pycache__"))
        for folder in ("app/lib/assets", "desktop", "web"):
            (self.root / folder).mkdir(parents=True)
        shutil.copy(tools.parent / "app/lib/assets/media.gz", self.root / "app/lib/assets/media.gz")
        self.script(self.root / "tool/data.sh", DATA)
        (self.root / "tool/package_macos.py").write_text("")
        (self.root / "app/lib/iris_data.dart").write_text("")
        self.script(self.root / "tool/mac-libraries.sh", RECORDED)
        self.script(self.root / "iris/gradlew", GRADLE)
        (self.root / "iris/.git").write_text("")
        for name, text in {"jlink": JLINK, "otool": RECORDED, "flutter": FLUTTER, "dart": DART, "git": GIT}.items():
            self.script(self.bin / name, text)
        self.log = self.root.parent / "calls"
        self.env = {
            **{name: value for name, value in os.environ.items() if not name.startswith(("IRIS_", "GITHUB_"))},
            "PATH": f"{self.bin}{os.pathsep}{os.environ['PATH']}",
            "CALLS": str(self.log),
            "REAL_GIT": shutil.which("git"),
            "IRIS_JLINK": str(self.bin / "jlink"),
            "IRIS": "4.4.0",
            "ENGINE": "4.4.0",
            "ENGINE_JAR": "one",
            "MINECRAFT": self.indexed(),
        }

    def script(self, path, text):
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)
        path.chmod(path.stat().st_mode | stat.S_IXUSR)

    def indexed(self):
        """The Minecraft version of the committed media index."""
        import gzip
        import re
        data = gzip.decompress((tools.parent / "app/lib/assets/media.gz").read_bytes())
        return re.search(rb'"version":"([^"]+)"', data).group(1).decode()

    def run_script(self, name, *arguments, fails=False, **env):
        self.log.write_text("")
        result = subprocess.run([self.root / "tool" / name, *arguments], env={**self.env, **env},
                                capture_output=True, text=True)
        self.assertEqual(result.returncode != 0, fails, result.stdout + result.stderr)
        return result.stdout + result.stderr

    def calls(self, name):
        return [line for line in self.log.read_text().splitlines() if line.split(" ")[0] == name]

    def engine(self):
        return Path((self.root / "build/engine-path").read_text().strip())

    def engines(self):
        return sorted(path.name for path in (self.root / "build").glob("engine.*"))

    def test_engine_is_linked_from_the_submodule(self):
        self.run_script("engine.sh")
        engine = self.engine()
        self.assertEqual((engine / "lib/core-4.4.0.jar").read_text(), "one\n")
        self.assertTrue((engine / "runtime/bin/java").is_file())
        self.assertEqual((engine / "lib/registries.json").read_text(), "one\n")
        self.assertEqual(self.calls("gradle"), ["gradle -p iris :probe:installDist"])
        self.assertEqual(self.calls("data"), ["data  "])
        self.assertEqual(self.engines(), [engine.name])

    def test_engine_is_kept_while_iris_is_the_same(self):
        self.run_script("engine.sh")
        engine = self.engine()
        self.run_script("engine.sh")
        self.assertEqual(self.engine(), engine)
        self.assertEqual(self.calls("jlink"), [])

    def test_engine_is_linked_again_when_iris_changed(self):
        self.run_script("engine.sh")
        engine = self.engine()
        self.run_script("engine.sh", ENGINE_JAR="two")
        self.assertNotEqual(self.engine(), engine)
        self.assertEqual((self.engine() / "lib/core-4.4.0.jar").read_text(), "two\n")
        self.assertEqual(self.engines(), [self.engine().name])

    def test_development_and_the_mac_build_link_a_changed_iris(self):
        for script, jar in (("develop.sh", "two"), ("macos.sh", "three")):
            self.run_script(script, ENGINE_JAR=jar)
            self.assertEqual((self.engine() / "lib/core-4.4.0.jar").read_text(), f"{jar}\n")
            self.assertEqual(self.calls("mac-libraries.sh"), [f"mac-libraries.sh {self.engine()}"])

    def test_engine_knows_the_blocks_of_the_data(self):
        self.run_script("engine.sh")
        self.run_script("engine.sh", REGISTRIES="two")
        self.assertEqual((self.engine() / "lib/registries.json").read_text(), "two\n")
        self.assertEqual(self.engines(), [self.engine().name])

    def test_engine_of_another_version_is_refused(self):
        text = self.run_script("engine.sh", ENGINE="4.3.9", fails=True)
        self.assertIn("No engine of Iris 4.4.0 in iris/probe/build/install/probe/lib.", text)
        self.assertFalse((self.root / "build/engine-path").exists())

    def test_iris_home_selects_another_checkout(self):
        home = self.root.parent / "Iris"
        self.script(home / "gradlew", GRADLE)
        self.run_script("engine.sh", IRIS_HOME=str(home))
        self.assertEqual(self.calls("gradle"), [f"gradle -p {home} :probe:installDist"])

    def test_finished_libraries_need_no_gradle(self):
        self.run_script("engine.sh")
        shutil.move(self.engine() / "lib", self.root / "build/engine-lib")
        (self.root / "build/engine-path").unlink()
        shutil.rmtree(self.root / "build" / self.engines()[0])
        self.run_script("engine.sh", IRIS_ENGINE_LIB="build/engine-lib")
        self.assertEqual(self.calls("gradle"), [])
        self.assertEqual((self.engine() / "lib/registries.json").read_text(), "one\n")
        self.run_script("engine.sh", IRIS_ENGINE_LIB="build/engine-lib", IRIS="4.5.0", fails=True)

    def test_the_engine_learns_from_the_training_pack(self):
        self.run_script("engine.sh")
        [call] = self.calls("java")
        words = call.split(" ")
        jars = [Path(jar) for jar in words[words.index("-cp") + 1].split(":")]
        self.assertEqual([jar.name for jar in jars], ["asm-9.5.jar", "core-4.4.0.jar"])
        self.assertEqual(words[words.index("-cp") + 2:], [
            "art.arcane.iris.probe.StudioTraining", str(jars[0].parent / "training"), "training", "procedural/house"])
        engine = self.engine()
        self.assertEqual((engine / "runtime/lib/studio.aot").read_text(), "cache\n")
        self.assertEqual({path.name for path in engine.iterdir()}, {"lib", "runtime"})
        times = {jar.stat().st_mtime for jar in (engine / "lib").glob("*.jar")}
        self.assertEqual(times, {datetime(2026, 1, 1, tzinfo=timezone.utc).timestamp()})

    def test_engine_is_linked_again_when_its_training_changed(self):
        self.run_script("engine.sh")
        engine = self.engine()
        self.run_script("engine.sh", TRAINING="two")
        self.assertNotEqual(self.engine(), engine)

    def test_a_failed_training_says_why(self):
        self.assertIn("The training ended.", self.run_script("engine.sh", JAVA_FAILS="1", fails=True))

    def test_a_failed_link_leaves_nothing(self):
        for failure in ("JLINK_FAILS", "JAVA_FAILS"):
            self.run_script("engine.sh", fails=True, **{failure: "1"})
            self.assertEqual(self.engines(), [])

    def test_applications_keep_the_times_of_the_libraries(self):
        self.script(self.bin / "uname", "#!/usr/bin/env bash\necho Linux\n")
        self.run_script("desktop.sh")
        library = self.root / "build/package/iris-studio/engine/lib/core-4.4.0.jar"
        self.assertEqual(library.stat().st_mtime, (self.engine() / "lib/core-4.4.0.jar").stat().st_mtime)

    def test_applications_carry_the_iris_version(self):
        self.script(self.bin / "uname", "#!/usr/bin/env bash\necho Linux\n")
        for script, name in (("desktop.sh", "linux"), ("macos.sh", "macos")):
            self.run_script(script, GITHUB_RUN_NUMBER="77")
            build = [line for line in self.calls("flutter") if line.startswith("flutter build")]
            self.assertEqual(build, [f"flutter build {name} --release --no-pub --build-name=4.4.0 --build-number=77"])

    @unittest.skipUnless(platform.system() == "Darwin", "Disk images need macOS.")
    def test_a_disk_image_takes_only_the_same_version(self):
        self.run_script("data.sh")
        app = self.root / "build/Iris Studio.app"
        (app / "Contents").mkdir(parents=True)
        (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
            "CFBundleIdentifier": "com.volmitsoftware.irisStudioDesktop", "CFBundleShortVersionString": "4.3.9"}))
        result = subprocess.run(["python3", self.root / "tool/dmg.py", "--app", app], capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)
        self.assertIn("The app is version 4.3.9, not 4.4.0", result.stderr)

    def test_the_adapter_is_built_again_for_another_version_or_other_maps(self):
        for version, maps, built in (("4.4.0", "one", 1), ("4.4.0", "one", 0), ("4.4.0", "two", 1), ("4.5.0", "two", 1)):
            self.run_script("data.sh", IRIS=version, MAPS=maps)
            self.run_script("mcp.sh")
            self.assertEqual(len(self.calls("dart")), built, (version, maps))

    def test_an_export_is_checked_with_the_same_iris(self):
        self.run_script("engine.sh")
        text = self.run_script("verify-export.sh", IRIS_STUDIO_ENGINE=str(self.engine()), IRIS="4.5.0", fails=True)
        self.assertIn("Iris 4.5.0", text)

    def test_pin_moves_the_submodule(self):
        self.run_script("pin.sh", IRIS_DATA="old.zip", IRIS_HOME="../Iris")
        self.assertEqual(self.calls("git"), [
            "git -C iris fetch --depth=1 origin master",
            "git -C iris checkout --detach FETCH_HEAD",
            "git status --short",
        ])
        self.assertEqual(self.calls("data"), ["data  "])
        self.assertEqual(self.calls("dart"), [
            "dart pub get --enforce-lockfile",
            "dart --packages=.dart_tool/package_config.json ../tool/docs/reference.dart",
            "dart analyze",
            "dart test",
        ])

    def test_pin_fetches_a_missing_submodule(self):
        (self.root / "iris/.git").unlink()
        self.run_script("pin.sh")
        self.assertEqual(self.calls("git")[0], "git submodule update --init --depth=1 iris")

    def test_pin_takes_a_revision_and_stops_at_a_failing_test(self):
        self.run_script("pin.sh", "v4.5.0", TESTS_FAIL="1", fails=True)
        self.assertIn("git -C iris fetch --depth=1 origin v4.5.0", self.calls("git"))

    def test_pin_reads_the_media_of_a_new_minecraft(self):
        self.run_script("pin.sh", MINECRAFT="27.1")
        self.assertEqual(self.calls("dart")[1], "dart run tool/mojang_index.dart")

    def test_pin_keeps_local_changes_in_iris(self):
        self.assertIn("iris/", self.run_script("pin.sh", CHANGED=" M gradle.properties", fails=True))
        self.assertEqual(self.calls("git"), [])


if __name__ == "__main__":
    unittest.main()
