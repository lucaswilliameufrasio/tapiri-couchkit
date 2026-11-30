"""Testes dos comandos públicos, com ADB e SDK isolados de aparelhos reais."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


class FireTvScripts(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.scripts = self.root / "firetv"
        self.scripts.mkdir()
        for name in ("apply.sh", "install-app.sh"):
            shutil.copy(Path(__file__).with_name(name), self.scripts / name)
        (self.scripts / "debloat-list.txt").write_text("active\ndisabled\nabsent\n")
        self.log = self.root / "commands"
        adb = self.root / "adb"
        adb.write_text("""#!/bin/bash
shift 2
echo "$*" >> "$LOG"
case "$*" in
  'shell getprop ro.serialno') echo DEVICE;;
  'shell pm list packages -e --user 0') echo package:active;;
  'shell pm list packages -d --user 0') echo package:disabled;;
  'shell dumpsys package active') echo ' User 0: installed=true enabled=0';;
  'shell settings get global '*) echo "${SCALE:-0.75}";;
  'shell pm list packages active') echo package:active;;
  'install '*) exit 1;;
esac
""")
        adb.chmod(0o755)
        self.env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}",
                        STICK="test", LOG=str(self.log), XDG_STATE_HOME=temp.name,
                        ANDROID_HOME=temp.name)

    def invoke(self, script, *args):
        return subprocess.run([self.scripts / script, *args], env=self.env,
                              capture_output=True, text=True)

    def test_typo_never_calls_adb(self):
        self.assertEqual(self.invoke("apply.sh", "enabel").returncode, 2)
        self.assertFalse(self.log.exists())

    def test_preview_and_repeated_apply_preserve_snapshot(self):
        preview = self.invoke("apply.sh", "preview")
        self.assertEqual(preview.returncode, 0, preview.stderr)
        self.assertIn("disabled: desativado", preview.stdout)
        self.assertIn("absent: ausente", preview.stdout)
        self.assertNotIn("disable-user", self.log.read_text())
        for scale in ("0.75", "0.5"):
            self.env["SCALE"] = scale
            result = self.invoke("apply.sh", "disable")
            self.assertEqual(result.returncode, 0, result.stderr)
        self.log.write_text("")
        result = self.invoke("apply.sh", "enable")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("default-state --user 0 active", self.log.read_text())
        self.assertNotIn("disabled", self.log.read_text())
        self.assertIn("window_animation_scale 0.75", self.log.read_text())

    def test_rejected_update_preserves_installed_package(self):
        aapt = self.root / "build-tools/36/aapt2"
        aapt.parent.mkdir(parents=True)
        aapt.write_text("#!/bin/sh\necho active\n")
        aapt.chmod(0o755)
        result = self.invoke("install-app.sh", "app.apk")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("install -r app.apk", self.log.read_text())
        self.assertNotIn("uninstall", self.log.read_text())
        self.assertIn("Falha ao instalar active", result.stderr)


if __name__ == "__main__":
    unittest.main()
