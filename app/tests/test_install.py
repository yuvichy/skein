#!/usr/bin/python3
"""The installer in a scratch HOME, with a launchctl that starts the job by hand and an app that only listens.
Nothing here touches this Mac's own jobs. Run: python3 app/tests/test_install.py"""

import os
import plistlib
import shutil
import subprocess
import tempfile
import time
import unittest

APP = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ID = "io.github.yuvichy.notch-hub"

LAUNCHCTL = r"""#!/bin/bash
pid="$FAKE/pid"
alive() { [ -s "$pid" ] && kill -0 "$(cat "$pid")" 2>/dev/null; }
echo "$*" >> "$FAKE/calls"
case "$1" in
  print) [ -e "$pid" ] || exit 113; alive && echo "	state = running" || echo "	state = not running" ;;
  bootout) [ ! -e "$FAKE/stuck" ] || exit 1; alive && kill "$(cat "$pid")"; rm -f "$pid" ;;
  bootstrap) p=$(/usr/libexec/PlistBuddy -c 'Print ProgramArguments:0' "$3"); "$p" >/dev/null 2>&1 & echo $! > "$pid" ;;
esac
"""
LISTENS = """#!/usr/bin/python3
import os, socket
p = os.path.expanduser("~/.local/state/autopilot-app/ask.sock")
if os.path.exists(p): os.remove(p)
s = socket.socket(socket.AF_UNIX); s.bind(p); s.listen(5)
while True: s.accept()[0].close()
"""
# As the real one: a second one goes quietly, whoever started the first.
ONLY_ONE = LISTENS.replace("import os, socket\n", """import fcntl, os, socket, sys
lock = open(os.path.join(os.environ["FAKE"], "app.lock"), "w")
try: fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except OSError: sys.exit(0)
""")
BUILD = """#!/bin/bash
set -e
[ -z "$1" ] || [ "$1" = test ] || exit 3
[ "$1" != test ] || [ ! -e "$FAKE/tests-fail" ] || exit 1
a="$(dirname "$(dirname "$0")")/build/app/Notch hub.app"; rm -rf "$a"; mkdir -p "$a/Contents/MacOS"
cp "$(dirname "$0")/Info.plist" "$a/Contents/"; cp "$FAKE/program" "$a/Contents/MacOS/notch-hub"; chmod 755 "$a/Contents/MacOS/notch-hub"
codesign --force --sign - "$a" 2>/dev/null
"""


class InstallTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(dir="/tmp")  # short: the address of a socket has at most 104 letters
        self.addCleanup(shutil.rmtree, self.tmp, True)
        self.home, self.fake, app = (os.path.join(self.tmp, d) for d in ("home", "fake", "repo/app"))
        # Every home has this folder; the list of its keychains stands there.
        for d in (os.path.join(self.home, "Library/Preferences"), self.fake, app):
            os.makedirs(d)
        for f in ("install.sh", "sign.sh", "Info.plist"):
            shutil.copy(os.path.join(APP, f), app)
        self.script = os.path.join(app, "install.sh")
        self.write(os.path.join(app, "build.sh"), BUILD)
        self.write(os.path.join(self.fake, "launchctl"), LAUNCHCTL)
        self.app = os.path.join(self.home, "Applications/Notch hub.app")
        self.program = os.path.join(self.app, "Contents/MacOS/notch-hub")
        self.job = os.path.join(self.home, "Library/LaunchAgents", ID + ".plist")
        self.addCleanup(self.launchctl, "bootout")

    def write(self, path, text):
        with open(path, "w") as f:
            f.write(text)
        os.chmod(path, 0o755)

    @property
    def env(self):
        return dict(os.environ, HOME=self.home, FAKE=self.fake, PATH=self.fake + ":" + os.environ["PATH"])

    def launchctl(self, *args):
        return subprocess.run([os.path.join(self.fake, "launchctl"), *args], env=self.env, capture_output=True, text=True).stdout

    def install(self, *args, program=LISTENS):
        self.write(os.path.join(self.fake, "program"), program)
        return subprocess.run(["/bin/bash", self.script, *args], env=self.env, capture_output=True, text=True, timeout=90)

    def content(self):
        with open(self.program) as f:
            return f.read()

    def test_it_runs_now_and_at_every_login(self):
        p = self.install()
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIn("state = running", self.launchctl("print"))
        with open(self.job, "rb") as f:
            job = plistlib.load(f)
        self.assertEqual((job["Label"], job["ProgramArguments"], job["RunAtLoad"]), (ID, [self.program], True))
        self.assertEqual(job["KeepAlive"], {"SuccessfulExit": False})  # "Quit" is a clean end, so it stays away

    def test_a_new_version_takes_the_place_of_the_old_one(self):
        self.install()
        p = self.install(program=LISTENS + "# two\n")
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIn("# two", self.content())
        self.assertEqual(self.launchctl("print").strip(), "state = running")

    def test_an_old_one_that_was_started_by_hand_makes_room_as_well(self):
        self.install(program=ONLY_ONE)
        self.launchctl("bootout")
        hand = subprocess.Popen([self.program], env=self.env)
        self.addCleanup(hand.wait)
        self.addCleanup(hand.kill)
        sock = os.path.join(self.home, ".local/state/autopilot-app/ask.sock")
        for _ in range(100):
            if subprocess.run(["nc", "-U", "-w", "1", sock], stdin=subprocess.DEVNULL, capture_output=True).returncode == 0:
                break
            time.sleep(0.05)
        p = self.install(program=ONLY_ONE + "# two\n")
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIsNotNone(hand.poll())
        self.assertIn("# two", self.content())
        self.assertEqual(self.launchctl("print").strip(), "state = running")

    def known_as(self):
        """What macOS knows the app by when it remembers a right."""
        p = subprocess.run(["codesign", "-d", "-r-", self.app], capture_output=True, text=True)
        return [l for l in (p.stdout + p.stderr).splitlines() if "designated" in l]

    def keychains(self):
        return subprocess.run(["security", "list-keychains", "-d", "user"], capture_output=True, text=True).stdout

    def test_every_version_is_the_same_app_to_macos(self):
        before = self.keychains()
        self.assertEqual(self.install().returncode, 0)
        first = self.known_as()
        self.assertIn("certificate leaf", first[0])
        self.assertIn(ID, first[0])
        self.assertEqual(self.install(program=LISTENS + "# newer\n").returncode, 0)
        self.assertIn("# newer", self.content())
        self.assertEqual(self.known_as(), first)
        keys = os.path.join(self.home, ".local/state/autopilot-app/signing")
        self.assertEqual([os.stat(os.path.join(keys, f)).st_mode & 0o077 for f in ("", "key.pem", "cert.pem")], [0, 0, 0])
        self.assertEqual(self.keychains(), before)

    def test_without_its_certificate_it_is_installed_all_the_same(self):
        self.write(os.path.join(self.fake, "security"), "#!/bin/bash\nexit 1\n")
        p = self.install()
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIn("this version only", p.stderr)
        self.assertIn("state = running", self.launchctl("print"))

    def test_a_version_that_does_not_run_gives_way_to_the_one_before(self):
        self.install()
        old = self.content()
        for bad in ("#!/bin/sh\nexit 1\n", "#!/bin/sh\nsleep 60\n"):  # it ends at once; it runs but never listens
            with self.subTest(bad):
                p = self.install(program=bad)
                self.assertEqual(p.returncode, 1)
                self.assertIn("the version before runs again", p.stderr)
                self.assertEqual(self.content(), old)
                self.assertIn("state = running", self.launchctl("print"))

    def test_an_old_version_that_does_not_stop_stays_where_it_is(self):
        self.install()
        old, stuck = self.content(), os.path.join(self.fake, "stuck")
        self.write(stuck, "")
        self.addCleanup(lambda: os.path.exists(stuck) and os.remove(stuck))
        p = self.install(program=LISTENS + "# two\n")
        self.assertEqual(p.returncode, 1)
        self.assertIn("the version before still runs", p.stderr)
        self.assertEqual((self.content(), os.path.exists(self.job)), (old, True))
        self.assertIn("state = running", self.launchctl("print"))
        self.assertEqual(os.listdir(os.path.dirname(self.app)), ["Notch hub.app"])

    def test_an_old_version_that_cannot_be_put_away_runs_again(self):
        self.install()
        old = self.content()
        self.write(os.path.join(self.home, ".local/state/autopilot-app/before"), "a file in the way")
        p = self.install(program=LISTENS + "# two\n")
        self.assertEqual(p.returncode, 1)
        self.assertIn("the version before runs again", p.stderr)
        self.assertEqual((self.content(), os.path.exists(self.job)), (old, True))
        self.assertIn("state = running", self.launchctl("print"))

    def test_a_first_version_that_does_not_run_leaves_nothing(self):
        p = self.install(program="#!/bin/sh\nexit 1\n")
        self.assertEqual(p.returncode, 1)
        self.assertEqual((os.path.exists(self.app), os.path.exists(self.job), self.launchctl("print")), (False, False, ""))
        self.assertEqual(os.listdir(os.path.dirname(self.app)), [])

    def test_failed_tests_change_nothing(self):
        self.install()
        open(os.path.join(self.fake, "tests-fail"), "w").close()
        self.assertNotEqual(self.install(program=LISTENS + "# two\n").returncode, 0)
        self.assertNotIn("# two", self.content())
        self.assertIn("state = running", self.launchctl("print"))

    def test_quick_leaves_out_the_tests_and_nothing_else(self):
        open(os.path.join(self.fake, "tests-fail"), "w").close()
        p = self.install("quick", program=LISTENS + "# quick\n")
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertIn("# quick", self.content())
        self.assertIn("state = running", self.launchctl("print"))

    def test_remove_stops_it_and_keeps_a_copy_and_the_records(self):
        self.install()
        state = os.path.join(self.home, ".local/state/autopilot-app")
        self.write(os.path.join(state, "journal.jsonl"), "words of the user\n")
        for again in range(2):  # a second time is no error
            p = self.install("remove")
            self.assertEqual(p.returncode, 0, p.stderr)
            self.assertEqual((os.path.exists(self.app), os.path.exists(self.job), self.launchctl("print")), (False, False, ""))
            self.assertTrue(os.path.exists(os.path.join(state, "before/Notch hub.app/Contents/MacOS/notch-hub")))
        self.assertTrue(os.path.exists(os.path.join(state, "journal.jsonl")))
        p = self.install(program="#!/bin/sh\nexit 1\n")  # what the user took out does not come back
        self.assertEqual((p.returncode, os.path.exists(self.app)), (1, False))

    def test_unknown_words_do_nothing(self):
        self.assertEqual(self.install("--help").returncode, 2)
        self.assertFalse(os.path.exists(self.app))


if __name__ == "__main__":
    unittest.main()
