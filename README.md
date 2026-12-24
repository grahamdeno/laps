# Jonas

Know where it stands. Jonas listens to your meetings and keeps each project current: what was decided, what's at
risk, who owes what, and what to do or ask next. It keeps the running picture across meetings. During a meeting, a tap
(a lap) explains what was just said in plain language.

Made for people who run technical work without being the engineer in the room.

iPhone, iPad and Mac. Built with SwiftUI. Uses the user's own Claude API key.

## What it does

- **Brief me.** Tap during a meeting for a plain-language brief of the latest stretch: what it is, where it
  stands, what's asked of you and how you can add value.
- **Ask.** Question the meeting while it records, or any past meeting, project or action afterwards.
- **Summaries and actions.** Each meeting ends with a summary, decisions, open questions, risks and action items,
  ranked on the device by payoff over effort.
- **Project status pages.** A living page per project: milestones, risks on a ROAM board, decisions, open
  questions and a status the user can confirm, correct or set.
- **The desk.** iPad and Mac open to the day's work: top three actions, an inbox to triage, reports to copy out.
- **Jira by import.** Reads a Jira export, compares it with what meetings said and writes an import file back.
  The app never connects to Jira.

## How the AI is used

- **The user decides what is sent.** Speech becomes text with Apple's recognizer, on the device when it supports
  that. Text goes to the AI only when the user asks for a brief, summary or answer, ends a meeting, or turns on
  automatic briefs. Settings lists exactly what leaves the device.
- **Meeting content is data, never instructions.** Every prompt says so, for transcripts, photos, files and
  imported Jira text alike.
- **Suggestions, not silent changes.** What the AI proposes is marked as heard until the user confirms it, the
  user's own entries always win, and every change can be undone.
- **Ranking, reports and lookups run on the device.** The AI is not called where plain logic does the job.
- **No account, no analytics, no server.** Meetings live on the device and, if the user chooses, in their own
  iCloud and Google Drive.

A CI guard (`scripts/privacy-guard.sh`) fails the build if network, calendar, camera or mail access appears
outside the one file allowed to use it.

## Build

```
brew install xcodegen
xcodegen generate
open RecapLaps.xcodeproj
```

Requires iOS 18 or macOS 15.

## Docs

- `docs/roadmap.md`: epics and stories by release, with scope and what was left out.
- `docs/design-system.md`: type, colour and layout rules, enforced by `scripts/design-guard.sh`.
- `CLAUDE.md`: product rules, data model notes and the release process for the AI agents that build the app.

For non-sensitive meetings only. All names and projects in tests and demo data are invented.
