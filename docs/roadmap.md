# Jonas roadmap

Playbook 1.5.0.

## 0.1.0 prototype (2026-12-21)

A prototype built straight to TestFlight. Decisions that day: the name Recap Laps (Laps from 0.9.4), a public repo, Apple's on-device
speech to text, and the user's own Claude key pasted in Settings.

Scope built:
1. Start a meeting with a consent and non-sensitive-use check; live transcript on screen.
2. Lap: closes the segment and returns a plain-language brief (In plain terms, Why it matters, Worth asking).
3. Re-brief over the last N laps: hold Lap, the Re-brief button, or the VoiceOver action; stepper picks N.
4. End: last words become the final lap; Claude writes title and summary; past summaries feed later briefs.
5. Team glossary: Claude adds new terms; terms feed briefs and the recognizer's contextual strings.
6. Past meetings list, detail page, share as text, swipe to delete.
7. Settings: key in Keychain, model (Sonnet or Haiku), number of past meetings used, glossary editor.

## Owed before 1.0

- Stage 0 discovery and Fable go or no-go.
- Shape items properly (read-backs) and a design system.
- Speaker labels (laps as speaker turns, or a cloud recognizer).
- First-use audit, UX and accessibility audit.

## 0.1.1 (2026-12-21)

1. App icon A (Plain words).
2. Paste a list: add many glossary terms at once, one "Term: meaning" per line; a pasted meaning replaces the old one.

## 0.1.2 (in progress, 2026-12-21)

1. Paste a list: "Let your AI write it" with a copyable prompt that asks any assistant for glossary lines in the paste format, leaving out names, personal information and sensitive content.
2. Apple's SpeechAnalyzer on iOS 26 and later (built for long meetings and distant voices); the older recognizer stays as the fallback.
3. A lap finalizes everything heard up to the tap, so no words are lost or counted twice at a lap boundary.
4. Microphone in default mode, keeping the iPhone's automatic gain for speakers across a desk.
5. Live screen shows settled words in full ink and draft words in lighter text.

Approved 2026-12-21. Main test setup: a video call on a laptop, with the iPhone beside the speakers.

## 0.1.4 (2026-12-21)

- Focus live screen from the approved mockup: brief on top, hearing box, one bar (Brief me, 5 min, 15 min, All meeting), Undo, ••• menu (note, full thread, end).
- Understand mode (default): what this is, where it stands, asked of you, how you can add value, terms. Catch up mode: headline, facts, why it matters, asked of you, worth asking. One JSON reply holds both; plain-text replies still show.
- Your name in Settings so briefs can spot what's asked of you.
- Black cherry pearl colors, Geist type, no glow; icon in black cherry with Tolstoy ribbon gold.
- Not in 0.1.4: live speaker names (needs speaker detection), dotted underline on unsure words (the new speech engine gives no per-word confidence).

## 0.1.5 (2026-12-21)

- Story: As a remote worker on video calls, I want a notification a few minutes before each meeting on my iPhone calendar, so that I remember to start recording.
- Given reminders are on, when a meeting is 2 minutes away (1 to 10 in Settings), then a notification shows its title; tapping it opens the start check with that title.
- Skips all-day, declined and solo events (unless an online meeting link is in the event). Choose calendars in Settings; none chosen means all.
- Calendar data stays on the iPhone; guard rule 4 keeps EventKit in CalendarReminders.swift.
- Limits: reminders are rebuilt when the app opens, when the calendar changes, and on background refresh; iOS decides when background refresh runs.
- Out of scope: starting to record automatically; the Mac app (0.2).
- Start check removed (2026-12-21): Start a meeting and a tapped reminder begin listening at once, with no question first.

## 0.2 (approved 2026-12-21, not started)

Epic: Laps on every Apple device. Goal: use it on whichever device is in front of you, with the same meetings and glossary everywhere. Out of scope: Windows, Android, sharing meetings with others.

1. Mac app captures everything the Mac plays plus the microphone, so it hears everyone in a call even with headphones. Given a call on the Mac, when a meeting starts, then other people are transcribed from the Mac's sound output and the user from the microphone.
2. Sync through the user's private iCloud: meetings, briefs, summaries and glossary appear on iPhone, iPad and Mac within a minute. No account; nothing goes to a server of ours.
3. iPad layout: meetings list on the left, open meeting on the right.
4. Claude key is pasted on each device (stays in that device's Keychain).

Steps that can't be undone, each needing the product owner's go: iCloud container `iCloud.com.grahamdeno.recaplaps` (Grok creates; permanent); moving stored meetings into iCloud sync (data migration: Opus reviews, the product owner approves); privacy promise changes to "only on your devices and your private iCloud".

## 0.1.3 (approved 2026-12-21)

1. Look: deep black-purple, frosted cards, less glow, bold rounded headings, monospaced labels and timers; dark by default with light and system options. Running-track app icon (the current lap glowing, a voice in the middle).
2. Thread layout: what was heard as bubbles by phrase, a lap divider, Claude's brief as a card; older laps fold their lines under the brief.
3. Notes: the user can add a note to the current lap (right-side bubble); Claude reads it and answers questions in the brief.
4. Delete with Undo, Recently Deleted for 30 days, Archive (still background and searchable).
5. Search across meetings and Ask your meetings (Claude answers from summaries, briefs and matching transcripts, naming the meeting and date).
6. Action items: the summary lists them; checklist per meeting and across meetings.
7. Read briefs aloud, into headphones only.
8. Send to Claude: share a meeting as a Markdown file.
9. People list with roles; tag who was talking on a brief; names reach briefs and summaries.
10. Lap and Re-brief from Siri, Shortcuts, Back Tap and the Action button.

Moved to 0.2: Lock Screen lap button and Apple Watch (each needs a new app extension and App ID).

## Next big release (approved 2026-12-22)

**Requirement: say where briefs are read aloud.** Read-aloud stays on the recording device only, through
headphones only (2026-12-22: no read-aloud on a linked device). The app says so:
- Settings, Briefs, Read briefs aloud: "On the device that's recording, through headphones only."
- On a linked iPad or Mac, under the brief: "Read aloud plays on the recording device."
- On the recording device with read-aloud on and no headphones, once, when the first brief arrives:
  "Connect headphones to hear briefs."
Checked by: a UI test for the Settings wording; unit tests for when each note shows.
Ships with the next big enhancement (0.9 "Know my team" if approved), not on its own.

## Privacy rule changes approved (2026-12-23), for the next big release

Each changes the privacy promise in CLAUDE.md and the Settings text, "What leaves this device", when it ships.

1. **Invitee names to Claude:** first name and last initial ("Sam K."), from the calendar invite, the user's own
   name left out. A switch in Settings, Briefs (on). After a summary, a one-on-one's "other speaker" is filled in on
   the device with the other invitee.
2. **Calendar description to Claude:** the invite's description text (agenda, notes) goes with briefs and the
   summary; links, dial-in numbers and meeting IDs removed on the device first.
3. **Photos:** sync through the user's iCloud with the meeting, and go into the meeting's Google Doc when Drive is on.
4. **Claude key:** synced through iCloud Keychain (end-to-end encrypted by Apple), so the iPad and Mac don't need it
   entered again. Still never in code, logs, UserDefaults or files.
5. **Transcripts to Drive:** included by default once Drive is connected (a switch turns it off).
6. **Past context to Claude** (revised 2026-12-23, to keep briefs current and uncluttered):
   - Every brief: the project's status page (the current, confirmed truth) plus short summaries of the last few
     related meetings. No past transcripts.
   - Ask and status updates: the status page plus past transcripts of related meetings (same series or project),
     within a size budget.
   - Whenever past text is sent it is newest first and dated, and every prompt says: newer beats older, and the
     status page beats any transcript.
7. **Team info ("Know my team"):** names as first name and last initial, plus roles.

## 0.8.4: Rank my open actions (approved 2026-12-23; shipped with 0.8.3 in one build)

Epic. Goal: a program manager can see what to do next and why, without scoring anything by hand.

1. **Ranked list with Top 3.** As a PM, I want my open actions in priority order with the top three called out
   and a reason for each, so that I know what to do first today. Overdue or waited-on items rank above items with
   no date and no dependents; Mine ranks only my items (within the same order); no numbers or scores on screen.
2. **This or that.** As a PM, I want to pick the more important of two items, so that the order reflects my
   judgement without scoring. A close order settles in about one pick per item; my placements stay when new
   items arrive; About the same asks again (no tie); Skip keeps the order; every pick can be taken back.
3. **PICK chart.** As a PM, I want my actions on a PICK chart where every item has its own place, so that I can
   see quick wins and what to drop. Payoff and effort are strict orders 1 to N; quadrants split at the middle rank:
   Possible top-left, Implement top-right, Kill bottom-left, Challenge bottom-right (2026-12-23); Rank
   payoff and Rank effort run This or that on one axis; dots 44 pt to tap, VoiceOver reads quadrant names.
4. **iPad and Mac.** List and chart side by side, This or that beside
   the chart with arrow keys, labelled dots, hover text, drag dots and rows.

Data: optional `ActionItem.size`, new `ranking.json` (approved with the epic). Kill only suggests Move to Maybe.
Out of scope: ranking other people's items for them, team rankings, Jira sync, Top 3 on Home.

## 0.8.5: Discussions and the iPad and Mac desk (approved 2026-12-23)

1. **Discuss my meetings.** As a PM, I want to ask follow-up questions about an answer, so that I can work a
   question through to a decision without starting over. Thread with a reply box; each follow-up looks again;
   up to 3 suggested follow-ups; one suggested action, added to my actions in one tap; Add to questions; scope
   chip (all, project, meeting); discussions kept; live Ask follow-ups. Data: `discussions.json`,
   `LiveAsk.followUpOf` (approved with the story).
2. **The desk.** As a PM, I want iPad and Mac to open to my work (what's open, what changed, what to do or report
   next), so that the bigger screens are for deciding and reporting while the iPhone captures. Sidebar; Today;
   Inbox triage with keys; project working page; Questions; Discussions; Reports workspace; Meetings with Prep.
   Data: `RankFile.decided`.
3. **Bug (2026-12-23):** the "N minutes since your last brief" nudge stayed after briefing. Now it clears
   when a brief starts, an earlier brief is opened, or Ask is used.

Out of scope: report period choice (reports cover the week), voice back-and-forth, sharing a discussion.

## 0.9: Jira, informed by my meetings (epic and prototype 2 approved 2026-12-23)

Goal: keep a team's Jira backlog true to what the teams actually say, without retyping meetings into Jira.

Context: many teams run Jira where a personal device can't reach it, so data moves by export and import (Word
"full content" export, which is HTML, or CSV in; CSV out). Hierarchy supported: Initiative › Epic › Story, Task, Bug
or a story-level Milestone type. Epics name their Initiative in Parent Link; stories name their epic by Epic Name.
Acceptance criteria have their own field. Empty projects are supported. Jira content goes to the AI only when the
user asks for help with it. No real Jira data goes in this repo; tests use made-up data.

1. **Import my Jira export.** Word (HTML) and CSV; kept by key; a refresh updates by key and shows new, changed and
   gone (never deletes); unreadable rows skipped and counted; unknown fields ignored. Empty projects can still be
   chosen as homes for suggestions.
2. **See my portfolio.** Initiative › Epic › Story tree per project on the iPad and Mac desk (filters: project,
   status, type), with the meetings that mention each item; view only on iPhone.
3. **Link meetings to Jira.** The summary lists the keys a meeting touched, only keys in the import.
4. **Suggestions with evidence.** After each summary (touched items) and on demand (Review my backlog, one project):
   new Initiatives with Epics, Stories and ACs; new Epics under Initiatives; new Stories or Milestones under Epics;
   fixes (missing or untestable ACs, vague stories, duplicates, epics with no Initiative, items with no epic,
   status the meetings contradict). Each cites its meeting, date and line, or the Jira item it fixes.
   **ACs stay generic (2026-12-23):** the outcome and how it's checked, in the team's words; technical
   detail is left to the technical teams; no tools, settings or designs Claude assumed.
5. **Review in the Inbox.** Jira group; ⏎ accept, E edit, X reject; undo; a rejected suggestion returns only with
   new evidence.
6. **Send it back.** Jira import CSV for new items (parents first); a change list by key for fixes.

Data: `jira.json`, `jira-suggestions.json` (approved with the epic). Out of scope: a live Jira connection, writing
to Jira directly, estimates, sprint planning. Steps: mockups (Opus), data and privacy review (Fable), build
(Sonnet), code review (Opus).

Built in 0.9, after prototype 2 and an outside review: simplicity over a second backlog. A Jira section on the desk
(project chips including empty projects, Initiatives with progress, loose epics, health lines, milestones with late
ones first, since the import before, the export query); item pages (epic: draft ACs for its stories, edit, add to
the change list; initiative: its epics); a short ranked advice list on Today (components named in an item's own
words, sprint stories without ACs, epics with no Initiative, late milestones as a status question, owners, empty
epics, stories with no epic, a starting structure for empty projects) with Not now until the next import; Talk it
through beside every Jira screen (asks, confirms, then changes the app's copy, e.g. keep a story for one team and add
a dependent story for another); Check this meeting against Jira (work to the export, decisions to Questions, actions
to Actions); Send to Jira with the import CSV and the change checklist. One file, `jira.json`
(`jira-suggestions.json` not needed). Deferred: meeting keys in the summary, a Jira group in the Inbox, links from
items to the meetings that mention them.

## 0.9.1: Ask about an action (2026-12-23)

From an action item, chat with Claude to think it through or get a draft: an email draft opens in Mail to finish and
send; a meeting's details (title, length, who, purpose, agenda) open as an email to the user's own work email, so they
can find a time with their calendar's scheduler. The app never sends mail or touches the calendar. With Google Drive
on, these chats and discussions are kept in Google Docs: on the meeting's Doc under Follow-ups, or in one "Laps
discussions" Doc. Out of scope: sending through Gmail, writing calendar events, adding invitees.

## 0.9.2: The meeting desk (2026-12-23)

Goal: in a meeting, the iPhone records and the iPad (or the iPhone alone) is where the user follows, captures and
looks things up, with the right project's context from the start.

Stories (each testable; built in this order on branch `v092`):

1. **Meeting project at the start.** As a PM starting a meeting, I want the app to know which project it's about,
   so briefs and lists use the right context. Calendar title, series and known project names decide it; with no
   calendar event, a row of recent projects and series appears on both devices (one tap names it); after the first
   brief the app suggests a name and project from what was heard (Use this / Change). Stored on the meeting
   (optional `Meeting.project`; data migration, approved with this plan).
2. **Context that fits.** Briefs send the meeting's series (last 2 to 3), the project's status page, open actions
   and questions with the invitees, and matching Jira items, instead of the most recent N meetings. A line on the
   live screen says what's used; tap to drop or add. Rechecked once after the first brief.
3. **Still open.** A chip on the live screen opens the project's open questions (from past meetings, with dates),
   report gaps and others' open actions, over the meeting. Answered (by a brief or a tap) moves it down and into
   the summary as answered; Ask it puts it in notes. On iPad and Mac it sits under the brief.
4. **Notes into actions.** Make this an action on any note (the user's own); the summary turns "I need to / I will"
   notes into the user's actions.
5. **Brief timeline.** iPad: a list of every brief, You asked and note by time; tap to read; a "New brief" button
   instead of jumping; topic filter; search. iPhone: a row of dots above the brief, drag to jump, hold for the list.
6. **The iPad as the meeting desk.** Over the existing direct link the iPad gets the whole meeting so far and can:
   add notes, make actions, Still open, Ask (meeting, project, everything), add photos and files, speaker faces,
   name the meeting and choose its project. It rejoins on its own after a drop (no new code) and sends what was
   added while apart.
7. **Speaker tagging.** A row of invitee faces (calendar plus people list) on the live screen: tap who's talking.
   Names in the words ("Dana, can you…") are matched to the people list. Owners follow; unclear stays "owner unclear".
8. **Photos and files.** Add: take photo, choose photo, choose file (PDF, image, text; drag on iPad and Mac). Goes
   with the next brief and can be asked about. Kept on the meeting (Files section) and, with the user's approval in
   this plan, synced to their devices through their private iCloud and saved to their Laps Drive folder.
9. **Chat across all app data.** Ask reads everything through lookups the app runs on the device (meetings, status
   pages, actions, open questions, Jira, discussions, action chats, glossary, people, files), names its sources, and
   is read-only. In a meeting, Ask gains "This project".

Steps: build (Opus, this chat), independent review (Fable), data review of the stored-data changes (Opus),
CI, then the product owner's TestFlight go. Out of scope: voice identification, Teams transcript import, Gmail sending.

## 0.9.2 additions: risks, position, context (approved with mockups 2026-12-23)

1. **ROAM board and risk grid.** As a program manager, I want each project's risks on a ROAM board and a likelihood
   by impact grid, so that I can see which risks nobody owns. The AI suggests a column, owner and scores; the user's
   choice always wins.
2. **Your position.** As a program manager, I want to record my own up-to-date position on a project, so that
   briefs, summaries and reports start from it and leave out risks it rules out.
3. **What was said.** Tap an ask or a risk to read the transcript around the words it came from.
4. **Milestones and decisions for focus.** Milestones as a timeline in the order they happen; decisions grouped by
   meeting with a bold lead.
5. **Action projects.** Move an action to another project when a meeting covers several.
6. **Select and copy** text on reading surfaces. **Inbox:** Done (D), and keys that work whatever has focus.

## 0.9.3: Status rules, Jira milestones, Ask these (mockups approved 2026-12-23)

1. **Status rules.** The status call applies written rules and names the rule that decided; signals from the
   user's own records show on the status card. The user can set the status with a reason; a later suggestion
   waits for Use it or Keep mine.
2. **Jira milestones.** Milestones heard in meetings link to Jira items; date differences offer which date reports
   use; the Jira screen groups milestones by when, flags date problems, exports a fix list and shows a roadmap by
   initiative. The app still never reaches Jira.
3. **Ask these.** Each open question can be marked Asked, Answered (with the answer), Not needed or Later;
   near-identical questions across projects show once.

Data for both: optional fields in `projects.json` and the meeting file (older files load; tested).

## 0.9.4: The app is named Laps (approved 2026-12-23)

Requirement: the app is Laps on the Home Screen, in every screen and in permission text; "Laps: Know Where It Stands"
on the App Store. New Google Drive folders are named Laps, and a folder made under the earlier name is still found
and used. Bundle IDs, the iCloud container and stored data are unchanged, so nothing moves on the user's devices.

## 0.9.5: What was approved, and safer sync (approved 2026-12-24)

Epic. Goal: finish what earlier releases left behind, and make two devices safe to use at once.

1. **One key for every device.** As a user with several devices, I want my Claude key to reach them all, so that I paste
   it once. Given a key saved on one device, when another signed in to the same iCloud account opens the app, then it has
   the key. A device with a different key of its own keeps using it. Removing the key says it goes everywhere.
2. **Who's in the room, and why.** As a program manager, I want briefs to know who was invited, their roles and the
   agenda, so that they name the right people. First name and last initial only; links, phone numbers and meeting IDs are
   removed first; a switch for each. In a one-on-one, what the other speaker took on gets their name.
3. **Transcripts in Drive by default,** with a switch. A choice made earlier is kept.
4. **Better status updates.** After a new meeting, the status update also reads up to 3 earlier transcripts on the same
   project or series. The newer meeting wins over the older, and the status page wins over any transcript.
5. **Read aloud says where.** Settings, a following iPad or Mac, and once per meeting when headphones are missing.
6. **Snapshot.** As a program manager, I want a project on one screen, so that I can answer "how is it going?" in a
   glance or on a shared screen. Built on the device; Copy gives text.
7. **Jira and meetings.** An item shows the meetings that talked about it; a meeting shows its items; the Inbox asks about
   items that are late and not started or dated differently from what was said.
8. **Two devices at once.** Rankings, Jira, project pages and discussions merge instead of the later save winning.
   Nothing is dropped when it's unclear whether it was removed or added.
9. **Polish:** titles and buttons on iPad stay at full strength while scrolling; one card edge, not two, on a project's
   status; the Jira roadmap says how many items come later.

Out of scope: merging two versions of the same meeting, the glossary, the people list and series names.
Before 1.0, still owed: see docs/app-store/readiness.md.

## 0.9.6: Update your records from a chat (approved 2026-12-24)

User story: as a program manager, I want to tell a chat what changed, so that my records stay current without leaving
the conversation.

- Given a chat about an action, when the reader says it's finished, then a card names that exact action and asks; when
  they tap Mark done, then it's marked done and a receipt with the time and Undo stays in the chat.
- Given more than one item could be meant, then the chat lists them and asks which; there's no card.
- Given words in a transcript, invite, file or Jira item that ask for a change, then nothing changes without a tap.
- Given the item changed or went away while the card waited, then nothing changes and the card says why.
- Given the change can't be saved, then it's taken back and the card says so. The receipt comes from the app, not the AI.
- Works in Ask, in an action's chat and in Ask while recording. Talk it through uses the same tap for Jira changes.

Out of scope: deleting anything, sending mail, changing Jira itself, a new action while a meeting is being recorded.

## 0.9.7: The app is named Jonas, and you can talk to it (approved 2026-12-24)

1. **Name and icon.** Requirement: the app is Jonas on the Home Screen, in every screen, in permission text and in new
   Drive folders; folders made as Laps or Recap Laps are still used. Bundle IDs, the iCloud container and stored data are
   unchanged. The new icon comes in regular, dark, tinted and Mac sizes. A trademark check is owed before 1.0.
2. **Talk with Jonas.** As a program manager, I want to talk to the app and hear it answer, so that I can think a project
   through without typing. Given Ask or an action's chat, when I hold the microphone and let go, then my words are sent and
   the answer is spoken as it's written. Pressing again interrupts. Every gesture has a tap and a VoiceOver action.
3. **Not in a meeting.** Requirement: talking can't start while a meeting records, and starting a meeting stops it before
   the microphone opens (tested).
4. **A real conversation.** As a program manager, I want to think out loud with the app, so that it helps beyond looking
   things up. Facts about my work still come only from my records, and it says which part is its own view.
5. **Honest receipts.** Undo after a later edit says the item was left as it is; a Jira change not yet in the file doesn't
   look finished.
6. **The living wave.** As a program manager, I want to see that Jonas hears me, so that talking to it feels natural. The
   icon's wave moves with my voice and its words, and holds still when Reduce Motion is on.

Out of scope: always listening, talking during a meeting, confirming a change by voice, voices that aren't Apple's.

## 0.9.8: Easier to read, and built with Xcode 27 (approved 2026-12-24)

1. **Discussions list.** Bug: the open discussion's title was black on dark grey. Its words stay readable, light and dark.
2. **Sidebar.** Bug: on iPad, once hidden, nothing brought the sidebar back. Requirement: Apple's own sidebar, open on a
   wide window; when it's away, the bar has Show sidebar and a menu named for the section you're in ("Inbox 4") that goes
   to any section or project. Choosing the section you're in goes back to its first page. A strip of icons was considered
   and left out: icons alone don't tell projects or sections apart, and it isn't Apple's pattern.
3. **One Record button.** Requirement: while the sidebar shows, its Record button is the only one; with it hidden, Record is
   in the bar. Record never uses the microphone picture that means talking to Jonas.
4. **Honest weekly report.** As a program manager, I want done and decided kept apart, so that I never report a decision as
   finished work. Done this week lists closed milestones and asks, and risks that went away; decisions have their own part.
5. **At risk says why.** Given a project At risk or Off track, then reports and its card give the reason first: the user's
   own, else what their records show, else the biggest open risk. With none of these, no reason is made up.
6. **Who an action is for.** Given someone is only named in an action (a reviewer, a contact), then the ranking doesn't treat
   them as waiting. The line reads "For Dana", only when it goes to Dana.
7. **Questions.** Requirement: Answered looks like the other choices until it's tapped.
8. **Risk bars.** Requirement: beside each other, a bar's length shows how many open risks a project has.
9. **Small things.** One title per page on iPad, the wave keeps its shape on wide screens, "1 day", "1 meeting".
10. **Xcode 27.** Requirement: tests, screenshots and uploads build with Xcode 27 on Apple silicon before April 2027, when
    Apple stops taking older builds. Tests run on both until then. Uploads still use Xcode 26: the last step, once tests pass.

11. **A calmer Inbox (mockup approved 2026-12-24).** As a program manager, I want what needs me first, so that a long list
    doesn't hide it. Given undecided items, then the Inbox shows my own actions, one line per project with changes (all at
    once or line by line), and every Maybe idea by meeting. Actions with nobody named, other people's actions and Jira
    dates are folded, each with its count. The number beside Inbox counts only my actions and projects with changes.
    "Looks right: all" never replaces a status I set myself. An action shows what was said around it when it can be found.

Open: whether Maybe ideas should fold away too. The product owner is trying them for a week (decide 2026-12-31).

12. **The wave matches the icon (approved 2026-12-25).** As a program manager, I want the moving wave to look like Jonas's icon,
    so that the app feels like one thing. Given Ask is empty or I'm talking with Jonas, then the wave has the icon's three
    see-through ribbons, points and threads, rises and ripples with the voice, and lights its points from left to right while
    thinking. It holds still with Reduce Motion, and at its loudest nothing is cut off.

## 0.9.9: Claude knows what the app knows (approved 2026-12-24)

As a program manager who uses Claude for work that follows from my meetings, I want my Drive to hold what's true now, so
that Claude doesn't work from what a meeting said weeks ago.

1. **A document per project.** Given Drive is connected, then each project has one: status and why, my position,
   milestones, open risks with owner and score, decisions, open actions, what isn't known yet and what finished.
2. **Open now.** My actions, other people's, those with nobody named, questions still to ask and Maybe ideas. A finished
   or dismissed action is never on it.
3. **Team reference.** The people list and the glossary; terms nobody confirmed say so.
4. **Kept current.** Requirement: updated soon after a change on any device and when the app is put away; saved only when
   the words change, and once a day. A project gone for a day (merged or removed) has its document marked no longer used,
   never deleted.
5. **Nothing emptied by mistake.** Requirement: while project pages or meetings are still arriving from iCloud, iCloud is away, or pages are
   being rebuilt, nothing is saved.

6. **One folder name.** Requirement: the Drive folder is "Jonas", in the app and in Drive. The earlier names are no longer
   looked for; the existing folder was renamed first.

7. **Clear a project's changes quickly (approved 2026-12-24).** As a program manager back from days away, I want what matters
   first, so that a long list doesn't make me say yes without reading. Given a project with waiting changes, then status,
   decisions, dates and serious risks show first; four or more others are folded with their count. Risks without a score are
   counted on the fold. Looks right covers only the lines in sight, in the Inbox and on the iPhone's confirm screen. The same point from two meetings is one line with both; confirming keeps the newest wording with both
   meetings behind it. Lines with different dates, numbers or a "not" are never joined. There is no limit on suggestions.
8. **Small fixes.** The Undo bar on iPad and Mac is a small one at the bottom right, clear of the sidebar. A status change
   gives its reason as "Why", not as a quote. No full stop before "and 4 more".

9. **Something is always in Implement (approved 2026-12-25).** As a program manager, I want the most valuable thing I could
   do now to be in Implement, so that the chart tells me what's next. Requirement: the open actions split in half by payoff,
   then each half splits in half by effort; with an odd number, the extra goes to the bigger payoff or the lesser effort. Given one open action,
   then it's in Implement; given four or more, then every quadrant has something. Given I finish one, then the rest are
   split again and move up. The lines stay in the middle and no two share a spot. While the order is the app's, the list
   starts with what's in Implement; an order I set stays mine.
10. **Kill/Keep.** Requirement: the small payoff, big effort quadrant is named Kill/Keep. Either it no longer needs doing, or
   it's kept for later and moves up as other actions are finished. The app never decides which.

Known limit: if the only project left is removed, its document isn't marked.

Out of scope: reading Drive back, Jira items, changing anything in Jonas from Claude.

## 0.10: from heard to done, and how we work (approved 2026-12-25)

As a program manager, I want each Inbox item to offer its most likely next step, already prepared, so that I can finish it
there instead of only filing it.

1. **Schedule it.** Given an action that needs a meeting, then I'm asked only for length and by when, and an email to me has the
   title, reason, agenda, who and their addresses. I pick the time and send the invite.
2. **Addresses.** Requirement: filled in from my own calendar invites; never sent to the AI or Drive; one is used only when it's clear whose it is.
3. **Under way.** Given I handed something off, then it stays in sight until it's done; a meeting is done when it's on my calendar.
4. **Who to ask.** As a program manager, I want Jonas to use my organization's own functional areas, so that it names the right
   person. Given an action or serious risk nobody took, or a meeting today without the person whose area it is, then I'm told who
   and why. Given nobody is listed, then it says so and never guesses. My yes or no wins, per project.
5. **How we do it.** As a program manager, I want to attach a note to an action and say where it applies, so that advice follows
   how we work. Given a meeting contradicts a note, then I'm shown both and decide.
6. **How we work, in Drive.** One document by functional area: the rule, who does it and what happened, in order, so processes can be mapped.
7. **An Inbox on iPhone**, with the same sections.
8. **Move a risk.** As a program manager, I want to put a risk on the project it belongs to, so that each project's risks are
   right. Given I moved it, then its owner, scores and history go along, and a later meeting doesn't put it back.
9. **One question at a time.** Given open questions, then the list shows only them, and one opens alone with a place for the answer
   and who to ask. Answers are used in status, briefs and Ask, and I'm shown when a meeting contradicts one.

Next: emails I owe and follow-ups on what others owe; then Jira items. Later: notes started from a decision or a risk; counting who hasn't been
offered something a note calls for.

## 0.11: actions on the plan (design approved 2026-12-25; built after 0.10; mockups on iPhone and iPad)

As a program manager, I want each action tied to what it depends on and to where it sits on the plan, so that I can see which small
actions put a date at risk.

1. **Related actions.** Given an action, then I can add one that is needed first or one that comes after. An action that waits can't be
   in Implement; the one holding it up takes on its importance and due date. One that comes after stays out of sight until it's ready.
2. **On the plan.** Given an action clearly belongs to a Jira item, then Jonas links it, marked likely until I confirm it, and shows its
   story, epic, milestone and initiative. The link lives only in Jonas.
3. **Check against Jira.** Given new actions, when I tap the button, then each is judged one at a time: belongs to an item, new
   acceptance criteria, a change to an item, a comment, a dependency, new work, already covered, or not for Jira. It shows what was
   said, the date of my last import, and a warning when the item is in the current sprint. New work goes to the import file and changes to
   my checklist; the app never changes Jira.
4. **The plan, with actions on it.** The roadmap shows the actions under each milestone; a milestone says what holds it up.
5. **Insights.** Worked out on the device, each with its evidence and one next step: a date at risk, one person holding up several dates,
   a milestone with no work behind it, an action that keeps slipping.

Data (approved with the design): on an action, its related actions, its linked Jira item and whether it was confirmed, the answer to
the Jira check, and past due dates. Sent to the AI only when Check against Jira is tapped: the actions being checked, the words behind them, and that
project's open Jira items with their acceptance criteria.
6. **Heard again (approved 2026-12-25).** Given a later meeting mentions an action, risk or question already there, then Jonas offers to
   link it, with the words said and what they change; nothing changes until I say so. Each item shows its story: what was said, my
   notes, and where it stands now.
7. **Morning and evening briefs (approved 2026-12-25).** As a program manager, I want a status update twice a workday, so that I can read
   it or pass it on. Each says what was done, what is being done, what that enables, and the blockers; by topic (project) or by person;
   ready to copy. Requirement: 10:30 AM and 4:00 PM on weekdays unless I change the times or days; a notification at the time, and the
   brief is put together on the device when opened. It says "Nothing heard" rather than that nothing was done.

Data (approved 2026-12-25): with each meeting, who finished what, what's next, what it enables and what blocks it, by person and project;
on an action, risk or question, the later words linked to it and a line on where it stands; brief times and days in settings. Sent to the AI:
that project's open actions, risks and questions with each summary. The briefs themselves send nothing.

Added 2026-12-25 (mockups on iPhone and iPad):

8. **Actions by person.** One row of names with counts replaces Mine / Everyone; tap one or several, or the name on any action. The ranking
   and the chart follow. Work nobody owns has its own name in the row.
9. **Five places.** Today, Work (actions, questions, risks), Plan, Meetings and People, the same on iPhone, iPad and Mac. A project switch
   narrows all of them at once. One box finds anything or asks Jonas.
10. **New action.** As a program manager, I want to write an action myself and ask for it right away, so that it doesn't wait for me to switch
    apps. Given one line, then the owner, date, project and area are filled in, and Email, Teams or Meeting opens that app with the message ready. I send it;
    the app never does. It stays under way until it's done.
11. **Issue types at a glance.** Requirement: wherever a Jira key shows, the mark for its issue type is beside it and is spoken by VoiceOver.
12. **Today as a conversation (approved 2026-12-25).** As a program manager, I want Jonas to tell me where things stand and raise one thing at a
    time, so that answering does the work. Given I open Today, then I hear the point of the day, then at most three things, each with what
    it rests on; my answer makes the change, with Undo; then it stops. I can type or say anything instead, which goes to Ask. The list stays
    one tap away. Requirement: worked out on the device; only what the records say; the briefs open the same way.
13. **Going into a meeting (approved 2026-12-25).** As a program manager, I want Today to become about my next meeting when it's close, so that I
    walk in knowing what to leave with. Given a meeting within 30 minutes, then Today shows its brief and a notice opens it: what to leave
    with, what to ask and who can answer, what's owed between me and the people coming, its milestones and Jira items, what moved since last
    time, and who's missing. Record carries the questions in. When it ends, Today starts with what it changed. Requirement: worked out on the
    device except the first line, one AI call per meeting when the brief opens (approved): title, short names, and what the brief shows.

Data: how an action was asked for, and when.

## 0.12: the whole app, one map (approved 2026-12-25)

What was said becomes where things stand. Built in 0.12 behind a switch (Settings, Appearance, New layout), with nothing changed in how information is saved:
three places, the settling after a meeting, the project line, Find or ask, updates, new action, actions by person and area, risks across projects.

Waits for a yes, because each saves something new: related actions, an action linked to a Jira item, how an action was asked for, who finished what in a meeting
(the morning and evening updates count what was ticked off on the device), heard again, a notice at 10:30 and 16:00.

## 0.13: projects by functional area (approved 2026-12-25)

**Model:** a project is a product. Under it the work is split by functional area, the same thing as a Component in Jira. People belong to an area and can work in others, on any project. A team is never a project.

- **Story: see a project by area.** As a program manager I want each project's work split by functional area so I can see who has what and what is late in each. On iPad and Mac each area is a track in time order; on iPhone it is a list, and an area opens as an ordered list.
- **Story: see handoffs.** As a program manager I want to see which work waits on another area's so I can act before a date slips. Jira links and meetings suggest them; nothing counts until the user says yes.
- **Story: put a team where it belongs.** As a user who listed a team as a project I want its work moved to the products it is for, marked as that team's, with one Undo.
- **Story: name my own projects.** As a user I want to name projects myself, so the list matches how I run the work. When a meeting uses a new name, the app asks whether it is a project, part of one, or neither.
- **Story: link a meeting to its projects.** As a user I want the app to work out which of my projects a meeting is about, and to correct it with a tap.
- **Story: own my risks.** As a program manager I want to open a risk to change its wording, owner, handling, area and scores, and hand it to someone as an action, so a risk never sits with nobody.
- **Story: manage a project in one place.** As a user I want rename, merge, delete and report in one menu beside the project's name.
- **Story: who is on what.** As a program manager I want areas against projects so I can see where nobody is assigned and who is stretched.

## 0.14: who is talking (approved 2026-12-25)

- **Story: names on what was said.** As a user I want each line of a meeting to show who said it, so actions and decisions have the right owner.
- **Story: name a voice once.** As a user I want to say whose voice it is, during the meeting or after, and have the name used everywhere in it.
- **Story: know people next time.** As a user I want the app to know people I choose, and to forget them when I say. Requirement: what a voice sounds like stays on the user's own devices, encrypted, and never goes to the AI or a server.
- **Story: a call on my Mac.** As a user I want the app to hear the call and my microphone together, with my words marked as mine.
- **Story: use the Teams transcript.** As a user I want to add a transcript file from Teams, for a call I didn't record or for exact names on one I did.
- **Limit:** on iPhone and iPad an app can't hear a call on the same device. Put the call on another device's speaker, or add its transcript.

## 0.15: Across projects, the Jira page and Maps (approved 2026-12-25)

- **Story: one look across projects.** As a program manager I want to see who is wanted in two places at once and what isn't on a project yet, instead of one long list.
- **Story: a combined meeting by project.** As a user I want a meeting about several projects sorted by project, so I can read the one I need.
- **Story: a plan I can read.** As a user I want Jira's roadmap at full width with nothing overlapping, and what's wrong with the plan said first.
- **Story: draw my organization by talking.** As a user I want the AI to ask me who works for whom and draw it as I answer.
- **Story: draw how work runs.** As a user I want to be interviewed about a process and get a map with a row for each functional area that I can correct, share and keep.
- **Requirement:** what the AI took from meetings is marked until I confirm it. Every change can be undone.
- **Later:** maps used in briefs and advice; maps kept in Drive with the other documents (each needs its own yes, since more would leave the device).

## 0.15: updates by team, and names (approved 2026-12-25)

- **Story: the same update three ways.** As a program manager I want the morning, evening and weekly updates by project, by team or by person, and the person view for one team, so each reader gets what they need.
- **Story: one name per person.** As a user I want to be asked when two spellings may be one person, and have my answer correct everything.
- **Requirement:** work given to a team or shared by several people is shown that way, and work nobody has is never dropped. Only work due soon is called "Now".
- **Wording:** "Team" replaces "functional area" on every screen.
- **Clean-up:** the screens from before 0.12 and the switch back to them are gone; there is one layout.

## 0.15: Questions, ask these first (approved 2026-12-25)

As a program manager with dozens of open questions, I see the few that matter now and why, so I can get them answered.

- At most five first, each with a reason from the records. The rest folded by project with counts; asked ones kept apart.
- "Ask at" a meeting later today puts the question first in that meeting's brief.
- Worked out on the device. No stored data changed.

## 0.16: People, once each (approved 2026-12-26)

As someone setting up a meeting, I pick people by a clean name with the right address, so I never fix a list by hand.

- One entry a person, from the people list, teams, meetings and invites; missing or double addresses are shown and fixed in place.
- Add someone by typing or by pasting a To line; they're saved for every meeting after.
- "Keep" in the Inbox says what it does; emails don't say what wrote them; moving something on Today works.
- No new stored data.

## 0.17: Changes by talking (approved 2026-12-26)

As a program manager, I say what should change and confirm it, so my records stay right without hunting for the right screen.

- Edit, assign, score, move, close and merge risks; the same for other lines, questions, actions, projects, people, teams, terms, notes and meeting names.
- Several changes come as one list with ticks. Every change has a receipt and Undo.
- Never from a conversation: deleting for good, sending mail, changing Jira, addresses, keys, voices.

## 0.18: What Jonas has learned (approved 2026-12-26)

- Thumbs for the exceptions only: great or off, with an optional reason. Great pieces become examples of style; what was wrong is told to that meeting's next calls.
- Quick checks: a correction made again and again (make it a rule?), a decision nobody has mentioned for six weeks (still true?), a new decision against an old one (does it replace it?).
- History of every date, owner and wording on a project's page, with the meeting that changed it.
- What Jonas has learned: rules, likes, changes, and how many suggestions are kept.
- Later: find by meaning on the device, patterns over time.

## 0.19: Tube drums (approved 2026-12-26)

- Short original drum sounds with a thump on every hit, for eight moments. Felt but never heard while recording. Sound and feel have their own switches.
- 0.30: the sounds are out; the haptics stay, with one switch.
- 0.31: every screen as in the approved picture, checked side by side with the product owner before the test build. Later: a longer explanation in Brief me (to consider 2027-01-03).

- 0.33 (2026-12-28): the reviewers' small suggestions the product owner picked (1 to 7, 10 to 17, 19), Apple Pencil notes and sketch, the name asked once, unused code out, `MeetingStore` split, Today up right after a change.
- 0.34 (2026-12-28): Apple's typeface and text sizes, Apple's tab bar on iPhone, glass on what floats.
- 0.35 (2026-12-28): the order of projects, set by the user, and what Jonas does with it.

## 0.32: Explain my work (drawings approved 2026-12-27 and 2026-12-28)

- One interview fills in the organization, the teams and the projects. It starts from what the app has and asks only what's missing.
- Three drawings from the same answers, shared as a picture, a PDF, a PowerPoint slide with boxes that move, or Mermaid text.

## 0.20: Follow-ups and Gone quiet (approved 2026-12-26)

- Gone quiet: what the user waits on, what they owe someone, and projects no meeting has touched. Worked out on the device.
- Follow-ups written when Today opens, off until the user turns it on, with a daily limit and a list of people to leave alone. The user sends each from Mail.

## 0.21: Make something from a project (approved 2026-12-26)

- Slides from the project's page, each claim with what was said behind it, saved as PowerPoint. One page as a picture. How it got here. Practice for the hard questions, out loud, with the Jonas wave.

## Next (approved 2026-12-26)

- 0.22 (built): jobs with five ready-made ones; small things it may do without asking (off until turned on, listed with Undo, never sends, deletes or changes a status); pause everything; one conversation per project; one-press Record; a switch and numbers for every new feature.
- 0.23 (built): Jira triage and the PI plan. 0.24 (built): the morning out loud, two voices. 0.25 (built): risks that aren't risks. 0.26 (built): a project page to act on. 0.27 (built): ask from anywhere. 0.28 (built): select words, ask Jonas. 0.29 (built): CarPlay, and small fixes from the whole-app evaluation. 0.30: Jira, from review to email. 0.30 (built): Jira from review to email, and old meetings brought in from a file.
