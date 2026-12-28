#!/usr/bin/python3
"""Connects Claude Code with the notch app, so that questions, permissions and replies can be answered there.

    app/hooks/connect.py            say whether it is connected
    app/hooks/connect.py add        put the two hooks of settings.json into ~/.claude/settings.json
    app/hooks/connect.py remove     take exactly these out again

Everything else in the file stays. The file as it was is kept beside it. A file that is no JSON is not touched.
Delete with the app."""

import json
import os
import shutil
import sys
import tempfile
import time

OURS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "settings.json")
MARK = "autopilot-app/ask.sock"


def is_ours(group):
    return any(MARK in str(h.get("command", "")) for h in group.get("hooks", []) if isinstance(h, dict)) if isinstance(group, dict) else False


def without(settings):
    """The settings without our hooks, and how many there were."""
    hooks, found = settings.get("hooks", {}), 0
    if not isinstance(hooks, dict) or not all(isinstance(v, list) for v in hooks.values()):
        raise ValueError('"hooks" has a form this script does not know')
    left = {}
    for event, groups in hooks.items():
        kept = [g for g in groups if not is_ours(g)]
        found += len(groups) - len(kept)
        if kept or not groups:
            left[event] = kept
    out = {k: v for k, v in settings.items() if k != "hooks"}
    if left or (hooks == {} and "hooks" in settings):
        out = {k: (left if k == "hooks" else v) for k, v in settings.items()}
    return out, found


def main(args):
    if args not in ([], ["add"], ["remove"]):
        print(__doc__, file=sys.stderr)
        return 2
    file = os.path.realpath(os.path.expanduser("~/.claude/settings.json"))
    settings, there = {}, os.path.exists(file)
    try:
        if there:
            with open(file, encoding="utf-8") as f:
                settings = json.load(f)
            if not isinstance(settings, dict):
                raise ValueError("it is no JSON object")
        with open(OURS, encoding="utf-8") as f:
            ours = json.load(f)["hooks"]
        new, found = without(settings)
    except (OSError, ValueError) as e:
        print("%s was left as it is: %s" % (file, e), file=sys.stderr)
        return 1
    if not args:
        print("connected" if found else "not connected")
        return 0
    if args == ["add"]:
        hooks = new.setdefault("hooks", {})
        for event, groups in ours.items():
            hooks.setdefault(event, []).extend(groups)
    if new == settings:
        print("nothing to do")
        return 0
    os.makedirs(os.path.dirname(file), exist_ok=True)
    if there:
        kept = file + time.strftime(".before-notch-%Y%m%d-%H%M%S")
        shutil.copy2(file, kept)
        print("the file as it was: " + kept)
    fd, half = tempfile.mkstemp(dir=os.path.dirname(file))
    with os.fdopen(fd, "w", encoding="utf-8") as f:
        json.dump(new, f, indent=2, ensure_ascii=False)
        f.write("\n")
    os.chmod(half, os.stat(file).st_mode & 0o777 if there else 0o600)
    os.replace(half, file)
    print("connected; chats that begin from now on can be answered in the notch" if args == ["add"] else "no longer connected")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
