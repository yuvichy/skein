#!/usr/bin/env bash
# Puts the app into ~/Applications and starts it, now and at every login.
#   app/install.sh           build, test, install
#   app/install.sh quick     build and install, without the tests, which take about a quarter of an hour
#   app/install.sh remove    stop it and put it away
# The version before is kept. It comes back by itself if the new one does not listen within 20 seconds.
# Settings, records and Claude's files stay as they are; the hooks are a step of their own.
# Delete when the app updates itself.
set -euo pipefail

HERE="$(CDPATH= cd -P -- "$(dirname -- "$0")" && pwd -P)"
ID="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$HERE/Info.plist")"
NAME="Notch hub.app"
APP="$HOME/Applications/$NAME"
STATE="$HOME/.local/state/autopilot-app"
KEPT="$STATE/before/$NAME"
JOB="$HOME/Library/LaunchAgents/$ID.plist"
GUI="gui/$(id -u)"

runs() { launchctl print "$GUI/$ID" >/dev/null 2>&1; }

# A copy that somebody started by hand is unknown to launchd. Two never run at once, so it would send the new one home again.
stop() {
  local pid
  if runs; then launchctl bootout "$GUI/$ID" 2>/dev/null || true; fi
  for _ in $(seq 100); do
    if ! runs; then
      pid="$(/usr/sbin/lsof -t "$STATE/ask.sock" 2>/dev/null || true)"
      [[ -n "$pid" ]] || return 0
      # shellcheck disable=SC2086
      kill $pid 2>/dev/null || true
    fi
    sleep 0.1
  done
  echo "it does not stop" >&2
  return 1
}

# It is up once launchd has it and somebody answers at its socket; the file alone can be a leftover.
start() {
  launchctl bootstrap "$GUI" "$JOB" || return 1
  for _ in $(seq 100); do
    if launchctl print "$GUI/$ID" 2>/dev/null | grep -q 'state = running' && nc -U -w 1 "$STATE/ask.sock" </dev/null >/dev/null 2>&1; then return 0; fi
    sleep 0.2
  done
  return 1
}

put_away() {
  [[ -e "$APP" ]] || return 0
  mkdir -p "$(dirname "$KEPT")"
  rm -rf "$KEPT"
  mv "$APP" "$KEPT"
}

if [[ "${1:-}" == remove ]]; then
  stop
  put_away
  rm -f "$JOB"
  echo "removed; the app is kept in $KEPT"
  exit
elif [[ $# -gt 0 && "$*" != quick ]]; then
  sed -n '2,8s/^# \{0,1\}//p' "$0" >&2
  exit 2
fi

if [[ "${1:-}" == quick ]]; then "$HERE/build.sh"; else "$HERE/build.sh" test; fi
mkdir -p "$HOME/Applications" "$(dirname "$JOB")" "$STATE"
rm -rf "$APP.new"
ditto "$(dirname "$HERE")/build/app/$NAME" "$APP.new"
"$HERE/sign.sh" "$APP.new" || echo "signed for this version only: macOS will ask for its rights again" >&2
codesign --verify --strict "$APP.new"

# The way back undoes only the steps that were done: until `placed`, what lies in $APP is the version before.
had=
placed=
back() {
  trap - EXIT
  if [[ -n "$placed" ]]; then echo "the new version does not run" >&2; else echo "the new version was not put in place" >&2; fi
  rm -rf "$APP.new"
  if ! stop && [[ -z "$placed" ]]; then
    echo "the version before still runs" >&2
    exit 1
  fi
  if [[ -n "$placed" ]]; then rm -rf "$APP"; fi
  if [[ -n "$had" ]]; then mv "$KEPT" "$APP"; fi
  if [[ -e "$APP" && -e "$JOB" ]]; then
    if start; then echo "the version before runs again" >&2; else echo "the version before is back, but does not run either" >&2; fi
  else
    rm -f "$JOB"
  fi
  exit 1
}
trap back EXIT

stop
if [[ -e "$APP" ]]; then put_away; had=yes; fi
placed=yes
mv "$APP.new" "$APP"
# KeepAlive: after a crash it starts again, after "Quit" it stays away until the next login.
cat > "$JOB" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key><string>$ID</string>
	<key>ProgramArguments</key><array><string>$APP/Contents/MacOS/notch-hub</string></array>
	<key>RunAtLoad</key><true/>
	<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
	<key>ProcessType</key><string>Interactive</string>
	<key>LimitLoadToSessionType</key><string>Aqua</string>
	<key>StandardErrorPath</key><string>$STATE/app.log</string>
</dict>
</plist>
PLIST
plutil -lint -s "$JOB"
start
trap - EXIT
commit="$(git -C "$HERE" describe --always --dirty 2>/dev/null || echo unknown)"
echo "$commit" > "$STATE/installed"
echo "installed $commit; it runs now and starts at every login"
