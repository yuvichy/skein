# The keyboard

The app never becomes the app in front. What a sheet may have of the keyboard, and only after two seconds without a key and without the microphone (Return of a line: often only under the pointer, see below):

| What stands there | Its keys |
| --- | --- |
| Something came (a line, or a reply that the pointer opened) | only Return, as a shortcut: held it takes all of it away. The keyboard stays with the app in front. After a click on it the sheet has the keyboard: arrows, Escape, Return, and letters for a reply |
| A question or a permission | arrows, Return, Escape, Space where answers are ticked; in its own field every key. Right goes from Deny to a reason |
| The hub, opened by the user | arrows, Return, Escape, Option with an arrow |

**What came never takes the keyboard.** Return alone is registered with macOS as a shortcut (`HotKeys.swift`). Apple's header `CarbonEvents.h` allows a shortcut without a modifier (`inHotKeyModifiers`: "On Mac OS X 10.3 or later, you may pass zero") and reports its press and its end (`kEventHotKeyPressed`, `kEventHotKeyReleased`). So every letter reaches the app in front, also without the right to post events. Return is given back by the first other key, a click elsewhere, a dictation, or a short Return, and this line does not catch it again before the pointer was on it. It is also given back while the screen is locked or asleep, and afterwards it takes two seconds without a key as always. So does the keyboard of a question that had it. The same holds while nobody is there (`messages.awayAfter`, two minutes without a touch), for a line, a question and a permission alike: the first touch after a pause is often a key, a password or a Return that wakes the screen, and none of these is taken. That the user is back counts as a key, so what waits or is shown again takes its keys after two seconds at the earliest. While Return is caught the keys are looked at every 50 ms: a Return that follows a letter faster than that is caught, too.

**A short Return over a line was meant for the app in front**: somebody wrote a message, thought for three seconds and sends it. If the app already has the right to post events (Accessibility), it puts that Return, press and end, into the app in front as soon as the key is let go and the shortcut is given back. It asks macOS without a prompt (`CGPreflightPostEventAccess`) and never asks the user.

**Without that right a short Return would be lost, so a line leaves it alone:** it catches Return only while the pointer is on the line, after the usual two seconds, and never because of the time alone. Whoever thinks about a message for a minute and then sends it writes into the app in front. After a click on the line the sheet has the keyboard anyway. It is on it after it moved over it; a line that only comes where it lies is not pointed at, for Return as for its ten seconds. When the pointer leaves, Return is given back. The right can come and go while the app runs. So it is asked again once a second while that matters (it takes 5 ms), and when a Return is handed on. Its log says at the start whether it has it. What is left: a short Return with the pointer on the line is lost once, and the next one goes through.

A short Return is not handed on either

- if another key went down before Return was let go, or while Return waited for a busy app: it would arrive after that key. The system counts the keys that go down (never which), and exactly one may have come since the line took Return,
- if another app came to the front in between, or the user clicked somewhere,
- if it was down for half a second or longer: that was meant for the line,
- if it waited for a quarter of a second or longer because the app was busy: it would come too late for what it was meant for,
- after a click on the line, as the sheet then has the keyboard because the user wanted it.

**When the app looks.** Not all the time, as each look costs something and most find nothing. It asks when the last key was, and looks again when the two seconds since that key are over. The microphone tells by itself when an app begins or ends to listen, and is asked once more right before a key is taken. While nobody is there nothing is asked but every ten seconds whether somebody came back; the first move of the pointer, click or scroll says so at once. Only a caught Return and a held key are looked at every 50 ms, because there the keys of somebody else are at stake.

**A question** has the keyboard itself. Every key that is not its own gives the keyboard back at once to the app that had it, and the sheet stays. The same sheet does not take it again until the pointer moves over it. The first of these other keys can be lost: macOS gives it to this app. If the app already has the right to post events (Accessibility), it hands the key on to the app in front. It asks macOS without a prompt and never asks the user for this right. Without it that one key is gone; the next ones arrive where they belong.

**What the user writes belongs to one chat or one request.** If that goes away meanwhile, the sheet stays and keeps the keyboard until no key has come for two seconds, says what happened and keeps the words. What comes in these two seconds does nothing, here and in the app in front.

**A hold** counts only if Return went down alone while exactly this answer stood there, and stayed down alone for half a second. That is asked of the keyboard itself every 50 ms, not taken from the events, because AppKit does not deliver the end of a key while Command is down. A modifier, another key, another answer or place, the loss of the keyboard, sleep, a locked screen or a quarter of a second without a look ends it. Letting go then acts once. A click counts only where the button also went down on the same answer, and on a line only where it went down on a line: not when the question under it went before the button came up.

**Nothing is sent unseen.** Until all of a command, or of a question that is longer than the screen has room for, was on the screen, Down moves it and nothing answers. If the chosen answer is out of sight, Return first shows it.
