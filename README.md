<h1 align="center">Skein</h1>

<p align="center">
  Claude Code sessions and their subagents, live in the MacBook notch.<br>
  Swift and Core Animation. No dependencies, no network.
</p>

<p align="center">
  <img src="docs/media/hero.webp" width="100%" alt="The open panel: recent sessions on the left, running ones with their subagents as a timeline on the right">
</p>

<p align="center">
  <img src="docs/media/demo.webp" width="100%" alt="The panel opens, a click leads to the session in Claude, a session finishes, a question is answered from the keyboard">
</p>

## Timeline

<table>
  <tr>
    <td width="52%"><img src="docs/media/lines.webp" alt="The timeline close up"></td>
    <td>
      <b>Filled dot</b>: session<br><br>
      <b>Open circle</b>: running subagent<br><br>
      <b>Merge back</b>: tool call or subagent that ended<br><br>
      <b>Green bead</b>: commit<br><br>
      <b>Green swelling</b>: artifact, pull request, or merge into the main branch<br><br>
      <b>Purple bundle</b>: ultracode run, one thread per agent, grouped by phase<br><br>
      <b>Dim bundle</b>: idle
    </td>
  </tr>
</table>

## Prompts

<table>
  <tr>
    <td width="50%"><img src="docs/media/question.webp" alt="A question with its options"></td>
    <td width="50%"><img src="docs/media/permission.webp" alt="A permission request with the exact command"></td>
  </tr>
  <tr>
    <td><code>AskUserQuestion</code>, including multi-select and free text.</td>
    <td><code>PermissionRequest</code>. "Always allow" is preselected and writes the suggested rule. Commands that publish, send or delete get a one-time "Allow" instead.</td>
  </tr>
  <tr>
    <td width="50%"><img src="docs/media/reply.webp" alt="The final message of a session"></td>
    <td width="50%"><img src="docs/media/run.webp" alt="A run with many agents as one bundle"></td>
  </tr>
  <tr>
    <td>Final message on hover, with a reply field.</td>
    <td>Runs collapse to one row per phase.</td>
  </tr>
</table>

A prompt takes keyboard focus only after two seconds without a keystroke elsewhere. Any key that is not an answer hands focus back; that one keystroke can be lost. Full-screen video and games suppress everything until they end.

## Install

Command Line Tools 16+, macOS 15+. Developed on macOS 26; older versions get a plain blur instead of Liquid Glass.

```sh
git clone https://github.com/yuvichy/skein.git && cd skein
app/install.sh quick          # build, start, add a LaunchAgent
app/hooks/connect.py add      # optional: answer prompts from the notch
```

`connect.py` adds two hooks to `~/.claude/settings.json` and backs the file up first. Without them Skein is read-only.

```sh
app/hooks/connect.py remove && app/install.sh remove
```

State stays in `~/.local/state/autopilot-app`, config in `~/.config/autopilot-app`.

## Keys

| Key | |
| --- | --- |
| Arrows | move between options or sessions |
| Hold Enter, release | page: open in Claude. Reply: dismiss. Prompt: submit |
| Space | toggle, in multi-select |
| Escape | close the page or leave a text field. Prompts stay |

Focus rules: [docs/keyboard.md](docs/keyboard.md)

## Internals

- **Input:** FSEvents on Claude Code's transcripts, reading only appended bytes. Typically under 500 ms from write to screen.
- **Prompts:** hooks talk to the app over a Unix socket and fail open. If Skein is not running, Claude Code prompts as usual.
- **Usage:** read through the local `claude` and `codex` binaries. No prompt is sent, no tokens are spent.
- **Tests:** animations are stepped frame by frame and checked for clipped text, overlap and centring, about 700,000 assertions.
- **Headless:** `core/build.sh && build/core/hub --json --real` prints the full state. Schema and settings: [docs/state.md](docs/state.md)

## Limitations

- Transcript formats are undocumented and can change with any Claude Code release. Unparsed data is shown as missing, not guessed.
- Prompts are tested against a simulated Claude Code, with little use against the real one so far.
- Built and used on one 14-inch MacBook Pro. The strip for displays without a notch has not been tried on real hardware.
- Codex: usage only, no sessions.
- The code contains an idea list and a task runner ("autopilot") that are not part of this repository. They stay hidden without it.

Session contents in the screenshots are made up.

## License

[MIT](LICENSE). Third-party parts keep their own licenses, listed in [THIRD-PARTY.md](THIRD-PARTY.md). Rules and ideas from [agent-hud](https://github.com/jazzenchen/agent-hud-native-open), [CodeIsland](https://github.com/wxtsky/CodeIsland) and [claude-code-log](https://github.com/daaain/claude-code-log).

Not affiliated with Anthropic.
