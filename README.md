<h1 align="center">skein</h1>

<p align="center">
  Claude Code sessions and their subagents, live in the MacBook notch.<br>
  Native Swift on Core Animation. Zero dependencies, no network access of its own.
</p>

<p align="center">
  <img src="docs/media/hero.webp" width="100%" alt="The open panel: recent sessions on the left, running ones with their subagents as a timeline on the right">
</p>

<p align="center">
  <img src="docs/media/demo.gif" width="100%" alt="The panel opens, a click leads to the session in Claude, a session finishes, a question is answered from the keyboard">
</p>

Skein tails every Claude Code transcript on the machine, folds them into one state and draws it as a live timeline: sessions are lines, subagents are threads that branch off and merge back. Questions and permission requests surface in the notch and are answered from the keyboard, without switching windows.

## Under the hood

22,000 lines of Swift, 16,000 more of tests, built by `swiftc` and a shell script. No packages, no Xcode project.

- **Transcript reader at 470 MB/s.** FSEvents wakes it and it resumes at its last byte offset. A SIMD16 scan drops irrelevant records before any JSON is parsed, and tool results over 32 KB are resolved in a single `memchr` pass without decoding. Typically under 500 ms from write to screen.
- **One pure state machine.** Every pointer, keyboard and timing rule lives in a value type: `mutating func handle(_ e: Event, at now: Double) -> [Effect]`. It owns no window, no timer and no clock, so every race condition is a unit test.
- **Closed-form springs.** Motion is solved analytically per timestep, not integrated. It is identical at 60 and 120 Hz and keeps its velocity when a target changes mid-flight. The edge that swells toward the pointer is a row of independently damped springs.
- **Logarithmic time axis.** A cubic in log time spaces now, 1, 5 and 30 minutes evenly with continuous velocity, so a ten-second-old tool call and a twenty-minute-old agent share one line.
- **Pixel tests without a screen.** `CARenderer` draws the app's real layer tree into a Metal texture. Tests read the pixels back, frame by frame, and fail on clipped text, overlap or anything off center: 740,000 assertions in total. The panels on this page come out of the same renderer.
- **Asserted frame budgets.** The suite fails if a frame needs more than 4 ms of main-thread time at p98 while the panel opens.
- **Keyboard arbitration.** Notifications never take focus. A bare Return is registered as a hot key while one is up: held, it dismisses; tapped, the keystroke is replayed into the frontmost app. That needs Accessibility access; without it, Return is only taken under the pointer. [All focus rules](docs/keyboard.md)
- **Shell-aware permissions.** Commands are tokenized the way a shell would, through wrappers like `nohup` and `time`, to decide whether "Always allow" is a safe default.
- **Liquid Glass without the SDK.** `NSGlassEffectView` is resolved at runtime, so the macOS 15 SDK builds it and older systems fall back to a blur.
- **Fail-open hooks.** Prompts travel over a Unix socket. If Skein is not running, Claude Code asks as usual.

The core runs headless: `core/build.sh && build/core/hub --json --real` prints the full state. Schema and settings are in [docs/state.md](docs/state.md). Usage comes from the local `claude` and `codex` binaries, without sending a prompt.

<sub>Throughput measured on 578 MB of real transcripts, M1 Max, optimized build.</sub>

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

A prompt takes focus only after two seconds without a keystroke elsewhere, and any key that is not an answer hands it back (that one keystroke can be lost). Full-screen video and games hold everything until they end.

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

## Limitations

- Transcript formats are undocumented and can change with any Claude Code release. Unparsed data is shown as missing, not guessed.
- Prompts are tested against a simulated Claude Code, with little use against the real one so far.
- One display at a time: with an external monitor attached, Skein stays on the MacBook. The strip for displays without a notch has not been tried on real hardware.
- Built and used on one 14-inch MacBook Pro.
- Codex: usage only, no sessions.
- The code contains an idea list and a task runner ("autopilot") that are not part of this repository. They stay hidden without it.

Session contents in the screenshots are made up.

## License

[MIT](LICENSE). Third-party parts keep their own licenses, listed in [THIRD-PARTY.md](THIRD-PARTY.md). Rules and ideas from [agent-hud](https://github.com/jazzenchen/agent-hud-native-open), [CodeIsland](https://github.com/wxtsky/CodeIsland) and [claude-code-log](https://github.com/daaain/claude-code-log).

Not affiliated with Anthropic.
