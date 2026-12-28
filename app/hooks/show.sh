#!/bin/sh
# Tells the user something in the notch app, for any script:
#   show.sh status TITLE TEXT
# Exits 0 if it can be seen within a second or two. Else 1, so that the caller tries something else: the app is not running, or
# nobody sees its sheet now (the screen is locked or off, an app fills it).
# Delete with the app.
case $1 in
  status) ;;
  update | alert) exit 0 ;; # the hooks of a chat that began before the app took over: the app sees that chat itself
  *) exit 1 ;;
esac

# A string of JSON from any text: broken letters and control signs are left out, line breaks stay.
json() {
  printf '%s' "$1" | iconv -c -f UTF-8 -t UTF-8 | LC_ALL=C tr -d '\000-\010\013-\037\177' |
    LC_ALL=C sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e "s/$(printf '\t')/\\\\t/g" | LC_ALL=C awk 'NR > 1 { printf "\\n" } { printf "%s", $0 }'
} 2>/dev/null

title=$(json "$2") text=$(json "$3")
[ -n "$title" ] && [ -n "$text" ] || exit 1 # nothing to say, or one of these programs is missing
answer=$(printf '{"kind":"status","title":"%s","text":"%s"}\n' "$title" "$text" |
  perl -e 'alarm 2; exec @ARGV' nc -U -w 1 "$HOME/.local/state/autopilot-app/ask.sock" 2>/dev/null) 2>/dev/null
[ "$answer" = '{"shown":true}' ]
