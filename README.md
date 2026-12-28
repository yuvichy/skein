<h1 align="center">Notch hub</h1>

<p align="center">
  Every Claude Code chat, and every agent it started, in your Mac's notch.<br>
  Native Swift. No dependencies. No network connections of its own.
</p>

<p align="center">
  <img src="docs/media/hero.png" width="100%" alt="The panel open under the notch: the last chats on the left, the ones at work with their agents as lines on a pane of glass on the right">
</p>

Run five chats at once and the work is no longer writing code. It is knowing which one is stuck, which one is done, and which one has been waiting twenty minutes for a yes.

Notch hub puts that beside the notch. Closed, it is two short facts: how many chats and agents are at work, and how much of the week is used. Point at it and it opens. When a chat finishes or asks something, it comes to you, and one held key sends it away again.

## Read the lines

Time runs from left to right, and the right end is now.

<table>
  <tr>
    <td width="52%"><img src="docs/media/lines.png" alt="The lines close up"></td>
    <td>
      <b>Filled dot</b><br>the chat itself<br><br>
      <b>Open circle</b><br>an agent it started, still at work<br><br>
      <b>A line that bends back</b><br>a step or an agent that is over, back in the chat where it ended<br><br>
      <b>Green bead</b><br>a commit<br><br>
      <b>Green swelling</b><br>a result: a page or file the chat showed, a pull request, or work that went into the main branch<br><br>
      <b>Purple bundle</b><br>an ultracode run, one thread for each agent, grouped by phase<br><br>
      <b>Dim bundle</b><br>things that only wait
    </td>
  </tr>
</table>

Point at a result to see what it is, and click to open it if it is something to look at. The chat with the most going on is spread out by itself. Click another one to spread that instead.

## What comes to you

<p align="center">
  <img src="docs/media/demo.webp" width="100%" alt="Ten seconds: the panel opens, a chat finishes, Enter is held to put it away, a question arrives and is answered with the arrow keys">
</p>

<table>
  <tr>
    <td width="50%"><img src="docs/media/question.png" alt="A question with its answers, everything behind it blurred"></td>
    <td width="50%"><img src="docs/media/permission.png" alt="A permission request with the exact command"></td>
  </tr>
  <tr>
    <td><b>A question</b> takes the middle, and the rest steps back. Pick with the arrow keys, or write your own answer.</td>
    <td><b>A permission</b> shows the exact command. "Always allow" is lit first, and that is a lasting rule. For commands that publish, send or delete, it is "Allow", for this one time.</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/media/reply.png" alt="The last words of a finished chat"></td>
    <td width="50%"><img src="docs/media/run.png" alt="A run with many agents, its threads in one purple bundle"></td>
  </tr>
  <tr>
    <td><b>A finished chat</b> says so in one line. Point at it to read the whole reply, and write back from there. Hold Enter and let go to put it away.</td>
    <td><b>A big run</b> stays one calm shape, however many agents it has. Each phase has a row that counts them.</td>
  </tr>
</table>

While you are typing somewhere else, your keys stay there. A question takes the keyboard only after two quiet seconds; type anything that is not an answer and the keyboard goes back, though that first key can be lost. While a video or a game fills the screen the app stays quiet, and tells you afterwards in one line.

## Install

You need the Command Line Tools 16 or later (`xcode-select --install`), not Xcode. It is made for macOS 15 and later and has only been tried on macOS 26, where the glass is Apple's Liquid Glass; before that it is a plain blur. Chats open in the Claude desktop app, so that should be installed too.

```sh
git clone https://github.com/yuvichy/notch-hub.git && cd notch-hub
app/install.sh quick        # builds it (a few minutes), starts it now and at every login
```

It shows your chats right away. To answer questions and permissions from the notch as well, connect Claude Code. This adds two hooks to `~/.claude/settings.json` and keeps a copy of the file as it was:

```sh
app/hooks/connect.py add
```

To disconnect and stop it:

```sh
app/hooks/connect.py remove
app/install.sh remove
```

Its records and a copy of the app stay in `~/.local/state/autopilot-app`, and its settings in `~/.config/autopilot-app`, until you delete them.

## Keys

- **Arrows** move between answers or chats.
- **Hold Enter** and let go: on the open page it takes you to Claude, on a reply it puts it away, on a question it sends the answer that is lit.
- **Escape** closes the page, or stops writing. A question stays until you answer it or click Later.
- **Space** ticks, where a question takes several answers.

More in [docs/keyboard.md](docs/keyboard.md), including the rules for when it may listen to a key at all.

## How it works

- **It reads what is already there.** Claude Code writes down each chat while it works. The app listens for changes to those files and reads only what was added, so news is usually on the screen within half a second.
- **Unknown stays unknown.** What cannot be read is shown as missing, never as a guess.
- **It fails open.** If the app is not running, Claude Code asks in the chat, as it always did.
- **It stays on your Mac.** The app opens no network connection and has no account and no analytics. For fresh usage numbers it asks the `claude` and `codex` programs you already have, without sending a prompt.
- **It is tested where it moves.** The suite steps through the animations picture by picture and checks that no word is cut, nothing overlaps and everything stays centred: about 700,000 checks.

The core can also be used alone. `core/build.sh`, then `build/core/hub --json --real` prints everything the notch knows. The format is in [docs/state.md](docs/state.md), and so are all [settings](docs/state.md#settings).

## State of things

This is early, and built and used on one Mac: a 14-inch MacBook Pro with macOS 26.

- Most of the files it reads are not documented by Anthropic. An update of Claude Code can break a part of it. That part then says so.
- Answering from the notch is tested against stand-ins for Claude Code. It has had little use with the real one.
- Screens without a notch get the same strip at the top edge. That has not been tried on a real external display yet.
- Codex: its usage is shown, its chats are not.
- The code can also show a list of ideas and a task runner called autopilot, which is not part of this repository. Without it, that part stays hidden and nothing is ever sent to a model.

## Thanks

Some rules and ideas come from [agent-hud](https://github.com/jazzenchen/agent-hud-native-open), [CodeIsland](https://github.com/wxtsky/CodeIsland) and [claude-code-log](https://github.com/daaain/claude-code-log). What was taken and under which licence is in [THIRD-PARTY.md](THIRD-PARTY.md).

Notch hub is not made by Anthropic and not connected with it. Claude is their trademark.
