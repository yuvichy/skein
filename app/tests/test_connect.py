#!/usr/bin/python3
"""The script that connects Claude Code with the app, on a scratch HOME. Run: python3 app/tests/test_connect.py"""

import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

HOOKS = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "hooks")
OTHER = {"matcher": "Bash", "hooks": [{"type": "command", "command": "echo mine"}]}


class ConnectTest(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.home, True)
        self.file = os.path.join(self.home, ".claude/settings.json")

    def write(self, text):
        os.makedirs(os.path.dirname(self.file), exist_ok=True)
        with open(self.file, "w") as f:
            f.write(text if isinstance(text, str) else json.dumps(text))

    def read(self):
        with open(self.file) as f:
            return json.load(f)

    def run_it(self, *args):
        return subprocess.run([sys.executable, os.path.join(HOOKS, "connect.py"), *args], env=dict(os.environ, HOME=self.home), capture_output=True, text=True)

    def test_add_and_remove_leave_everything_else(self):
        before = {"model": "opus", "hooks": {"Stop": [OTHER], "PreToolUse": [OTHER]}, "env": {"A": "ü"}}
        self.write(before)
        self.assertEqual(self.run_it("add").returncode, 0)
        now = self.read()
        self.assertEqual(now["hooks"]["Stop"][0], OTHER)
        self.assertEqual((len(now["hooks"]["Stop"]), len(now["hooks"]["PermissionRequest"]), now["env"]), (2, 1, before["env"]))
        self.assertEqual(self.run_it().stdout, "connected\n")
        self.assertEqual(self.run_it("remove").returncode, 0)
        self.assertEqual(self.read(), before)
        self.assertEqual(self.run_it().stdout, "not connected\n")

    def test_twice_is_once(self):
        self.run_it("add")
        first = self.read()
        self.assertIn("nothing to do", self.run_it("add").stdout)
        self.assertEqual(self.read(), first)

    def test_without_a_file_it_makes_one_and_takes_its_own_part_out_again(self):
        self.assertEqual(self.run_it("add").returncode, 0)
        self.assertEqual(os.stat(self.file).st_mode & 0o777, 0o600)
        self.run_it("remove")
        self.assertEqual(self.read(), {})

    def test_what_it_does_not_understand_it_does_not_touch(self):
        for text in ('{"model": ', "[]", '{"hooks": []}', '{"hooks": {"Stop": "x"}}', ""):
            self.write(text)
            p = self.run_it("add")
            self.assertEqual(p.returncode, 1, text)
            with open(self.file) as f:
                self.assertEqual(f.read(), text)
            self.assertEqual(os.listdir(os.path.dirname(self.file)), ["settings.json"])

    def test_the_file_before_is_kept_and_a_link_stays_a_link(self):
        real = os.path.join(self.home, "dotfiles.json")
        with open(real, "w") as f:
            f.write('{"a": 1}')
        os.makedirs(os.path.dirname(self.file))
        os.symlink(real, self.file)
        self.assertEqual(self.run_it("add").returncode, 0)
        self.assertTrue(os.path.islink(self.file))
        kept = [f for f in os.listdir(self.home) if ".before-notch-" in f]
        with open(os.path.join(self.home, kept[0])) as f:
            self.assertEqual(f.read(), '{"a": 1}')

    def test_unknown_words_do_nothing(self):
        self.assertEqual(self.run_it("addd").returncode, 2)
        self.assertFalse(os.path.exists(self.file))


if __name__ == "__main__":
    unittest.main()
