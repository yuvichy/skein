# The state that `hub` prints

`core/build.sh` builds it into `build/core/`, `core/build.sh test` also runs the tests.

- `hub --json` prints everything once. `--day 2026-12-24` shows another day under `today`.
- `hub --watch` prints one line of JSON at once and another when something changed. It ends when the program that started it is gone, so it cannot be started by launchd itself.
- Both print private words, so for your own home they want `--real`; `HOME` in the environment changes nothing, `--home DIR` does.
- `--addresses` also prints the e-mail addresses of the accounts, which are `null` without it.
- `--home DIR` reads another home folder than your own. `--put-back` (only with `--home`) lets it repair the list of ideas, see "Nothing said gets lost".
- In Swift: `let hub = Hub(home: NSHomeDirectory(), putsBack: true)`, then `hub.read()` returns `State`, the same fields as here. `hub.hasChanged()` costs about a millisecond. The app asks it when the system names a changed file (`app/Follow.swift`), and by the clock only every 30 seconds.

Every field is always there. **`null` means unknown** (or: does not apply), never a guess. Times are UTC; the interface counts up from `startedAt` by itself, so that a running clock is no change.

```json
{
  "schema": 1,
  "generatedAt": "2026-01-02T15:04:05Z",
  "chats": [
    {
      "id": "0b1c...", "pid": 4711, "name": "Shop", "folder": "/work/shop",
      "runsIn": "claudeApp", "hostSessionId": "local_12ab", "jobId": null, "tty": null,
      "openURL": "claude://claude.ai/epitaxy/local_12ab", "otherURL": "claude://code/continue?session=local_12ab",
      "state": "working", "since": "2026-01-02T14:50:00Z",
      "turn": {"startedBy": "user", "startedAt": "2026-01-02T14:50:00Z", "endedAt": null, "seconds": null},
      "step": {"text": "Painting the frame", "source": "task", "tool": "List the brushes"},
      "running": {"agents": 3, "workflows": 0, "shells": 1, "monitors": 0},
      "lastMessage": {"text": "**Two** coats are on.", "preview": "Two coats are on.", "at": "2026-01-02T14:58:00Z", "cut": false, "isError": false},
      "userMessage": {"text": "Paint it blue", "preview": "Paint it blue", "at": "2026-01-02T14:50:00Z", "cut": false, "isError": false},
      "opens": {"now": false, "because": "it is at work", "at": null},
      "account": "4be1d357689f0c2a",
      "needs": null,
      "agentsAtWork": 3,
      "work": {
        "context": 191000, "whole": 367000, "failing": null,
        "stretches": [{"kind": "writing", "from": "2026-01-02T14:50:00Z", "to": "2026-01-02T14:58:00Z"}, {"kind": "waiting", "from": "2026-01-02T14:58:00Z", "to": null}],
        "rounds": [{"from": "2026-01-02T14:50:00Z", "to": null}],
        "commits": [{"at": "2026-01-02T14:57:00Z", "text": "Blue door"}],
        "results": [{"at": "2026-01-02T14:56:00Z", "kind": "push", "name": "Send the frame", "paths": [], "link": null, "branch": "dev"}, {"at": "2026-01-02T14:58:00Z", "kind": "files", "name": "The door in blue.", "paths": ["/work/shop/door.png"], "link": null, "branch": null}],
        "things": [
          {
            "id": "a0123456789abcdef", "kind": "agent", "name": "Sand the frame", "phase": null, "parent": "0b1c...", "startedAt": "2026-01-02T14:51:00Z", "ended": null,
            "brought": null, "step": {"text": "Reading frame.txt", "since": "2026-01-02T14:59:00Z"}, "failing": 3,
            "stretches": [{"kind": "waiting", "from": "2026-01-02T14:59:00Z", "to": null}], "commits": [{"at": "2026-01-02T14:55:00Z", "text": "Smooth frame"}],
            "results": [{"at": "2026-01-02T14:56:00Z", "kind": "files", "name": "frame.png", "paths": ["/work/shop/frame.png"], "link": null, "branch": null}],
            "queue": null, "failed": null
          },
          {
            "id": "wf_0a1b2c3d-4e5", "kind": "run", "name": "paint-all", "phase": null, "parent": "0b1c...", "startedAt": "2026-01-02T14:52:00Z",
            "ended": {"at": "2026-01-02T15:00:00Z", "how": "finished", "proof": "record"},
            "brought": null, "step": null, "failing": null, "stretches": [], "commits": [], "results": [], "queue": [{"name": "Sand", "done": 4, "running": 0, "waiting": 0}], "failed": 0
          }
        ]
      }
    },
    {
      "id": "5e6f...", "pid": 4712, "name": "Bell", "folder": "/work/bell",
      "runsIn": "terminal", "hostSessionId": null, "jobId": null, "tty": "ttys003", "openURL": null, "otherURL": null,
      "state": "needsYou", "since": "2026-01-02T15:00:00Z",
      "turn": {"startedBy": "timer", "startedAt": "2026-01-02T14:59:00Z", "endedAt": null, "seconds": null},
      "step": null, "running": {"agents": 0, "workflows": 0, "shells": 0, "monitors": 0},
      "lastMessage": null, "userMessage": null,
      "opens": {"now": true, "because": "it asks you", "at": "2026-01-02T15:00:00Z"},
      "agentsAtWork": 0, "work": null,
      "needs": {
        "kind": "question", "text": "Which tone?", "tool": null, "command": null, "from": null, "input": null, "leavesSandbox": null, "folder": null, "request": null,
        "questions": [{"text": "Which tone?", "header": "Tone", "severalAnswers": false, "options": [{"label": "High", "description": "rings far"}]}]
      }
    },
    {
      "id": "7a7b...", "pid": 4713, "name": "Fence", "folder": "/work/fence",
      "runsIn": "terminal", "hostSessionId": null, "jobId": null, "tty": "ttys004", "openURL": null, "otherURL": null,
      "state": "needsYou", "since": "2026-01-02T15:01:00Z",
      "turn": {"startedBy": "user", "startedAt": "2026-01-02T14:59:00Z", "endedAt": null, "seconds": null},
      "step": null, "running": {"agents": 1, "workflows": 0, "shells": 0, "monitors": 0},
      "lastMessage": null, "userMessage": null,
      "opens": {"now": true, "because": "it asks for permission", "at": "2026-01-02T15:01:00Z"},
      "agentsAtWork": 0, "work": null,
      "needs": {
        "kind": "permission", "text": "asks for permission", "tool": "Bash", "command": "git push origin dev", "from": "hook",
        "input": {"command": "git push origin dev", "description": "Send it"}, "leavesSandbox": false, "folder": "/work/fence", "request": "3F1C...",
        "questions": []
      }
    }
  ],
  "inbox": {
    "waiting": ["msg_01ab-1767366225000"], "more": 0,
    "replies": [
      {
        "id": "msg_01ab-1767366225000", "chatId": "5c5c...", "name": "Bell", "at": "2026-01-02T15:03:45Z", "kind": "tells",
        "line": "The bell rings again.", "text": "The bell rings again.\n\n- see the page", "spans": [{"start": 25, "length": 8, "kind": "link", "url": "https://example.org"}], "cut": false,
        "isRead": false, "isTold": false, "returns": false, "until": null, "openURL": null, "otherURL": null
      }
    ]
  },
  "earlier": [
    {
      "id": "3d3d...", "name": "Gate", "folder": "/work/gate", "tool": "claude", "at": "2026-01-01T17:20:00Z", "about": "Does the gate still creak?", "seconds": 1240,
      "reply": {
        "id": "msg_03cd-1767288000000", "chatId": "3d3d...", "name": "Gate", "at": "2026-01-01T17:20:00Z", "kind": "tells",
        "line": "The gate is quiet now.", "text": "The gate is quiet now.", "spans": [{"start": 4, "length": 4, "kind": "bold", "url": null}], "cut": false,
        "isRead": true, "isTold": false, "returns": false, "until": null, "openURL": null, "otherURL": null
      },
      "rounds": [{"from": "2026-01-01T17:00:00Z", "to": "2026-01-01T17:20:00Z"}],
      "commits": [{"at": "2026-01-01T17:18:00Z", "text": "Oil the hinge"}],
      "results": [{"at": "2026-01-01T17:19:00Z", "kind": "files", "name": "gate.png", "paths": ["/work/gate/gate.png"], "link": null, "branch": null}],
      "openURL": null, "otherURL": null
    }
  ],
  "usage": {
    "week": {"usedPercent": 59, "resetsAt": "2026-01-08T01:00:00Z", "observedAt": "2026-01-02T15:03:00Z"},
    "fiveHours": {"usedPercent": 12, "resetsAt": "2026-01-02T18:00:00Z", "observedAt": "2026-01-02T15:03:00Z"},
    "pace": {"percentPerDay": 37.2, "from": "2026-01-01T01:00:00Z", "to": "2026-01-02T15:03:00Z", "lastsUntilReset": false, "usedUpAt": "2026-01-03T17:30:00Z"},
    "recentPace": {"percentPerDay": 9.8, "from": "2026-01-02T10:00:00Z", "to": "2026-01-02T15:03:00Z", "lastsUntilReset": true, "usedUpAt": null}
  },
  "accounts": [
    {
      "id": "4be1d357689f0c2a", "tool": "claude", "name": null, "plan": "Max", "address": null, "signedIn": true, "places": ["/Users/ann/.claude"], "usedAt": "2026-01-02T15:03:00Z",
      "state": "known",
      "limits": [
        {
          "id": "weekly_all", "name": "Weekly", "scope": null, "length": 604800, "state": "known", "usedPercent": 59, "resetsAt": "2026-01-08T01:00:00Z", "seenAt": "2026-01-02T15:03:00Z",
          "pace": {"percentPerDay": 37.2, "from": "2026-01-01T01:00:00Z", "to": "2026-01-02T15:03:00Z", "lastsUntilReset": false, "usedUpAt": "2026-01-03T17:30:00Z"},
          "recentPace": {"percentPerDay": 9.8, "from": "2026-01-02T10:00:00Z", "to": "2026-01-02T15:03:00Z", "lastsUntilReset": true, "usedUpAt": null}
        }
      ]
    },
    {"id": "9f0c2a4be1d35768", "tool": "codex", "name": null, "plan": null, "address": null, "signedIn": false, "places": [], "usedAt": null, "state": "notKnown", "limits": null}
  ],
  "runsOutFirst": {"account": "4be1d357689f0c2a", "limit": "weekly_all", "at": "2026-01-03T17:30:00Z"},
  "ideas": {
    "revision": "9f0c2a4be1d35768",
    "items": [
      {
        "id": "c1d2e3f405162738", "state": "next", "because": null,
        "title": "Build a kite", "text": "It flies in little wind.",
        "words": [{"at": "2026-01-01 09:30", "text": "a kite, a red one"}],
        "notes": ["2026-01-02: the cloth is here."],
        "folder": "/work/kite", "notBefore": null, "partOf": null, "section": "Ideas",
        "share": {"usedPercent": 1.5, "limitPercent": 6},
        "openURL": "claude://code/new?q=Build%20a%20kite&folder=%2Fwork%2Fkite",
        "item": "Build a kite. It flies in little wind. (user, 2026-01-01 09:30: \"a kite, a red one\") @/work/kite"
      }
    ],
    "nextUnknown": null,
    "missing": [{"n": 12, "at": "2026-01-02 09:12", "title": "Paint the door", "words": "blue like the sea", "again": true}],
    "renamed": {"0a1b2c3d4e5f6071": "c1d2e3f405162738"}
  },
  "today": {
    "date": "2026-01-02",
    "chats": [{"title": "Shop", "text": "The door is blue.", "at": "2026-01-02T12:00:00Z", "chatId": "0b1c...", "openURL": "claude://claude.ai/epitaxy/local_12ab"}],
    "autopilot": [{"title": "Sand the frame", "text": "frame sanded", "at": "2026-01-02T03:00:00Z", "chatId": "77aa...", "openURL": null}],
    "ticked": [{"title": "Order the spring", "text": null, "at": null, "chatId": null, "openURL": null}]
  },
  "autopilot": {
    "enabled": true, "status": "idle", "detail": null, "pausedUntil": null, "worksOn": null, "ideaId": null, "chatId": null, "startedAt": null,
    "countdown": {"ideaId": "c1d2e3f405162738", "title": "Build a kite", "startsAt": "2026-01-02T15:09:00Z", "held": false, "seconds": 300, "left": null},
    "notStarted": {"ideaId": "c1d2e3f405162738", "title": "Build a kite", "why": "the week's share is used up", "at": "2026-01-02T15:02:00Z"}
  },
  "problems": [{"source": "disk", "text": "3 GiB free"}]
}
```

## Chats

In the order they were started, so that rows do not jump. Only living ones; `claude -p` runs of scripts, and names that begin like `hideNamesStarting`, are left out.

| Field | Values |
|---|---|
| | Chats of the user only: never `claude -p`, sessions of autopilot, chats in `/tmp` and the like, or what `hideNamesStarting` names. One filter (`Hub.read`) for these rows, the inbox, the earlier chats and every count; so there can be fewer than in `claude agents`. |
| `runsIn` | `claudeApp`, `terminal`, `background`, `null` (another place, such as an editor) |
| `state` | `working`: a turn goes on, or an agent, workflow, shell or monitor of it still runs. `needsYou`: see `needs`. `done`: its last turn ended by itself, and it is known that nothing of it runs. `idle`: never asked, interrupted, or done for longer than `idleAfterMinutes`. `unknown`: its turn is over but something may still run (then `running` has a `null`), or nothing tells it. |
| `since` | working: start of the turn or of the oldest thing that runs; needsYou: since it asks; done and idle: end of the turn |
| `turn.startedBy` | `user`: typed, wrote into the turn while it went on, or replied in the notch (words that begin `The user wrote this reply in their notch app: `, through the Stop hook). `timer`: a scheduled prompt. `agent`: an agent, workflow, monitor or command of the chat came back. `chat`: another chat wrote to it. `system`: Claude Code itself. `null`: it does not say, such as for scripts. |
| `opens` | whether the notch opens by itself for the chat as it is now, see below |
| `turn.endedAt` | `null` while the turn goes on. `working` with an `endedAt` means: Claude waits for its agents. |
| `step.source` | the best known, in this order: `task` (its task list), `summary` (Claude Code's own few words, background chats only), `tool` (the call that runs), `message` (what it said last). `step.tool` is the running call, whatever the source. |
| `needs.kind` | `permission`: see below. `question`: `questions` with their options; empty if it only asked in its text. `plan`: `text` is the plan. `error`: the turn ended with one. `other`. |
| `openURL`, `otherURL` | Addresses of exactly this chat in the Claude app (`core/HubCore/Links.swift`). A chat of the app has two, the one to try first and an older one. Every other one, also in the background, has `claude://code/ID` if its session file has a `bridgeSessionId`: **read in the app's code, not tried**; `hub` prints the ID as `session_…`. Nothing leads to Terminal; `tty` only tells whether a chat is in front. With `resumeLinks` it gets `claude://resume?session=ID`, which brings it into the app: **read in the app's code, not tried**, so it is off. |
| `lastMessage.text` | Markdown as Claude wrote it, at most 20,000 characters (`cut`); `preview` is one plain line. In Swift `hub.lastMessage(of: id)` is the whole of it as plain text, and `Hub.plain(markdown)` does the same with any text. |

### What a chat does and started (`agentsAtWork`, `work`)

Read by `Agents.swift` from the logs under `~/.claude/projects` alone. In Swift, `work` is only there while `hub.isOpen = true` (`hub --json` sets it, `hub --watch` does not); `agentsAtWork` always is. `hub.reach` (1800 s) is how far back `stretches` and `things` go.

| Field | Values |
|---|---|
| `context` | tokens in its memory at the last answer; `null` from a summary to the next answer. |
| `whole` | at how many tokens Claude Code summarizes this chat, never less than `context`; `null`: not known. See below. |
| `brought` | of an agent that came back by itself: how what it said last begins, at most 160 characters; else `null`. |
| `failing` | how many of the newest finished steps failed in a row, only from three on; calls of one answer are one step. The next that works ends it, and so does the end of the turn or agent. |
| `stretches` | `writing`, or `waiting` for a tool; under 2 s joins the one before. Between two it rests: its turn is over. |
| `rounds`, `commits` | of the whole chat. A commit counts if the good end of its command proves it, or if the command printed it; `--amend` is none, and `text` is `null` if the message came from a file. |
| `results` | what came of it, also on each agent. `files`: shown to the user with `SendUserFile`, all of one call are one. `page`: published, with its `link`. `push`, `merge`: into dev, main or master (`branch`). `request`, `accepted`: a pull request opened (`link`), and merged. The same thing within a minute is one: a merge and the push that sends it are the merge. |
| | A push or merge counts if the good end of its command proves it, or if git printed it. Left out, because the logs do not tell: a merge in another folder whose branch is not named, and which quiet push had nothing to send (`git push -q` says neither). |
| `things[].kind` | `agent`, `run` (a workflow), `command` (in the background). They stand in the order of their start. |
| `things[].parent` | the chat, agent or run it belongs to; `null` if that is not known |
| `things[].ended` | `null` as long as nothing proves an end, also for something that has been silent for long. `proof`: `mark` (in the agent's file), `journal` and `record` (of the run), `run` (its run ended), `note` (the chat was told), `restart` (the chat's process is younger, so it is `gone`). |
| `things[].step` | the call that runs, or what it said last; `since` for its age |
| `things[].queue` | the phases of a run in their order. **`waiting` is `null` while it runs:** an agent stands in the journal only once it starts. |
| `things[].failed` | agents of a run that ended so, or fail now. While a run goes on, one that ended without a result cannot be told from one at work. |

`whole` is learned from the summaries of the past (`Memory.swift`), in this order:

1. the newest automatic one of the same chat with the model it has now;
2. the newest automatic one of the same model on this Mac, by any chat or agent whose log is read here, in any account. The last ten of each model are kept in `~/.local/state/autopilot-app/memory.json` (model, size and time, no words) and count for 14 days;
3. what the documentation says (code.claude.com/docs/en/model-config, read on Dec 27, 2026): 367,000 from Claude Code 2.1.334 on and 967,000 before, for Fable, Opus 4.7, Sonnet 5, Haiku 5.5 and later ones. For every other model `null`.

Nothing is learned from a summary by hand, nor from one 30 minutes or more after the last answer: Claude Code also summarizes what lay untouched for about an hour. One below 90% of the largest known counts only if a second one or the documentation is within 10% of it; the same model can have two sizes on one Mac, one for each window.

A chat that holds up to a fifth more than that is full (`whole` = `context`): one answer can add much just before the summary. (For 367,000 that is up to 440,000, the window of 400,000 and a tenth.) With still more it has a larger window, the next larger size known: a learned one, the documented one, and for a model that the documentation names at last 967,000. If it holds more than that, too, `null`. Sizes from the future (the clock was set back) are kept, but do not count until then.

`hub.steps(chat: id, of: agent)` gives every step of an agent, or of the chat itself without `of`, for the detailed timeline: `at`, `seconds`, `kind` (`read`, `write`, `run`, `web`, `start`, `ask`, `other`), `text`, `failed`.

### What opens the notch

`opens.now` with its reason (`because`); `at` stays the same as long as it is about the same message or question, so open once per `at`.

| What | Opens |
|---|---|
| a question, a plan, a permission, an error | always. A line `needs input:` in the last words of a finished turn is a question, and so is `needsAsk` in the job of a background chat, whatever `state` that has: the chat is `needsYou` |
| any finished turn whose last words have a line that begins with `result:` or `failed:` | always |
| a finished turn while agents or workflows of the chat still work, or with a wake-up to come | not yet: it goes on by itself and says more |
| a finished turn that the user started | otherwise always, also if a shell or monitor is left: a server never ends |
| a finished turn that a timer or another chat started | only with such a line, or if the Stop hook says that no timer is left |
| a finished turn that an agent or Claude Code itself started, or that does not say who did | with such a line, or if nothing of the chat runs any more: then it is `done` |
| the middle of a turn, what the user stopped, what ended longer than `idleAfterMinutes` ago | never |

How long a message is, or how it looks, does not count.

### What still runs

An agent that says "is waiting on its own background work" has not ended: it counts for up to an hour more, until its real end, which the file beside its log tells first (`finished`, `stoppedByUser`). To show a number take `agentsAtWork`. Claude Code itself knows best what runs, and tells it the Stop hook. The interface hands that on, and it holds until the next turn:

```swift
if let s = Stopped(hook: data) { hub.stopped(s) }   // what Claude Code gave the Stop hook: background_tasks, session_crons
```

A list that is missing there says nothing; an empty one says that nothing runs. A wake-up that is still to come makes a chat `unknown`, not `done`.

### Permissions

The files only say that a chat asks for permission, never for what: then `needs` has the `text` and nothing else. The exact request comes from the PermissionRequest hook. The interface tells the hub whose hooks wait:

```swift
let request = Asked(hook: data)          // what Claude Code gave the hook; nil if it is no request
hub.asked.insert(request)                // its hook waits
hub.asked.remove(request)                // it has its answer, or it is gone
hub.closed                               // after each read(): end these hooks without a word, and remove them
```

That a hook waits is not enough, because a yes in the chat does not end it. A request is open while its hook waits, **and** the chat's `status` is `waiting`, **and** the transcript has no result for the same tool and input from after the request. Of several requests for the same call as many are open as such calls have no result, the newest ones. What two `read()` in a row found over (its chat does not wait any more or is not there, or the result is), is in `hub.closed` and stays closed; at the first of the two it is only not shown. `hasChanged()` asks for that second look by itself.

A request of an agent of a chat is none for the notch: Claude Code waits for our hook before it shows its own question, so `Asked` is `nil` and the connection has to be dropped at once. In a background chat Claude Code throws the answer away: its request is in `hub.closed` after the first `read()`, and `needs` still says what it wants but has no `request`, so there is nothing to allow or deny, only "Answer in Claude".

`needs` shows the oldest open one, with `from: "hook"`: the `tool`, its whole `input` (for the tool of a server, too; what is no text as JSON), out of that the `command` (or path, or address), whether it asks to leave the sandbox, the `folder`, and `request`, the `id` of the `Asked`. Claude's questions and plans come through the same hook and keep their `kind`. `hub --json` has no such source.

## Inbox

What the chats said to the user: the reply that ended each turn, and each question that stands open. `replies` has the last one of each chat and all unread ones, the newest first: it is the list "what your chats last said". `waiting` has the ids of those that want to be seen now, at most five, the oldest first; `more` come after them. What needs the user is always among the five.

```swift
hub.dismiss(state.inbox.waiting)   // the user let go of the ones that were shown: exactly those are read
hub.unseen(ids)                    // these were shown and went by themselves: they do not wait any more, and stay unread
hub.returned(ids)                  // these are shown again, as the user came back: they wait once more, and never come back after that
hub.inFront = chat.id              // or nil. What this chat says is read at once
Styled(markdown)                   // any text of Claude in the same way; Hub.opening(markdown, 80) its one line
```

| Field | |
|---|---|
| `kind` | `tells`. Or it needs the user: `question` (a form, a plan, a background chat that waits for words, a line `needs input:`), `permission`, `error`, `limit` (then `until` says when it ends). A question mark in a text is no question: being called for nothing is worse. |
| `line` | One line of at most 110 letters, whole words. The first sentence; with the next one if that is a word like "Done."; with the first points if it only announces them. If the reply begins with a list, a table or code, the first whole pieces of that. A line `result:` comes before all this. Too long, it ends with "…" at a comma or the like. Of a question it is the question, of a permission what the command does and the command. |
| `text`, `spans` | The whole reply without Markdown signs, `- ` for points, two spaces for each step inwards, a table row with two spaces between its cells, `▎ ` before a quote. `spans` say where it is `bold`, `italic`, `code`, `link` (`url`, only `http`, `https`, `mailto`) or `dim`, counted in UTF-16 like `NSRange`. Over 20,000 letters it is `cut`. |
| `isRead` | dismissed; or the user wrote in that chat afterwards; or it was in front; or it needs nobody any more. With `comes: finished`, what is not worth telling (a timer that found nothing) never was unread, unless it stands for an earlier word that nobody saw (below). |
| `isTold` | unread, and no line comes for it any more. Hand it to `dismiss` when the user saw it in the list. |
| `returns` | unread and worth a line: it may be shown once more when the user comes back to the Mac. After `returned` never again, also after a new start; a word that only stands for earlier ones has it as long as one of those was not shown again. |
| `openURL`, `otherURL` | only if it needs the user. An update leads nowhere. |

**Everything a chat says at the end of a turn waits at once** (`"comes": "everything"`, the usual value): however short it is, whoever began the turn, and also while agents of it still work. Words in the middle of a turn are none; as long as the Stop hooks run the turn is not over, as they may send Claude on. Of each chat only the newest word waits, so `waiting` and `more` count chats; it stands for those before it, and is told in their line (`Model.follow`). A word that equals the last one of its chat tells nothing, unless the user wrote in between. Nobody is told of the chat in front. What the other rule had held back when this one begins (a new version, or the setting) stays unread without a line.

With `"comes": "finished"` only what is worth it waits: a reply waits as soon as its chat `opens` (above). An answer to the user while agents still work stays unread in the list and waits together with what comes at the end, if it is longer than 300 letters; a short one gives way to the next. The same words again from the same chat are one reply, the newest.

**What went by itself and was not seen stays unread behind whatever the chat says next.** The list then shows only the newest word of that chat, and that one is unread until the user saw it, wrote there or had the chat in front, also if it is only a timer that found nothing. So a chat that goes on by itself for days is one place in the list. With `comes: finished` a chat keeps the five newest of those that still wait; its last word stands for the older ones.

Never in it: `claude -p`, chats of autopilot, chats in `/tmp` and the like, agents.

With `putsBack` it is remembered in `~/.local/state/autopilot-app/inbox.json` (mode 600, written in one step, with the text of what the list shows), so a restart loses nothing: what was said meanwhile is found in the transcripts, up to 48 MB back. The first time, what stands there already counts as read. That goes also for chats that began and ended while the app was not there, up to a week back.

## Earlier chats

`earlier`: the newest chats that are over, about 20, for the rows below those of `chats`. Read by `History.swift` on a thread of its own, so **the first `read()` has `null`** ("not looked yet"), and `hasChanged()` is true once they are there; `[]` means that there are none. A program that asks only once sets `hub.waitsForEarlier = true`. It looks again when a chat came or went, else once a minute.

The page asks two functions when it draws, because both answers change as time passes:

```swift
let rows = Earlier.order(state.earlier ?? [], now: now)   // again whenever the words of a time change
Earlier.ago(row.at, now: now)                             // "just now", "5m ago", "2h ago", "yesterday", "Tuesday", "Dec 3", "Dec 3, 2025"
```

`order` puts the newest first; of those for which `ago` gives the same words, the one with more `seconds` stands first. Write the time of a row only with `ago`, or the order looks wrong. An hour count goes on past midnight for 12 hours.

| Field | |
|---|---|
| `name` | as `today` has it: the name of the chat, else its last words of the user |
| `at` | when it last did or was told something, from the log and not from the date of the file |
| `about` | the last request, in one line; `reply.line` is what came of it |
| `reply` | what it said last, the same as in `inbox.replies` and with the same `id`, always read. The inbox keeps a closed chat for a day, an unread one for a week: on the left leave out the replies that stand there already. |
| `rounds` | its last 40 turns, for the line. A wait for the user in the middle of a turn is part of it, as in `work.rounds`. |
| `seconds` | all its turns together, as the log gives them: without waiting for the user. The Claude app writes no such number; there it is from the first words of each turn to its end, so a wait for a permission counts in. `null`: not counted yet, or no turn came to an end by itself; then the row keeps its place by date. |
| `commits`, `results` | of the last 2 MB of the log only |
| `openURL`, `otherURL` | if the Claude app has the chat in its own list (`claude-code-sessions`), else by the last `bridge-session` record of its log, or with `resumeLinks`; else `null`: nothing to click |
| `tool` | always `claude`. Codex is left out: every log of it seen so far was a run of a program. |

Never in it: chats that are open; `claude -p` (`sdk-...`); logs of agents; autopilot's sessions; what `hideNamesStarting` names; a chat without a word typed by a person; the same conversation twice (a chat that went on under another id begins with the same record, the newer one counts, also if the user made two of one); a chat that a program started, which is one in the background that had its name before its first words, until the user writes in it; and one in a folder where programs try things: `/tmp` and the like, or `build`, `dist`, `tmp`... inside a repository (a worktree there does count).

Hidden signs in the texts are left out where the page draws (`Signs.still`), so the places of `spans` stay true.

`~/.local/state/autopilot-app/history.json` keeps how far each log was counted: ids and numbers, no words. On this Mac (440 logs, 885 MB) the first look took 0.17 s in the background, a later one 7 ms.

## Accounts

Everybody this Mac knows of, whatever the tool: from the login folders, from who began the chats of the last 30 days, and from the app's own log. Nobody has to set anything. The order is fixed, those who are signed in first; the page can order by `usedAt` when it opens.

| Field | |
|---|---|
| `id` | a hash, the same in every folder and after signing in again. One account in two folders is one. |
| `name` | of the workspace, if it is no e-mail address. Often `null`. |
| `address` | the e-mail address, for telling two accounts apart. `hub --json` leaves it out without `--addresses`; in Swift `Account.address` always has it, so show it only where two would look the same, and shortened. |
| `signedIn`, `places` | the login folders where it is signed in right now. For Codex, which says so only when asked, it is the one who worked there last; the same for the Claude app, which has a login of its own (then its folder is among the `places`). |
| `limits` | `null`: **not known**, which is common on the first day. `[]`: it has none. |
| `state` | of the limit that is known best, or `notKnown` |

| `limits[]` | |
|---|---|
| `name` | "5h", "Weekly", "Monthly", or for a limit of one model its word. `scope` is that model in the tool's own words, `null` for a limit of everything. |
| `length` | in seconds; `null` if nobody says |
| `state` | `known`: the number was seen less than 15 minutes ago. `old`: earlier, so show `seenAt`. `startsAnew`: `resetsAt` has passed since, or, if nobody told it (`null`), the whole length. Then `usedPercent` is `null`, and that is never 0. |
| `usedPercent` | can be over 100 |
| `pace` | the average since the limit began, or since it was given back in the middle. It needs a seventh of the limit's length (`paceMinHours`: 24 of a week's 168). |
| `recentPace` | the last six hours of a week, other lengths in proportion, at least one hour. It needs a third of that and two percent. The two can disagree: say which one you show. |

`runsOutFirst` is the limit that is over first, of any account that is signed in and was used in the last day (if none was, of all that are signed in): a limit that is used up does not stand there for days while the work goes on with another tool. `at: null` means that all of them last until their reset as far as is known; then it is the one that is used the most. The whole is `null` if no number is known. `hub.curve(account:, limit:)` gives what was seen of a limit since it began, for its curve; the log begins with the first start of the app.

`chats[].account` is who began the chat. That stays, whoever signs in later; `null` if neither the transcript nor the Claude app says.

`usage` is the week and the five hours of the Claude account that is signed in, for pages that do not read `accounts` yet. It goes when nobody uses it any more.

### Fresh numbers

The files alone grow old. `AccountKeeper` keeps the log and asks:

```swift
Thread.detachNewThread {                 // while it asks it waits for the tool, a few seconds and at most 40
    let keeper = AccountKeeper(home: home)
    while running { autoreleasepool { _ = keeper.step(isOpen: accountsAreInView) }; Thread.sleep(forTimeInterval: 5) }
}
```

- It asks a tool's own program, which uses its own login: `claude -p` with `get_usage`, `codex app-server` with `account/read` and `account/rateLimits/read`. No prompt is sent, so nothing is used up. One at a time, and only when a number is older than 15 minutes (or its reset has passed) and either `isOpen` is true or Claude works in that login folder. After a failure it waits 1, 2, 4 … 60 minutes.
- A folder that is not the usual one is given in `CLAUDE_CONFIG_DIR` or `CODEX_HOME`. For the usual one they are never set.
- **An answer counts only for the account that was signed in before and after it.** Else it is thrown away. Claude's profile is looked at again three seconds later, because Claude writes a new login first and its profile a moment after.
- **The account of the Claude app cannot be asked**: a hook does not get the app's login. But the app notes the shares for a chart of its own, in `plan-usage-history.json`: when it starts, when somebody else signs in, and every 15 minutes for a day after a right click on its icon in the menu bar (read in its code; not tried). They are read from there. So after a switch only in the app the new account has its number at once; later it is `old`, with `seenAt`, until the app notes the next.
- It never opens `auth.json` or the Keychain, never signs anybody in or out and moves no work between accounts.
- It writes only `~/.local/state/autopilot-app/accounts/`: `accounts.json` (who they are, with their address) and one `ID.jsonl` of readings for each account, a line when a number changed or ten minutes have passed. Both are readable by the user only.
- Two accounts of one tool are both fresh only if each is signed in in its own folder. One that is signed out keeps its last numbers with their time, and leaves after `accountQuietDays`.

## Ideas

Sorted by readiness, then in the order of the file. Items for merges (`#merge`) are left out. `title`, `text` and `words` of items that were written by hand are taken apart by simple rules, so a title can be clumsy.

| `state` | |
|---|---|
| `next` | the one that autopilot says it would start next, whether it is on or off |
| `ready` | nothing in the list keeps autopilot from it. `because` is autopilot's own word on what it waits for right now, if it does: somebody works in its folder, its share is used up, it needs a repository. |
| `needsYou` | `#needs-user`, or a `#from:` without a day |
| `rough` | `#rough #hold` side by side, or no folder (`because`) |
| `held` | `#hold`, `#blocked`, or a day to come |

What is not `next` or `ready` here, autopilot does not start; `core/tests/EngineTests.swift` compares this with the real program on a thousand lists. `#rough` alone means nothing to autopilot, so such an idea is shown as `ready`.

What comes next is not worked out here: autopilot writes it to its `state.json` every five minutes, also while it is off. If the list changed since then, or its last look is more than 15 minutes ago, or it never said, or it has just started one, or it cannot read the list, its config or the running sessions (`problem`), then **no idea is `next`, no ready one has a `because`, and `nextUnknown` says why.** With `nextUnknown: null` and no `next`, nothing can start now. The idea at work is `autopilot.ideaId`; it stays `ready`. Do not call the first ready one "next" instead.

`share` is how much of the week's limit autopilot used for an idea and may use. `item` is the whole item, word for word.

The file is `~/.claude/autopilot/queue.md`, autopilot's own list:

```
- [ ] Build a kite. It flies in little wind. #rough #hold @/work/kite
  > 2026-01-01 09:30: a kite, a red one
  a note from Claude
```

`#hold` keeps autopilot from starting it; `#rough` is this app's mark for "new, not ready" and always stands right before `#hold`.

Changes, in Swift with `QueueWriter(home:)`, or `hub move | mark | reword | say | add | back | drop` (run `hub --help`):

- `move(id, to: .first | .last | .before(id) | .after(id))`, with everything below it
- `mark(id, as: .ready | .rough | .held, folder:)`; ready needs a folder. To keep autopilot off an idea while the user works on it: `.held` if it is `ready` or `next`, waits for a day (`notBefore`) or is blocked, later `.ready`. Holding only adds `#hold` and giving back only takes that out, so the line is as it was: one that still waits for its day or is `#blocked` then stays `held` for that reason. Ready for one that only `#blocked` holds takes that out. Only the tags at the two ends of an item are changed, never words in it
- `reword(id, title:, text:)` gives an idea with words of the user below it another title and text and returns its new id. The words, tags, folder, notes and all else stay; refused for the idea autopilot works on
- `say(words, about: id)` keeps the words exactly, with the time
- `add(words, title:, text:, folder:)` returns the id; it is always `#rough #hold`

Give `revision` from the state to have a change refused if the list is not the one the user saw. The id stays when an idea moves or gets words, tags or a folder. It is made of title and text, so `reword` changes it: **`ideas.renamed` has the old id and the present one** of every idea reworded in the last hour at least, in the same state as the list with the new id. Whoever has an idea open looks there first: `open = state.ideas.renamed[open] ?? open`. A change with the old id reaches the idea, too.

### The cleaner version

`Cleaner(home:)` gives an idea a title and a text made from all the words the user said about it (the prompt is `core/HubCore/Prompt.swift`):

```swift
Thread.detachNewThread {                 // it waits for Claude, about 3 seconds and at most 60
    let cleaner = Cleaner(home: home)
    while running { autoreleasepool { cleaner.step() }; Thread.sleep(forTimeInterval: 5) }
}
```

- 20 seconds after the last word it asks `claude`, one idea at a time, and writes the answer with `reword`. If words came meanwhile, the answer is thrown away. The words go in by the standard input: they are in no argument, log or error.
- Only ideas that this app made: the title is still the first words that were said, or the one from here. What was written by hand or in a session is more than the words below it and is never replaced; nor is a title that the user changed.
- `readyByItself`: a new idea becomes `ready` when Claude says that somebody could begin, it has a folder (its own, or one of the list that Claude named) and nobody said anything for ten minutes. New words that open a question make it `rough` again. What the user makes of an idea by hand counts until they say more. Held, blocked, dated ones and those for the user keep their state.
- If Claude cannot be asked, nothing changes, `cleaner.problem` says why, and it tries again after 1, 2, 4 … 60 minutes.
- It remembers a hash of the words of each idea, and no words, in `~/.local/state/autopilot-app/ideas.json`. Without that file the ideas it cleaned before count as written by hand.

A wait that only the files tell of (a chat's own file says `waiting`, or its log has a question without an answer) counts for the app when it has stood for 0.4 seconds without a break (`Hub.settles`, set by `Watch`); until then the chat is at work. What a hook asks counts at once, and so does what stands there at the first look. The program `hub` looks only once and says what it finds.

Words that the user wrote into a field and did not send stand in `~/.local/state/autopilot-app/unsent.json` (mode 600) until they are sent or taken out, for seven days at most, so that a restart of the app loses none. What was meant for a request is not in it, as no request outlives the app.

### Nothing said gets lost

Autopilot's sessions write the same file, some by emptying it first or by saving an older version, and no lock stops them. So:

1. Each change is written to `queue-journal.jsonl` beside the list, one JSON object a line, and flushed to the disk, before the list is touched. If that is no plain file of the user, every change is refused.
2. No change starts from a list that is empty, not valid UTF-8, or less than half as long as when it was last seen: it waits up to 2.5 seconds. A shorter list that is whole and rests for a second counts as cleaned up, an empty one after ten minutes. Else `say` and `add` keep the words in the journal (`Refusal.kept`, exit code 4: do not ask again), the others are refused (exit code 3) and do not happen later either.
3. A copy goes to `queue-backups/` (the last 200), every other line is checked to be still there, and the file is swapped in one step. What another program wrote in that moment is merged. What a kill leaves over is looked after by the next change.
4. **What was said is watched for ten minutes**, by a hub with `putsBack`:
   - Missing in that time, it is put back once, as it was said, when nobody wrote the list for 30 seconds: a session that moves an idea in two steps has not lost it. Words go back only under their own idea; if that is gone, too, they are not made into a new one.
   - Still there at the end, it is settled. Whatever happens to it later, ticked, cleaned away, reworded, is somebody's work and never touched.
   - Missing at the end, it stands in `ideas.missing` and in `problems` until the user decides: `putBack(again: n)` or `letGo(n)`. Then words without their idea become one, `#rough #hold`.
   - The same words said about the same idea again need to stand there once, whichever of the two is left.
   - A ticked copy of the idea explains that words are gone only if it was not there when they were said.
   - Another title and text are put back the same way, but nobody is asked about them at the end. Words said under the old title go under the new one.
   - A lost mark is repeated only if it kept autopilot away, a lost move never.

## Today

`chats`: each `result:` line that a chat said on that day, once; for a background chat in the few words that Claude Code kept for it. If a chat finished another turn after its last result, that is one more line with its first sentence. A chat without a result has the beginning of its last finished turn. `autopilot`: its sessions that got something done. `ticked`: ticked in the list on that day; the file does not say by whom. The day is the one at a word like DONE or MERGED, else one at the front, after the folder, at the front of a note, or at the end; the day of a wish, a `#from:` or a deadline does not count. An item that names no such day is on no day.

## Autopilot

`enabled` is `true` only if its state file says exactly that. Missing, empty and broken read as off. Nothing here writes that file or starts autopilot.

`countdown` is there only while it is on and about to start `title`: at `startsAt`, of `seconds` in all. While it is held, `startsAt` is `null` and `left` has the seconds that are left. One whose time is over is left out if autopilot has not looked for 15 minutes. `notStarted` says why the last `autopilot run` started nothing, until the next start; its `ideaId` is `null` if it was asked for no idea or that is gone. `worksOn`, `ideaId`, `chatId` and `startedAt` are about its present session.

All of it comes from these keys of its `state.json`: `enabled`, `status`, `detail`, `paused_until`, `session`, `last_tick`, `next`, `waits`, `problem`, `countdown`, `shares`, `not_started`. An older autopilot without them reads as "not known".

The interface changes autopilot only by its own program, and only when the user asks for it:

| Command | |
|---|---|
| `autopilot on`, `autopilot off` | off also stops its session |
| `autopilot pause 1h` | no new sessions for so long; `autopilot resume` ends that |
| `autopilot stop` | stops its session and changes nothing else |
| `autopilot hold`, `autopilot go` | stops the countdown (for ten minutes at most, then it starts again; ask again to hold on) and lets it go on |
| `autopilot run "ITEM"` | starts this one now, whatever else is set; `ITEM` is `ideas.items[].item` |

## Settings

All keys of `~/.config/autopilot-app/config.json`, read again at every change. Missing keys have these values.

```json
{
  "idleAfterMinutes": 720,
  "paceMinHours": 24,
  "accountQuietDays": 30,
  "accountPlaces": [],
  "resumeLinks": false,
  "hideNamesStarting": [],
  "comes": "everything",
  "ideas": {"clean": true, "readyByItself": true, "model": "opus", "effort": "low"},

  "look": {"material": "blend", "glass": "clear", "edge_answers_pointer": true},
  "notifications": {"on": true, "quiet_during_video_and_games": true},
  "messages": {"staySeconds": 10, "awayAfter": 120},
  "allowOnceFirst": []
}
```

The first eight are the core's (`Config`, `core/HubCore/Files.swift`); a wrong value shows up in `problems`. `accountPlaces`: login folders that are not found by themselves, which are `~/.claude*` with a `.claude.json` in it and `~/.codex*` with an `auth.json`. `comes`: which words of a chat are a line under the notch, `everything` it says at the end of a turn or only what is `finished` (Inbox, above). The app reads it, too.

The others are the app's (`app/Settings.swift`); a wrong value is ignored.

| Key | What it does |
|---|---|
| `look.material` | `blend`, `glass` or `light` |
| `look.glass` | how much is seen through the window of the main page: `deep`, `middle` or `clear`, where the app starts |
| `look.edge_answers_pointer` | the black edge swells a little where the pointer comes near |
| `notifications.on` | off: nothing comes by itself; everything stands in the hub all the same |
| `notifications.quiet_during_video_and_games` | what comes while one fills the screen is kept, and told in one line afterwards |
| `messages.staySeconds` | a finished message goes back into the notch after so long; 0: it stays until Enter is held |
| `messages.awayAfter` | nobody touched the Mac for so many seconds: what came or went meanwhile shows once more afterwards; 0: never |
| `allowOnceFirst` | like `["make ship", "mcp__garden__plant"]`: beginnings of commands, in whole words, and names of tools for which a permission has "Allow" lit first and not "Always allow". They come on top of the built-in list of what sends something out of the Mac or deletes something (`app/Once.swift`). Such a command counts wherever it stands in a longer one, and so does a rule of "Always allow" that covers one. |

## The main page

Drawn from a `PageInput` (`app/PageInput.swift`, plain values; nil shows nothing). Only `app/Feed.swift` knows the core. `App.swift` gives it to the model (`m.feed = Feed.init`); without it the old sheet stays.

- While the page is open, from the moment the pointer lies on the strip until 3 s after nobody looks (`App.isLookedAt`, `Design.Time.looks`), `Watch` sets `Hub.isOpen` and reads `hub.steps(chat:of:)` right after `read` (`Feed.acts`); `News.isFull` says so. In between `Model.take` keeps the last known `work` of the chats still at work.
- What a chat runs is also read once, without anybody looking, when it is first seen at work and nothing is known of it: after a start of the app, and for a chat that begins later (`Watch.glances`, at most every 30 s). Such news is not `isFull`, only `knows`.
- The page is the same at every opening: rows are dealt from nothing with the first full news of an opening, also under a pointer, and `App.arrived` takes that news at once. Later they are dealt anew only while nobody points: when the order changed, or when something at work has no row (`Rows.look`, `Rows.wanted`). Quiet chats get what those at work leave.
- One chat is spread out, the most active one (`Rows.mostActive`: most agents at work, then most steps in the last five minutes) or the one the user clicked (`Act.spread`, `Swarm.picked`, until the page is shut: every opening chooses anew). It has a row for each agent, phase and command, then for its own last steps (`PageInput.Chat.steps`, words only for the newest ones, `Feed.acts`), at most 8, without a mark, in the second column. All others have one row, with "4 agents" where a step has its figures. A chat that is over stands beside work only within the hour after its end, one that waits for its first word as long as it is open, and both only where there is room. A chat that waits for the user is no work (`PageInput.hasWork`): then the earlier ones fill the page. Nothing at work: the last chats, the newest spread out with what it said and did. A held Enter and "Open Claude" lead to the chat in Claude (`Stop.hold`, `Feed.leads`).
- Lines on which nothing happens stand below those at work, get their rows after them and do not count for the most active chat; one alone is dimmed, two or more lie in one bundle (`app/Swarm.swift`, a pure step from page to page before `Rows` deals it): commands, agents without news for 3 minutes, and chats that rest beside work. "3 waiting" is the last row of its chat, with what the newest waits for and the longest time; "4 quiet" the last of the page, with the newest one's name. Who is in it changes only while nobody points; a click spreads and folds it. For the drawing it is a run without phases (`Kid.still`), grey, without beads and moving light; at most nine threads. `Rows.joins`: the threads come together at the end; the quiet ones always do.
- A step in words is left out where it says nothing: only a folder change, or what Claude Code says about itself (`Feed.tells`).
- The window on the right is Apple's Liquid Glass (`app/window/Glass.swift`, `GlassPane`): `NSGlassEffectView` by its public name, in its clear style: letters behind it stay letters. Our own black inside it keeps the words readable, 4.5 to 1 over a white page also with `clear`. It is made once with the stage's window. `StagePanel` lays it on the rectangle that `stage.panel.onGlass` reports at every picture, and says what the window is made of (`stage.panel.pane`): `glass`, `blur` where the class is missing, `solid` with "Reduce transparency". Only with glass the page draws no rim of its own. `"look": {"glass": "deep" | "middle" | "clear"}` in the config says how much black lies on it.
- The left side (`Aside.swift`) lists the last chats, each once, with the newest words of it (`Feed.told`), in rows of one height that end at the same distance from both edges of the glass: name, how long ago, one line cut at a word. Pointer or arrows light a row (`Aside.lit`), and there "Open" takes the place of the time: a stop of its own that no arrow reaches, missing where Claude has no address. A click on the row, or a short Return once arrows or a click have picked it (`Machine.isPicked`), opens the whole reply in the notch (`Act.read`, item "r:" + chat, `Model.read`): it counts as read, never becomes a line, and Escape leads back to the same row. It behaves like the page (`Machine.isReading`): who opens it can type at once, until the pointer moves and is not on it (`Model.reads`, by place): then the keyboard goes back at once and it closes, after a second if the pointer was not on it yet and may be on its way; only words in its field keep it, without the keyboard. Return held leads to its chat, as on the page. A held Return leads to the chat in Claude (`Stop.hold`), on both sides, whoever set the bar. A row is known by its chat, so a newer word keeps bar and click. News take a click away only where they change what lies under the pointer (`Machine.lies`). A chat that needs the user and had no row on the page was not seen and gets its line when the page is shut.
- Chats at work and chats that need the user stand first. Below them the quiet ones (`isDone`), as many whole rows as fit, newest first; where two say the same time, the one with more working time. `Feed.sorted`, `Earlier.ago`. Those that are over (`earlier`) follow the open ones; one without a link does not answer the pointer. A chat of the state `unknown` stands there too, with its ring and time only if its last turn is known to have ended, and is not counted as done. While `earlier` is `null` nothing is claimed, the frame is the usual one, and `Watch` looks again a second later; where nothing is known at all, one line stands in the middle of the window, in the usual frame (`PageInput.nothing`, `isWide`). They are dimmer (`Sight.quiet`; through the clear glass their small words less, for 4.5 to 1 over a white page) and nothing in them moves. A chat that begins or ends goes to its place only while nobody points at the page (`Rows.look`, `mayMove`).
- What is broken (`problems`) is one line at the foot of the left part, on the line of "Open Claude", in our own words, the worst first, "and 1 more" behind it (`Words.broken`, `PageInput.broken`); the list then ends a row earlier. A log that cannot be opened or holds no records is such a problem (`Transcript.isBroken`). The closed line never speaks of it.
- A quiet chat whose reply stands on the left has no words of its own at the right. "5 done today" counts the quiet chats that ended today, also those that are over, on the page and in the closed line alike (`Feed.done`).
- A result opens as `Lead` says: `https://` in the browser; a file only if the chat itself showed it, opened if it is something to look at, else pointed out in Finder. What could run is never opened.

A chat that needs the user stands above those at work (`Chat.waits`), the one that waits the longest first: the white mark on the line of "now", in the place of the dot (`Design.Lines.mark`), and in place of the step what it wants (`wants`) or the command as it is (`command`). It stays there after "Later" and if only Claude can answer. Its line goes on as a pause from when it asked (`Chat.since`) up to the mark, and nothing in the row moves. At the right stands how long ago that was; after an answer the time at work counts from the answer (`Feed.acts` finds questions in the records, `Watch` notes when any other request was over). The top line counts them first ("2 need you"); when it gets full, first "at work" goes, then "gone by Sunday" (`Lines.top`). The answers are in the middle, not on this page. Once it is answered the time it waited stays a pause of its line (`Feed` cuts its rounds there; when it asked and went on comes from the records, or from `Watch` for a permission, which keeps every such wait, or the past of the line would change at the next answer), and what had to be allowed runs from then on.

Order: a line runs from its beginning to its dot; pauses and all that is older than half an hour are the same line, thinner (`Strand.Kind.pause`). Every line begins softly, wherever that is. A chat that ended before the fold has its ring left of it, the longer ago the further (`Lines.L.longest`), and at least `L.least` points of line. From the lowest ink of a chat, the baseline of its last words or its lowest thread, to the capitals of the next name it is equally far, within a point (`Rows.foot`, `Rows.gap`), when the page is laid out; while it is open no row moves. No thread goes lower than the letters of the last row. The words of a row end before what stands in it at the right (`Lines.wordsEnd`). The upright lines are equally far apart: `Lines.away` is a smooth curve through the four times. The second column has one place on the whole page. An agent that came back by itself keeps its name in the first column and has what it brought (`brought`) in the second, with "1m ago" as its time; both change in the same moment (one `Word.group`). Less than a minute is "now" (`Lines.age`). Cut words never end in one that points on, a number or a possessive (`Phrase.pointsOn`). The light runs only over what an agent does, never over the phases of a run and their counts (`Lines.atWork`).

Changes: nothing stands on anything else, for no picture (`app/tests/OverTests.swift` walks through every sixtieth of a second and asks). Other words in the same place go out up to where the difference begins, then the new ones come (`WordLayer.swap`, a soft edge of about three letters); of a count only the figures. What stays belongs to the new words from the first picture on and is never handed over. What gets another place goes out there and comes in here (`hop`). A figure waits until the words before it stand (`stands`), and as long as cut words lie where it would be. When chats change places (`Moves`), first goes what goes, then the others slide, then comes what is new; a chat that would pass another one hops as a whole. The top line changes at once, as a whole, so that it always says what the rows show. While the black moves, what stands at its edges comes out of the dark over 24 points (`Design.Panel.dusk`, one mask for the words and one for the lines, only then). The figures of a step ("1:57", "8 failed") end at one edge on the whole page; the one that came first stands at the edge (`Rows.seats`), and one without room stays away. At the same edge ends the bar that says how full a chat's memory is (`Lines.gauges`, 42 x 3 points); the figures of the chat's own step stand before it, and words end 16 points before it. Chats that wait or rest have it, too, dimmed like their line. As their times are longer ("14m ago"), the edge then lies further left on the whole page while such a row is there (`Lines.edge`): one place for all minutes and hours, more only for "yesterday" and dates. When it moves, all words change at once and the bars slide. A bar moves to its new value in 0.6 seconds, also back after a summary, and waits like a figure until the words have made room (`Panel.fill`).

Full means that the chat is summarized (`PageInput.Chat.whole`). Where that point or what the chat holds is not known, there is no bar and no room for one. The bar has a place of its own (`Feed.gauge`): pointing at it keeps the chat's name and says behind it "230k of 370k, then summarized", beside a long name at least "230k of 370k…"; a click opens the chat.

Runs: the name's row has only the name, the time and how many failed. If a phase at work has no row because the page is full, it counts all phases together ("10 of 32 done", `Lines.total`). Below it stand up to four rows (`Rows.Block`): one for each phase, those at work first if there are more, then those that wait; what goes first where the page has no room for all: a phase that waits or is over, then what runs without being an agent, then further rows for threads and a phase with agents at work, then rows of agents, whose rest is counted ("and 3 more"; `Rows.plan`); a run without phases says what its three newest do. The threads of a phase stand 3 points apart (`Design.Lines.threads`), those of the first one from one row under the chat's line on, as an agent stands there, those of a later one around the middle of its rows; one with more than fit there gets further whole rows, its words in their middle, up to eight rows for a run. Only what is drawn has a place; when one comes or leaves, the others close up in half a second (`Block.take`). Agents without room are only in the count. The threads of the first phase leave from the chat's line; the first one of a later phase comes down from there and is the highest (`Block.hasStem`), and all others of that phase leave from it, each at its own time; where its agent was back before, it goes on as a thin line up to the last of these. A phase that waits has words and no line: a thread that is back is gone. "7 of 16 done" needs `Phase.all`, which the core knows only after a run has ended; until then it says "7 done, 9 at work". Blocks keep their rows while the page is open; a run that begins then has one row, with all its phases counted together behind its name.

Beads: one for each step, except those that start agents or ask the user, that failed, that began where an agent leaves the line (the fork is their mark), or that saved a commit (that tints the line); in a run only for steps of 20 seconds or more and the present one. Longer steps and edits win where there is no room for two (`Beads.rank`). On a thread two closer than 4 points are one stretch, and a short one alone is round (`Beads.joined`). `hub-lab --page INPUT.json OUT.png|OUT.mp4` draws the page, its window the system's real glass over `--backdrop PNG` (`--material glass|blur|solid`, `--sight deep|middle|clear`, `--opens` for a film of opening and closing); `--cost SECONDS` measures it.

## Where it comes from

Read with Claude Code 2.1.358; all but `claude agents --json` is undocumented, so check after updates.

- `~/.claude/sessions/PID.json`: the list, `status`, `hostSessionId`. The `.key` files beside them are never opened.
- `~/.claude/jobs/ID/state.json` and `timeline.jsonl`: background chats, whether they wait for the user, their short lines.
- `~/.claude/projects/*/ID.jsonl`: the last 0.5 MB, more (up to 48 MB) only if the start of the turn is not in it; afterwards only what was added. Agents are counted from their start and end notes, and set right by Claude's own count at each turn end. In five real transcripts both agreed at 1,379 of 1,485 turn ends.
- `~/.claude/status/status.json`, `~/.claude/autopilot/`.
- `~/.claude.json` (in another login folder `.claude.json` in it): `oauthAccount`, who is signed in, and `cachedUsageUtilization`, the numbers Claude saw last, with their time and whose they are. The folder names in `~/Library/Application Support/Claude/claude-code-sessions/ACCOUNT/WORKSPACE/`: whose a chat of the app is. `plan-usage-history.json` there: the shares the app saw, with their time and workspace. The line `session-owner` at the top of a transcript: who began it.
- `~/.codex/sessions/*/*/*/rollout-*.jsonl`: `session_meta` with who began it, and the last `rate_limits`. Of `auth.json` only whether it is there and when it was written.

## Not known, or weak

- What a chat uses up after its account was signed out and another signed in: `account` is who began it.
- **The Claude app and `claude` have a login each** (one can be on another account than the other). For the app's account there is only what the app notes itself, see "Fresh numbers": five hours and week, no week of one model, no reset unless it was seen before. That file is nowhere documented; if it changes, the last numbers stay with their time. While the two differ, the numbers in `~/.claude.json` are not used, because both write that file and nobody saw yet what the app writes then.
- The app's history names a workspace, not a user. If a second member of a team workspace signs in to the app and has no chat on this Mac yet, their numbers would stand under the first.
- Two people of one ChatGPT workspace on one Mac: the program names only their address, the logs only a number. If somebody signed in since the last session there, the answer is thrown away until the next session.
- Money and balances (API keys, extra usage, credits) are not read: no tool here has one that is in use.
- The logs of readings are never shortened, about 20 KB a day at most; the last 512 KB are read.
- Permission prompts were seen live only in a few trials, for Bash and for a question, in the chat itself. That the hook names an agent by its `agent_id`, and what it says for the tool of a server, is from the documentation; the tests here use invented data.
- If the user says yes in the chat, the command runs for long, and the chat waits for something else before two looks saw it at work, the first request is shown as open until its command ends.
- Two equal calls of one chat that ask at once cannot be told apart. If the later one is answered first in the chat, the older request is closed instead of it.
- An idea with `#hold #rough` in this order, which nothing here writes, is `held`.
- Claude Code runs no PermissionRequest hook when a command in the sandbox wants to reach the network: then only "asks for permission" is known.
- What runs is known from the last 48 MB of a transcript at most. If Claude's own count is not in there, the chat is `unknown` until its next turn ends.
- `opens` and `Today` know a result only by its line. A turn of a timer that found something and does not write such a line stays quiet.
- Agents inside a workflow are not counted, only the workflow.
- Chats of the Claude app may write no agent count at the end of a turn, so in a very long one `running` can stay `null`.
- Whether `claude -p` runs write a session file is not known; if they do, they are left out by their `entrypoint`.
- A program that opened `queue.md` before a swap and writes to it only after that swap writes into the backup copy, and the list does not get it. What it has begun to write at the moment of the swap is waited for and merged, also if it emptied the file first.
- Two ideas with the same words are told apart by their order (`id` and `id-2`), so moving one past the other swaps their ids.
- `queue-journal.jsonl` is never shortened: a few hundred bytes a change. Only its end is read, so something missing that the user never decides about is no longer shown after about a thousand more changes.
- If the app does not run at the end of the ten minutes, it looks when it runs again: what somebody cleaned up meanwhile without a tick is then shown as missing.
- A session that takes an idea out and puts it in again more than 30 seconds later, within ten minutes after the user said something to it, makes a double.
- `today` can be up to ten seconds behind, and up to a minute while the page is closed; what a turn brought that just ended is there with the next `read`. The accounts are read once a minute and when a file of theirs changes.
- `whole` does not read `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, `autoCompactWindow` or whether automatic summaries are off. A changed window shows after the first real summary, one far smaller than before after the second; with summaries off, `whole` is a size at which nothing happens.
- `earlier` cannot tell a short trial in an ordinary folder that a program typed into a real terminal from a chat of the user: the log is the same. `hideNamesStarting` takes such ones out.
- Another title and text are other words for autopilot, too: the share of the week that an idea used before counts for the old ones, and a countdown for it begins anew.
- That the app may use the `claude` program's sign-in when it starts it was tried from a Terminal, not from an app.
