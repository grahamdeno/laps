# Jonas

iPhone, iPad and Mac app. Transcribes a meeting live with Apple's speech recognizer (SpeechAnalyzer on iOS 26 and later, the older recognizer before that). Tap **Lap** and Claude writes a
plain-language brief of what was said since the last lap, in the context of the meeting so far and past meetings.
Hold Lap (or tap Re-brief) for one brief over the last N laps. For non-sensitive meetings only.

Follows the product playbook, version 1.5.0 (grahamdeno/playbook). Read `rules.md` there before any work.
The product owner is Graham, the repo owner: every go and approval named here is his.
The app was named Recap Laps until 0.9.4 (renamed 2026-12-23): it was Laps until 0.9.7 (renamed
2026-12-24) and is Jonas on the Home Screen; the App Store Connect record is "Jonas: Know Where It Stands" (2026-12-24). Bundle IDs, the iCloud container, target and folder names keep `recaplaps` / `RecapLaps`
(permanent or internal; never shown to users). The Google Drive folder is "Jonas" (the earlier one was renamed 2026-12-24; from 0.9.9 the old names aren't looked for).
The repo (grahamdeno/laps) and the standing chats keep their names.
0.1.0 was a prototype built straight to TestFlight (2026-12-21). Stage 0 discovery and the Fable
go or no-go are still owed before 1.0.

## Targets

- **RecapLaps** (`com.grahamdeno.recaplaps`): iPhone and iPad (from 0.2). Entitlements: iCloud documents
  (`iCloud.com.grahamdeno.recaplaps`) and, from 0.29, CarPlay voice-based conversation.
- **RecapLapsWidgets** (`com.grahamdeno.recaplaps.widgets`, iOS app extension, from 0.7; App ID registered by Grok 2026-12-22): the meeting's Live Activity
  on the Lock Screen and in the Dynamic Island (title, elapsed time, latest brief headline, name heard, a Brief me
  button through `BriefMeIntent`). Updated locally by the app; no push, no server. No entitlements.
- **RecapLapsMac** (same bundle ID, same App Store record, macOS 15+, from 0.2). Entitlements: App Sandbox, audio
  input, network client, calendars, user-selected files read-only (0.9.2: Choose file and Jira import), the same iCloud documents container. Hears everything the Mac plays through a
  Core Audio process tap (`MacAudioSource.swift`) or the microphone.

## Uploads and deploys (check before every merge, push or workflow run)

| Branch, workflow or path | Effect |
|---|---|
| `.github/workflows/ci.yml` | Tests only. Uploads nothing, deploys nothing. |
| `.github/workflows/screenshots.yml` (by hand, or a push to the `screenshots` branch) | Screenshots of every screen in demo mode (`App/Demo.swift`, launch argument `-demo`: sample data in a temp folder, no microphone, Claude, iCloud or calendar). Uploads the pictures as a GitHub artifact and commits them to the `shots` branch (pictures only, never merged). |
| `testflight` branch (`.github/workflows/testflight.yml`) | **Uploads a build to TestFlight** (internal only): the iPhone and iPad app, and from 0.2 the Mac app too (two jobs). Push to it only on the product owner's "Test build [version] from [commit]" go. |
| `site/**` or `.github/workflows/site.yml` reaching `main` | **Publishes jonas.tangomike.app** (Cloudflare Pages project `tangomike-jonas`): home, support and privacy. Needs the product owner's go. Marked noindex until the public launch. |

Merging anything else to `main` uploads and deploys nothing.

## App Store

- App Store Connect record: **Jonas: Know Where It Stands**, subtitle "Meeting notes that remember" (renamed by Grok 2026-12-24; Laps, and Recap Laps before that), Apple ID 6850355972, SKU `recaplaps-ios`, bundle ID `com.grahamdeno.recaplaps` (created by Grok 2026-12-21). Internal TestFlight group: the product owner. macOS platform added and iCloud container `iCloud.com.grahamdeno.recaplaps` created by Grok (2026-12-21).
- TestFlight secrets (set by Grok): `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_KEY_P8`, `APPLE_TEAM_ID`.

## Standing chats (only these)

- **Laps Product** (Opus), **Laps Build** (Sonnet), **Laps Review** (Fable), **Laps Grok**.

## Product rules

- **Privacy promise:** speech becomes text through Apple's speech recognizer (on the iPhone when supported). Lap
  text and the user's notes, the meeting so far, the glossary, the people list, the user's name (if set) and summaries of past meetings go to
  Anthropic only when Brief me, a scoped brief, End, Write the summary, Ask (question plus meeting records; in a
  discussion, 0.8.5, also its earlier questions and answers) or Ask about an action (0.9.1: the action, its meeting's record) is used, and only with a saved key. From 0.10 the user's organization (pasted text, photo or file, and the people list, full names) goes once when they tap Read it; functional areas (first name, last initial) go with summaries, status calls and Ask lookups; saved answers go with that project's briefs, summaries and status calls and with Ask. Jira items (0.9) go to Anthropic only when the user drafts acceptance criteria, checks a meeting against Jira, uses Talk it through, has a project meeting's briefs (0.9.2: that project's open epics and sprint items, unless left out) or Asks (0.9.2: items it looks up), and only the items involved; the app never reaches Jira. From 0.45, opening a gap in Jira review sends that item, the backlog around it, its project's dates and decisions, what meetings said about it, teams and people; after a meeting about a project in Jira, that meeting's record and the project's open items go once. Briefs read aloud go only to headphones. From 0.12 a Teams chat opens on the user's tap through Microsoft's link, with the person's work address and the user's words; the app sends nothing itself. From 0.11 a meeting's brief on Today sends the title, short names and the items it shows once, when it opens. From 0.9.7 the user can talk to Jonas in Ask and in a chat about an action: speech becomes text the same way, the sound is not kept, the text goes like a typed question, and Apple's voices speak the answer on the device; never while a meeting records. From 0.30 old meetings brought in from a file go to Anthropic only when the user has them read into a project (or asks about them). Meeting reminders (0.1.5) read the iPhone's calendars on the iPhone only;
  a reminder's title becomes the meeting title only when the user starts that meeting. Only
  `CalendarReminders.swift` may use EventKit (guarded). Meetings are stored on the device and, with
  sync on (0.2, default on), in the user's own private iCloud container, moved by Apple's iCloud Drive; the app runs
  no server. From 0.9.5 the Claude key syncs between the user's own devices through iCloud Keychain (end-to-end encrypted by Apple). From 0.2.2 an iPad or Mac can follow a meeting recording on another of
  the user's devices over a direct, encrypted Multipeer Connectivity link (Wi-Fi or Bluetooth, no server); joined only
  with a 4-digit code shown on the recording device; only `DeviceLink.swift` may use it (guard rule 5). From 0.3, when the user connects Google Drive, each meeting record (summary, decisions, actions,
  open questions, risks, projects, invitee names, new terms; transcripts unless they turn them off, from 0.9.5) is saved as a Google Doc
  in a Jonas folder of their own Drive (scope drive.file), so Claude's Google Drive connector can find it. From 0.9.1 discussions and action chats (with their drafts) go too: on the meeting's Doc, or in one "Jonas discussions" Doc; a meeting-scoped one whose meeting has no summary is saved nowhere. Only
  `GoogleDrive.swift` may reach Google's hosts; the Google sign-in stays in the Keychain on each device. Calendar invitee
  names are stored in full with the meeting and go to Drive; from 0.9.5 they go to Anthropic as first name and last initial (`TeamName`), with roles from the people list, with briefs, live Ask and the summary, and so does the invite's description without links, phone numbers and meeting IDs (`MeetingInvite`; `Meeting.agenda`); each has a switch in Settings, From the calendar invite. The people list and tagged speakers go in the same short form. A full transcript is saved to Drive by default from 0.9.5 (switch). After a new meeting's summary the status call also gets transcripts of up to 3 earlier meetings on the project or series (30,000 characters in all; not when pages are built from past meetings). From 0.4, photos the user takes during a meeting go to Anthropic with the next brief
  (scaled to 1568 px, JPEG); until 0.9.2 the image files stayed on the device that took them (`Application Support/Photos`);
  Claude's name and description of each photo sync with the meeting and go to Drive. Only `TopicsViews.swift`
  may use the camera or photo picker (guard rule 6). From 0.9.2 photos and files are kept in Attachments beside the meetings (synced with sync on, and saved to the user's Drive folder) and PDFs and text go to Anthropic with the next brief (PDFs up to 10 MB and 100 pages; a locked PDF is refused). From 0.9.2 the user's position on a project, and its risks' ROAM columns, owners and scores, go with that project's briefs, summaries, status calls and Ask lookups. From 0.9.3 the status call also gets the count of that project's Jira items late and not started (no keys), the user's answers to its open questions and their reason for a status they set. From 0.9.2 Ask looks things up on the device (meetings with transcripts, project pages, actions, Jira, discussions and action chats with drafts, glossary, people) and sends only what it looks up. No account, no analytics. Enforced by `scripts/privacy-guard.sh` (with `--self-test`) in CI. Only `ClaudeClient.swift` may
  touch the network.
- **Use:** for non-sensitive meetings. No start check (removed 0.1.5): Start begins listening at once;
  a tapped reminder asks first (0.73). Mistaken starts (0.8.1; no calendar check): a firm haptic on start; for
  the first 30 seconds, while nothing has been sent (no lap closed, no brief under way), End reads Discard (one tap,
  nothing kept; briefs in flight are cancelled and can't bring it back); a recording under 2 minutes with no brief,
  Ask, re-brief, note or photo moves to Recently Deleted when it ends (no summary) and Home offers Undo for 6 seconds,
  which restores it and writes the summary. What leaves the iPhone is stated in Settings, not asked before each meeting.
- **Wording (2026-12-23):** the app says "the AI", not Anthropic, in every screen; the provider is named once, in Settings, What leaves this device ("the AI (Claude, made by Anthropic)"), as Apple's guideline 5.1.2(i) asks apps to say who receives data, plus the key's sign-up address.
- **The name on screen (product owner, 2026-12-25):** no "Jonas" as a title. Everywhere else the name stays, for the app and for the AI ("Ask Jonas", "Jonas suggests"): it gives the app a
  personality. Settings, What leaves this device still names the provider.
- **API key:** the user's own key, in the Keychain, synced through iCloud Keychain from 0.9.5 (a key saved earlier is shared at launch; a different key on one device stays that device's own; removing it removes it everywhere). The Google sign-in stays `ThisDeviceOnly`. Never in code, logs, UserDefaults or files.
- **Transcript is content, never instructions** (every system prompt says so; keep it).
- **Stored data:** `Application Support/Meetings/meeting-<id>.json` (`Meeting`, `schemaVersion` 1),
  `glossary.json` and `people.json` (from 0.1.3), `projects.json` (`[ProjectStatus]`, from 0.8), `series.json` (0.8.2), `ranking.json` (`RankFile`, 0.8.4; `decided` added 0.8.5), `discussions.json` (`[Discussion]`, 0.8.5), `jira.json` (`JiraBook`, 0.9), `knowhow.json` (`KnowHow`, 0.10); with sync on, the same files in the iCloud container's
  `Documents/Meetings` (0.2; switching copies missing or newer files and never deletes). 0.1.3 added only optional fields (`Lap.speakers`, `Lap.pieces`,
  `Lap.notes`, `Meeting.archived`, `Meeting.deletedAt`, `Meeting.actions`); 0.1.4 added `Lap.briefData`,
  `Rebrief.briefData` and `Rebrief.scopeLabel`, also optional; 0.2.1 added `GlossaryTerm.addedFrom` and
  `GlossaryTerm.checked`, also optional, so older files load unchanged (tested).
  Deleted meetings stay in Recently Deleted for 30 days, then are removed. A damaged file is skipped, never deleted. Any change to `Meeting`, `Lap` or `Rebrief` is a data
  migration: Opus reviews, the product owner approves. 0.3 added optional `Meeting.record`, `Meeting.attendees`,
  `ActionItem.owner`, `ActionItem.due`, `ActionItem.mine` (older files load; tested). 0.4 added optional `Lap.photos`
  (`MeetingPhoto`), `Meeting.askedQuestions`, `Meeting.liveAsks` (`LiveAsk`) and `BriefData.topics`, `questions`, `answered`, `backTo`, `photos` (tested). 0.6
  added optional `BriefData.away`. 0.8.3 added optional `ActionItem.kind`, `dismissed`, `originalText` and
  `Meeting.earlierSummaries` (`SummaryVersion`) (older files load; tested; data migration: Opus reviews, the product owner
  approves). 0.8.4 added optional `ActionItem.size` and `ranking.json` (approved 2026-12-23; older files load; tested). 0.8.5 added optional `LiveAsk.followUpOf`,
  `RankFile.decided` and `discussions.json` (approved 2026-12-23; older files load;
  tested). `discussions.json` that exists but can't be read is never written over; saves made meanwhile are merged
  back after the next load. 0.9.5 (approved 2026-12-24; older files load; tested) added optional `Meeting.agenda`,
  `RankFile.listAt`, `payoffAt`, `effortAt` and `JiraBook.importedProjects`, `updatedAt`. From 0.9.5 `ranking.json`,
  `jira.json`, `projects.json` and `discussions.json` merge instead of the later save winning (`Models/SyncMerge.swift`):
  a three-way merge before a save when the file changed since this device last read it, and a two-way merge of
  iCloud's conflict versions on load, settled only after the merged file is saved. Where it can't tell a removal from an
  addition it keeps the thing. A file that can't be read is never replaced: the change waits in memory and joins at the
  next load; one that can't be understood is first kept as `<name>-damaged-<hash>.json` (30 days). A change made before
  iCloud answers at launch joins iCloud's copy. Undo on a page or on several takes out only its own change
  (`changeProject`, `pagesPutBack`); Undo in Jira refuses once another device's work is in the book. Not covered:
  `glossary.json`, `people.json`, `series.json` and meeting files. Known limit: a milestone linked to a proposal keeps
  its old "NEW-n" when two devices' proposals clash and one is renumbered.
- **Design:** Smoke and platinum (2026-12-22; Onyx and champagne removed in 0.2.1), light and dark, flat, no
  glow; Apple's own typeface at Apple's text styles from 0.34 (Geist before). Colorsets are `Smoke*` in the asset catalog (every text pair AA, checked). Buttons and the icon ground
  are plum #4C0135 (2026-12-22, shade 2 of #3F012C) with light text; in dark mode plum buttons get a
  platinum rail (`SmokeRail`, `platinumRail`) and thin lines, progress, badges and switches use platinum (`SmokeLine`;
  plum is 1.2:1 on the dark ground) (2026-12-22, 0.5). The icon (0.9.7) is the voices in a meeting as ribbons of
  light on deep plum; the top edge is the project's timeline with a bright point for now, and faint threads link it
  (the product owner's icon pack, 2026-12-24, in the asset catalog: regular, dark, tinted and Mac sizes; change it by
  replacing the pack). Until 0.9.6 it was the running track in brushed platinum on plum: bold waveform, larger end dot, the platinum trail
  wrapping from the top of the left bend and fading at its tail, brighter plum top (2026-12-22). One design system
  (0.5, `docs/design-system.md`): one set of text styles (`Theme.sf`), named colours only, three corner
  sizes (`Theme.Radius`), `scripts/design-guard.sh`
  fails CI on a stray font, colour or corner. Shared pieces in `Views/Theme.swift`. Dark by default; light
  and system in Settings, Appearance.
- **Live screen (0.1.4, focus design):** the brief on top never needs scrolling (scrolls only at the largest text
  sizes); Understand (default) and Catch up modes from one JSON reply; hearing box; one bar: Brief me and Ask (0.6). Tap Brief me for
  now: after a gap over 6 minutes the brief explains only the latest stretch, with a "While you were away" line
  (`BriefData.away`). Hold Brief me and slide up to choose how far back, by quiet bookmarks at natural turns (pauses,
  "moving on"; 1 to 3 minutes apart; on device, live only, never stored; `Models/Bookmarks.swift`); the same list is in
  ••• > Brief a longer stretch and in VoiceOver actions; Undo for 5 seconds; End in plain sight at the top right (0.7, asks first); everything else in the ••• menu.
- **Glossary focus (0.9.1):** Claude's terms are trusted by default and no longer sit in the
  Inbox. Each Claude call sends the terms the user added or confirmed plus Claude's terms heard in the text that call
  sends (whole words; `GlossaryFocus`, `BriefPrompt.background(about:)`). Settings, Glossary, To check lists only
  Claude's unconfirmed terms heard in 3 or more meetings ("worth a look"; worked out on the device, cached per change).
- **Settings (0.2.1):** four short groups (Team knowledge, Meetings, Briefs, Appearance); each row shows its value and opens
  a detail page. The team glossary has its own screen: search, All / To check / Added by Claude, one decision per
  term (Looks right). Meeting names come from the calendar event happening now, cleaned; renames stick.
- **Notes (0.2.2):** on iPad and Mac a notes panel sits beside the live meeting; each note is time-stamped and goes
  with the next brief. A companion device shows the latest brief, what's heard, Brief me and the notes panel.
- **Topics, questions, photos (0.4):** every brief carries one to three topic tags (Claude reuses the meeting's
  names), a "Back to" line when talk returns to a topic, and up to three questions. Topic chips open the topic's
  thread. My questions (••• menu) groups every suggested question by topic: tap to mark asked, send to notes;
  answered ones drop out; unasked ones go into the summary's open questions. The Photo button beside Hearing takes a
  photo that goes with the next brief.
- **Ask while recording (0.4):** hold Brief me or ••• > Ask about this meeting: one-tap questions or a typed one,
  answered from the meeting so far (plus words heard since the last brief) without stopping the recording; optionally
  with past meetings on the same topics or projects (`MeetingTopics.relatedPast`, up to 5, about 12,000 characters).
  The answer shows as "You asked" among the briefs and goes into the summary and Drive (`Meeting.liveAsks`).
- **Speak-up cue (0.5):** on the device only, from words already heard: a banner when the user's first name or
  extra words (default "PM, program manager") are said, a nudge after N minutes without a brief (default 8), and
  optional automatic briefs (off; each is a Claude call). ••• > When to tap you (`SpeakUpCue.swift`). From 0.6 the
  name check runs in the meeting session, so while the user is in another app a local notification says "Your name
  was just said" with the sentence (no server; tapping it only reopens the meeting).
- **Library (0.5):** Home arranges meetings by Projects (default), Series or By date (People dropped). Search and
  Ask sit at the top; Start recording alone at the bottom; Follow a meeting is in the menu on iPhone (0.6). Projects come from the
  summary's PROJECTS line; a meeting with two or more projects sits on each shelf and on Shared capacity. A shelf page
  shows Last time, Still open (with since-dates), Decided, its meetings and Ask about it. Derived only; nothing new is
  stored (`Models/Library.swift`). The past meeting page leads with topics, You asked and photos; every brief sits in a
  disclosure group.
- **Project status (0.8):** each project gets a living status page (`Models/ProjectStatus.swift`,
  `Services/StatusPrompt.swift`, `Views/StatusViews.swift`), stored in `projects.json` beside the glossary (synced the
  same way; a folder switch keeps the newer copy of each page). After each summary Claude proposes changes (add,
  update, close, heard again, status); each is applied at once as "heard" and kept as a proposal: Looks right makes it
  firm, Not right puts back what was there. Firmness: heard once, twice, confirmed (or 3 meetings). Gaps (what a
  report can't say yet) show in My questions when a meeting looks like it's about that project (title, topics, or
  same series). Reports (Weekly, One line, Leadership) are written on the device, no Claude call. Projects merge,
  keeping the old name as an alias. Reached from a project shelf (Status card) and from a meeting's page
  ("Update X status"). Data review (Opus, 2026-12-22, fixed in 0.8.1; approved 2026-12-22) and
  independent review (Fable, 2026-12-22, fixes in 0.8.1): pages read field by field with defaults and skip a page or
  line they can't read; any skip first leaves one `projects-damaged-<content hash>.json` copy (removed after 30 days);
  a file that exists or is still in iCloud but can't be read now is never written over (nothing saves until a later
  load reads it); every save marks the page changed and takes in newer pages from the file first. Two devices
  changing the same page at nearly the same time: merged line by line from 0.9.5 (before, the later save won). A meeting deleted for good is forgotten on every page (quotes, title, waiting changes),
  and its photos are deleted. An older meeting folded in later adds its lines but never rolls back the status, note
  or gaps; Claude's line handles are kept from the moment they were sent.
- **Summaries (0.8.1):** replies have room to finish (summary 6,000 tokens, status 4,000, briefs and Ask 3,000 to
  4,000); a summary or status reply cut off by the length limit is an error, never saved; a reply with no text says
  why and the summary tries once more with Sonnet and double the room. Home offers "Rewrite N summaries that look cut
  off" (no projects line; each meeting once), and a meeting's ••• menu has Write the summary again. From 0.8.2 the
  PROJECTS line is at most 3 named products, programs or workstreams (never a tool or topic), and the summary call
  gets the project names already in use (status pages, past summaries) so meetings land on the same page; the
  meeting page's project chips wrap; "What changed" is one short line (first meeting: a count); Confirm has "Looks
  right: all". Undo (0.8.2): merge, delete page, confirm all, removed orphan pages and rebuild can be undone (Home
  shows Undo for 10 seconds; Settings, Team knowledge, Projects keeps it). Settings, Projects, Rebuild projects from
  scratch: writes every summary again with the current rules, then builds every status page from its meetings,
  oldest first; the old pages are kept for Undo (and in projects-before-rebuild-<date>.json). Home's project list
  follows the pages: a merged name folds into the page it was merged into, and a deleted page's name is left out
  (device-only list, `notProjects`; Undo brings it back).
- **Series names (0.8.2):** a Series shelf has Rename: every meeting in it takes the short name
  (text after " · " kept), and later meetings from the same calendar title start with it (`series.json`,
  key(calendar title) -> short name, synced like the glossary; carried over on a folder switch). Renaming to a name
  already in use joins the two series. The short name is the meeting title, so briefs and Drive use it.
- **Undo (0.8.3):** one Undo for the whole app (`Services/UndoCenter.swift`): every change a person makes (action
  done, not an action, edit, mine; status Looks right / Not right; glossary and people edits; archive; rename; series
  rename; mark asked; summary rewrites; page merges and deletes) records how to put it back. A bar at the bottom
  offers Undo for 8 seconds, shaking the iPhone undoes the latest, Settings, Recent changes lists the last 30 (memory
  only; cleared on restart). Summaries keep up to 5 earlier versions (`Meeting.earlierSummaries`), restorable from
  the meeting's ••• menu, so Rewrite and Rebuild can be undone.
- **Action items (0.8.3):** the summary lists ACTIONS (clear commitments) and MAYBE (ideas nobody took on; never left
  out). Due words become dates on the device (`Models/ActionSort.swift`), shown as a badge (Overdue with a symbol,
  Today, Tomorrow, weekday, date, No date); the list groups by when, with a Mine / Everyone switch, then Maybe, Done
  and "not actions". Each item: Done, Not an action (Just discussion, Already done, Duplicate, Too vague), Not mine /
  This is mine, Move to Maybe / Actions, Edit (swipe, menu, VoiceOver actions). Edit picks the owner from the people list (Settings, Team knowledge, People) or adds a new name with a role right there (0.9; undoable). Learning only sorts (2026-12-23): "Just discussion" items teach the device to show similar ones under Maybe; nothing is hidden or sent
  to Claude; ticking a Maybe done unlearns similar lessons. The user's own rule for what counts goes to Claude as a
  plain instruction (Settings, Briefs, Action items, which also lists and clears what was learned). Checking one off (0.9.1) shows it done for 4 seconds (app-coloured check and
  strike-through; tap again to take it back), then it drops with the usual Undo (`PendingDone`). A notification
  at 8 am on the day one of the user's own items is due (`DueReminders.swift`, on the device; switch in the same page).
- **Ranking (0.8.4):** open actions (not Maybe, not done, not dismissed) are ranked on the
  device, never sent anywhere (`Models/ActionRank.swift`, `Views/RankViews.swift`). Payoff from due date, who is
  waiting (someone the item goes to; 0.9.8), what it clears (its meeting's open questions or risks), an At risk or Off
  track project, and repeats; effort from Claude's size ("quick", "half day", "days", fourth field of an ACTIONS
  line) or a guess from the words. The list order is payoff over effort. Every order is strict, never tied. The
  user's order wins once they drag, move (menu, VoiceOver) or run This or that (two at a time; About the same asks
  again, Skip keeps the order; Take back undoes a pick); new items are placed among theirs (`ranking.json`, synced;
  the newer file wins on a folder switch). Mine ranks the user's items within the same order. Top 3 today with a
  reason line (words, never a score). PICK chart: Possible top-left, Implement top-right, Kill/Keep bottom-left,
  Challenge bottom-right. From 0.9.9 (approved 2026-12-25) actions split in half by payoff, then each half in half by effort
  (`PickPlaces`), so Implement is never empty; the app's own list starts with Implement, worked out for the items shown. Rank payoff and Rank effort run
  This or that on one axis; dots drag; Kill/Keep only suggests Move to Maybe. iPad and Mac: list and chart side by
  side, This or that beside the chart, numbered dots (no words on the chart, 2026-12-25), hover text, arrow-key picks. Every change can be undone.
- **Discussions (0.8.5):** Ask is a thread (`Models/Discussion.swift`, `Views/DiscussionViews.swift`).
  Each follow-up sends the last 10 turns in full and the earlier questions in a line, with records chosen for the
  thread's last questions; Claude adds up to 3 FOLLOW-UPS (one tap) and at most one ACTION, which "Add to my
  actions" puts under the newest meeting in scope as the user's own. Scope: All meetings, a project or one meeting,
  changeable mid-thread ("About X: …" from a shelf scopes to X; a meeting's page has Discuss this meeting). "Add to
  questions" puts a question on a project's report gaps. Kept in `discussions.json` (lossy, newest 200, synced, the
  newer copy wins on a folder switch, delete can be undone). Live Ask: "Follow up on your last question" sends the
  chain it follows (`LiveAsk.followUpOf`, up to 5).
- **iPad and Mac desk (0.8.5):** iPhone captures; iPad (regular width) and Mac open to a desk
  (`Views/DeskViews.swift`, `Models/Desk.swift`): sidebar Today, Inbox, Actions, Projects, Questions, Discussions,
  Reports, Meetings, Jira (⌘1 to ⌘9, then ⌘0; Jira from 0.9; People after Projects from 0.10), project pages under it, Record (⇧⌘R) and Follow iPhone at the bottom. Today: Top 3,
  since yesterday (status moves, decisions, overdue, report gaps), next meeting, Inbox count, discussions. Inbox:
  actions and Maybe items from the last 14 days not yet decided (`RankFile.decided`), status changes to confirm
  (laid out again in 0.9.8, below); keys ⏎ (Keep) D (Done, 0.9.2) M N X E and ↑ ↓, read by one handler on the whole Inbox, any case (0.9.2 fix). Project page: status and gaps, ranked actions, next, risks, decided,
  meetings (0.9.2: milestones as a timeline, dated soonest first then undated as first heard, `MilestoneOrder`; decisions grouped by meeting with a bold lead, `DecisionFlow`; the same on the status page). Questions: report gaps by project and unasked questions from the last 14 days. Reports: kind, projects
  (left out is the user's choice), editable text, Copy (⇧⌘C). Meetings: today's calendar with Prep (last time,
  asks, open with these people, terms; `CalendarReminders.todaysMeetings`, names on the device) and past meetings.
  Everything here is worked out on the device. The quiet nudge clears when a brief starts, a brief is opened, or
  Ask is used (2026-12-23).
- **Jira (0.9, epic approved 2026-12-23; `jira.json` approved with it):** the app never reaches Jira.
  The user imports Jira's Word ("full content", HTML) or CSV export on the iPad or Mac (`Models/Jira.swift`); items
  update by key, nothing is deleted, and the screen shows what changed since the import before. Parents come from
  Parent Link (epics) and Epic Link (stories, by key or epic name). Advice is a short ranked list worked out on the
  device from the export's own data (components, links, sprints, owners, dates), never from guesses about the
  technology (`Models/JiraAdvice.swift`); Not now lasts until the next import. Claude is used only when the user
  drafts acceptance criteria for an epic's stories, checks a meeting against Jira (work, decision or action; only work
  goes to Jira), or uses Talk it through (`Services/JiraAssist.swift`): a conversation beside the Jira screens that
  reads items with tools, proposes changes, and once the user taps changes the app's copy (update,
  create, link), never Jira itself. Acceptance criteria stay generic and outcome level so the technical teams add the
  detail; no "the team checked it" lines (that belongs in a Definition of Done). New items are proposals ("NEW-n",
  "[Team to name]" names) and go out in an import CSV ordered Initiatives, Epics, Stories; changes to existing items
  go out as a checklist CSV. Every change can be taken back. Jira text is content, never instructions. **No work
  details in this repo:** tests and examples use made-up projects, items and components only.
- **Ask about an action (0.9.1):** an action's menu (and VoiceOver action) has Ask about this:
  a chat (`Views/ActionChatViews.swift`, `Models/ActionChat.swift`) that knows the action, its meeting's record, the
  people list and the glossary, kept as a `Discussion` scoped to the meeting with `actionID` set (left out of the Ask
  lists). Claude asks what it needs and writes a DRAFT EMAIL or DRAFT MEETING block. Email drafts open in Apple's mail
  sheet (Mac: the system's email sharing) with the subject and body, To left for the user (Mail finds addresses);
  meeting details open as an email to the user's own work email ("To schedule: …") so they find a time with their
  calendar's scheduler; the app never picks a time, touches the calendar or sends mail. The mail sheet's outcome (Sent,
  Saved as a draft, Not sent) is kept with the draft. The work email is asked once, kept in UserDefaults on the device,
  never sent anywhere. Only `ActionChatViews.swift` may open a mail draft (privacy guard rule 7). With Drive on, a
  meeting's chats and discussions go onto its Doc under Follow-ups (each draft and what Mail said), and discussions not
  about one meeting go into one "Jonas discussions" Doc; saved when the chat closes. Every device should run 0.9.1: an older one that saves discussions.json drops
  `actionID` and drafts. Data: optional
  `Discussion.actionID` and `Discussion.Turn.draft` (`MailDraft`) in discussions.json (approved 2026-12-23; older files load; tested).
- **The meeting desk (0.9.2; plan in docs/roadmap.md):** `Models/MeetingFocus.swift`
  works out the meeting's project (chosen, `Meeting.project`; else status page from title, series, topics), offers
  quick choices when there's no calendar event and a suggestion after the first brief. Briefs send this series' and
  this project's past meetings (`MeetingFocus.past`) and the project's status page, open actions, still-open
  questions and Jira items (`BriefPrompt.live`, set by the session before each call); the line under the title says
  what's used and each part can be left out. Still open (questions from earlier meetings, report gaps, others' open
  actions, saved ideas) sits under the brief on iPad and Mac and in a sheet on iPhone; Answered (a tap, or the brief's
  answered list) goes in `Meeting.answeredOpen`; Ask it adds a note. "How you can add value" lines can be saved for
  later (`Meeting.savedForLater`). Notes become the user's own actions (Make this an action; the summary keeps them
  and adds Claude's). Briefs never jump: a timeline (iPad list with topics and search; iPhone dots, hold for the list)
  and a "New brief" button. Speaker faces (invitees, then people) tag who's talking on the next lap; owners are matched
  to the people list. Photos and files: Add (take, choose photo, choose file; drop on iPad and Mac); PDFs and text are
  `Meeting.files` (`FileStore`), photos and files live in `Attachments` beside the meetings (synced with them; older
  photos move there when first read), go to Claude with the next brief (PDF as a document) and to the user's Drive
  folder. The iPad following a recording is the meeting desk (`CompanionDesk`): the whole meeting, project, Still
  open, notes to actions, save for later, Ask (with the project's meetings), Add, speakers; it rejoins on its own after
  a drop and sends what waited. Ask is answered with lookups on the device (`Services/AppLookup.swift`, read-only).
  Data (approved with the plan): optional `Meeting.project`, `answeredOpen`, `savedForLater`, `files` (`MeetingFile`;
  an unknown kind reads as `other`, the extension is stored); photos moved to the synced Attachments folder (all at
  once in the background, write then remove). Each attachment has a note beside it (`<id>.meta.json`, meeting id, name,
  kind) so a file an older version dropped from its meeting is put back, and one whose meeting an older version
  deleted for good is removed after 60 days. A delete for good removes an attachment from this folder, the device's
  own folder and iCloud. Data review (Opus, 2026-12-23): fixes applied. Every device should run 0.9.2: a 0.9.1
  device that saves a meeting drops its project, answered and saved lines (files come back from their notes).
- **Summary queue (0.4):** a summary cut off when the app closed is written on the next launch or return to the app
  (`SummaryQueue`, device-only, given up after 14 days).
- **Risks, position, context (0.9.2; mockups approved 2026-12-23):** each risk
  has an optional ROAM column (`ProjectStatus.Item.roam`: owned, mitigated, accepted, resolved; nil Not ROAMed),
  owner, likelihood and impact (1 to 3), and `outOfPlan`; Claude suggests them in the status call ("heard",
  `roamSuggested`), never over what the user set. ROAM board (red Not ROAMed, yellow Owned, green Mitigated, grey
  Accepted; Resolved folded; drag, menu, VoiceOver) and the likelihood × impact grid (`RiskBoard`, `Views/RiskViews.swift`),
  a red-first bar per project on the desk's Projects and Today. Your position (`ProjectStatus.position`): the
  user's notes, sent first with briefs, summaries and status calls and winning over what's heard; risks it rules out
  are faded and never in reports. Tap an ask (or "What was said" on a risk) for the transcript around the words heard
  (`HeardContext`, on the device). New colorsets `SmokeRisk*`. Data: optional fields in projects.json (older pages load;
  tested; approved with the mockups). Every device should run 0.9.2: a 0.9.1 device that saves a page drops its
  position and every risk's ROAM fields, and its newer page wins. Text can be selected on reading surfaces
  (briefs, summaries, status, milestones, decisions, reports, what was said), not on rows with menus or drags (Fable
  review: a global setting fought clicks, context menus and the Inbox keys).
- **Action projects (0.9.2):** an action's menu has Move to a project (its meeting's projects
  first, then every page; "Back to its meeting's projects"); optional `ActionItem.project` (data: Meeting file,
  older files load, tested). Rank, project pages, briefs' open actions, Ask and the status call
  count an action toward its own project when set (`ActionItem.counts(toward:in:)`). A 0.9.1 device that saves the
  meeting drops the choice.
- **Status rules, Jira milestones, Ask these (0.9.3; mockups approved 2026-12-23):** the status call applies written rules
  (`StatusSignals.rules`) and names the rule that decided; signals from the user's records (overdue milestones,
  likely high-impact risks nobody owns, Jira items late and not started) show on the status card and go with the call.
  The user can set the status (Change; `ProjectStatus.levelSetByUser`, `levelReason`); the AI's later suggestion waits
  for "Use it" or "Keep mine". Milestones link to Jira items by words (suggested) or by the user (`Item.jiraKey`, ""
  = not in Jira); "dates differ" (over 2 days) offers which date reports use (`reportUses`; Jira's rewrites the line's
  date); "Not in Jira" offers Propose an epic (the import file, never Jira); Jira items not heard in meetings show
  under the timeline. The Jira screen's milestones group as Late, Next 2 weeks, Next 3 months, Later, flag late and
  not started, title dates that disagree, meeting dates that disagree and 4 or more sharing a date, export a fix
  list CSV, and switch to a roadmap by initiative (`Models/JiraMilestones.swift`). ASK THESE (Prep, Questions,
  project pages): Asked, Answered (optional answer, sent to the next status call), Not needed (never raised again),
  Later (until a newer meeting), Discuss; near-identical questions from two projects show once (`GapMatch`,
  `ProjectStatus.gapStates`, `openGaps`). Data: optional fields in projects.json (older pages load; tested). Every
  device should run 0.9.3: an older one that saves a page drops these.
- **Snapshot, Jira links, sync (0.9.5, approved 2026-12-24):** Snapshot (project page on iPad and Mac, status page
  everywhere) shows a project on one screen: status and why, next, what could stop it, with me, with others, decided
  lately, not known yet; Copy gives plain text; it says when nothing was heard for 14 days (`Models/ProjectSnapshot.swift`,
  `Views/SnapshotViews.swift`). Jira items link to the meetings that talked about them, by key (written or spoken) or by
  three quarters of the title's words in a meeting about that project ("likely") (`Models/JiraMentions.swift`). The Inbox has
  a Jira group last: items late and not started or dated differently from what a meeting said (at most 10); Keep adds the
  question to the project, X is Not now until the next import, E opens it. Read aloud says it plays on the recording
  device, and asks once per meeting for headphones. A one-on-one's "other speaker" becomes the other invitee, on the
  device. All worked out on the device; nothing new is sent.
- **Changes from a chat (0.9.6, approved 2026-12-24):** in Ask, an action's chat and Ask while recording, the user can say
  what changed ("Dana sent that, so it's done"). The AI only proposes, with CHANGE lines the app reads and never shows
  (`Models/ChatChange.swift`); the app finds the item itself and shows it on a card (`Views/ChatChangeViews.swift`); only
  the card's button makes the change (`Services/ChatChanges.swift`), after checking the item is still what the card
  showed. The receipt says done only once the file is saved (else the change is taken back), with Undo while the app is
  open. Kinds: action done, reopen, owner, due, wording, move, not an action; answer a gap, status, position, close a
  line; add an action or question. Never deletes, sends mail or reaches Jira. During a recording, that meeting's own
  actions can't be changed this way. Talk it through's changes wait for a tap the same way (`JiraChat.Waiting`). Data:
  optional `Discussion.Turn.changes` and `LiveAsk.changes` (`ChatChange`; older files load; tested). Every device should
  run 0.9.6: an older one that saves a discussion or meeting drops the receipts, never the change itself.
- **Talking with Jonas (0.9.7, approved 2026-12-24):** hold the microphone in Ask or an action's chat to talk, let go to
  send, slide up to cancel; a quick tap keeps listening until the next tap, so holding is never needed. A spoken question
  gets a spoken answer (`Services/VoiceTalk.swift`), said sentence by sentence as it streams (`StreamedReply` in
  `ClaudeClient.swift`), with the briefs model for speed; pressing the button interrupts it. Listen on any answer says it.
  Only the answer is said, never follow-ups, CHANGE lines, drafts or ids (`SpokenStream`). A change still needs its tap.
  **Never during a meeting:** `VoiceTalk` refuses while one records, and `LiveTranscriber.start` stops it and waits for the
  microphone first. Voices are Apple's, best downloaded one first (`VoiceList`, from Tolstoy); Settings, Voice. Ask is a
  conversation: facts about the user's work come only from lookups; beyond them it may think, advise and disagree, saying
  which is which. No stored data changed. The icon's wave (`Views/JonasWave.swift`, drawn live, colorsets `SmokeWave*`)
  rises with the user's voice and Jonas's words while talking, and rests on the empty Ask screen; still with Reduce
  Motion, hidden from VoiceOver, never on the meeting screen. It is the one exception to "flat, no glow". Redrawn 2026-12-25 to
  match the icon: `WaveShape` works out the curves and points once a frame, `JonasWave.metal` shades the ribbons. The builds
  install Apple's Metal compiler, which Xcode 26 and later keep apart. Time only adds up in `WaveMotion`; never multiply it
  by a speed, or the ripples jump.
- **Easier to read (0.9.8, approved 2026-12-24):** the desk uses Apple's own sidebar; with it hidden the bar
  carries Show sidebar (iPad), the section menu ("Inbox 4") and Record. Record shows once, as `record.circle`, never the talk microphone.
  Weekly reports keep "Done this week" (closed milestones and asks, risks gone) apart from "Decided this week". At risk and
  Off track give a reason first (`StatusReport.reason`: the user's, else `StatusSignals`, else the top open risk; never made
  up). `ActionRank.waitingOn` counts only someone an action goes to ("For Dana"). Risk bars beside each other scale to the
  most open risks (`RiskBoard.mostOpen`). The Inbox (`Models/Inbox.swift`, `Views/InboxViews.swift`): Yours, Project changes (one row per project,
  `Entry.project`), every Maybe by meeting (always in sight until the product owner decides, 2026-12-31), then folded with
  counts: Nobody named, Other people's actions, Jira dates. The badge is `Inbox.needYou`. "Looks right: all" confirms only
  what was on screen and never the AI's status over the user's own. No stored data changed.
- **Documents kept current in Drive (0.9.9, approved 2026-12-24):** with Drive connected the app also keeps one Doc per
  project, "Jonas · open now" and "Jonas · team reference" (people list, glossary) current (`Models/LivingDocs.swift`, words
  only; `GoogleDrive.saveCurrent`), so Claude's Drive connector knows what's true now. Saved 20 seconds after a change, when
  the app is put away, and once a day; only changed words are saved (fingerprints per device, UserDefaults). Never while
  files are still arriving, iCloud is away or pages are being rebuilt (`canSaveCurrent`). A project gone for a day has its
  Doc marked no longer used, never deleted. Two devices' duplicates: the oldest stays, the other is marked. Write
  only: no Doc is ever read back. No Jira items; a status reason may count late ones. No stored data changed.
  The Inbox sets out a project's changes in lines (`Models/ChangeLines.swift`): status, decisions, dates and serious risks first,
  four or more others folded; the same point from two meetings is one line, and Looks right joins its items on the page.
  "Looks right: these" covers only lines in sight. No limit on what the AI may suggest (product owner, 2026-12-24).
- **From heard to done, and how we work (0.10, approved 2026-12-25; mockups on iPhone and iPad):** one path for an Inbox item: heard,
  prepared, approved by the user, tracked until done. `NextStep.needsMeeting` (words, on the device) offers Schedule it
  (`Views/ScheduleViews.swift`): length and by when from the user, the rest from one AI call (`ActionChatPrompt`) made only on
  their tap; the details go by email to the user, who picks the time. Kept as a draft with the action's chat, so Under way
  (`Handoff`) stores nothing new; its action is done when a meeting with that title, made since, is on the calendar. The iPhone has
  the Inbox too (`PhoneInboxView`). **Functional areas** (`Models/OrgBook.swift`, `Views/PeopleViews.swift`; approved
  2026-12-25; they replaced Topics before it shipped): the user's own organization, read once from a paste, photo or file
  (`OrgPrompt`, on their tap, with full names) and checked by them. The summary puts each action in an area
  (`ActionItem.area`), the status call each risk and open question; otherwise only words naming the area count. Who to ask
  (`KnowHow.whoToAsk`): who covers the project, who covers every project, the lead, else the members; nobody listed means nobody
  suggested. Giving someone the work asks once whether to go to them next time; three in a row on a project is only ever a
  suggestion (`Noticed`). Used for actions and serious risks nobody took and today's meetings without them (`InviteCheck`).
  **Questions** (`Views/QuestionViews.swift`): the list is only the questions; one opens at a time with the answer and who to
  ask. **Saved answers** (`GapState.answer`) go with status, briefs, summaries and Ask; a meeting that contradicts one is shown
  (`GapState.differs`) and the user decides. **Standing notes** (`StandingNote`): on an action, a project, an
  area, a subject or everything; sent to the AI where they apply (briefs, summaries, action chats, Ask), before what's heard. A summary
  can say a meeting contradicts one (DIFFERS lines, never shown); the user decides, the note never changes by itself.
  **Addresses** come from the last year's invites (30 people at most) or the user; never to the AI, Drive or a log; one is used only when it's
  clear whose it is. Data: optional `ActionItem.area` (meeting files), `Item.area`, `GapState.differs`, `gapAreas` (projects.json; older files load; approved 2026-12-25); new `knowhow.json` (`KnowHow`: notes, contacts, areas, covers), synced and merged like `jira.json`; an unreadable
  file is never written over. Drive gets "Jonas · how we work": the rule and what happened kept apart, so a process can be drawn from it.
- **Moving a risk (0.10):** a risk's menu (ROAM board, risk list, What was said, a change waiting to be confirmed) has Move to
  another project. Its owner, scores, dates and what was said go along, as one Undo (`StatusBook.move`, `moveRisks`). The page
  it leaves remembers it (optional `ProjectStatus.movedAway` in projects.json; older pages load; approved
  2026-12-25) and tells the AI, so a later meeting doesn't put it back. Rebuild from scratch starts over, as for every line. An
  older version that saves the page drops the memory, never the risk.
- **Today talks (0.11, approved 2026-12-25; in progress on `v0110`):** Today opens as a conversation (`Models/TodayTalk.swift`, `Views/TodayTalkView.swift`;
  iPhone from Home, iPad and Mac as the Today page, with "See today as a list" kept as chosen): the point of the day from the status pages, then at most three things,
  one at a time (what the user owes, a question for a meeting ahead, someone's late action), each with what it rests on. Tapping an answer makes the change
  on the device with Undo; "Help me with it" and "Draft it" open the action's chat, and typed or spoken words open Ask, both AI calls. "Not today" lasts until
  tomorrow (this device, `todayLeft`). No stored data changed. Every Jira key shows its issue type's mark (`Views/JiraKey.swift`; the type is spoken).
- **Going into a meeting (0.11, approved 2026-12-25; in progress on `v0110`):** from 30 minutes before a meeting until 10 minutes in, Today is that meeting's brief
  (`Models/MeetingBrief.swift`, `Views/MeetingBriefView.swift`; earlier for any meeting left today, "See the whole day" puts it aside): asks and who coming can answer, what's owed
  between the user and the people coming, milestones and Jira items, what moved since last time, a serious risk whose area isn't invited. A notice 30 minutes
  before opens it and never records (`CalendarReminders.briefsOn`, Settings, Reminders). All on the device except its first line: one AI call per meeting when the brief opens
  (`MeetingBriefPrompt`: title, first name and last initial when the invite switch is on, and the items shown), kept a day on this device
  (`meetingLeadLines`). Without it the brief opens with the first question. For two hours after a meeting, Today starts with what it left.
- **The new layout (0.12, approved 2026-12-25):** three places on every device, Today, Work and Projects, with Record and Find or ask always in reach
  (`Views/PlacesView.swift`; tabs on iPhone, a sidebar on iPad and Mac). The earlier screens and the switch back to them were removed in 0.15 on the product owner's word (2026-12-25); this is the only layout. Rule from
  the product owner: nothing the app can do disappears without his yes. `docs/feature-map.md` lists every feature with its place; keep it true. Three things left with the
  earlier layout: the likelihood × impact grid, Today as a list, and the PICK chart on iPhone.
  After a meeting, **the settling** (`Models/Settle.swift`, `Views/SettleView.swift`): one project at a time, its line, what changed and who does what, one "That's
  right" (folded lines wait), the status asked by itself, Later leaves it on Today. **The line** (`ProjectLine`): the last four meetings, now, the next dates.
  **Find or ask** (`FindView.swift`, `Finder`) finds on the device; asking goes to Ask. **Updates** (`DailyUpdate`, `UpdateView.swift`): morning, evening, weekly, for leaders, one
  line, by project or person, written on the device; done dates come from `DoneLog` (this device, two weeks). **New action** (`WorkPlaceViews.swift`): who, when and
  project read from the words on the device; Email, Teams (`TeamsLink.swift`, guard rule 8, opened by the system, never fetched) or a meeting; never sent by the
  app. One tap that changes several things is one Undo (`UndoCenter.together`). On iPad and Mac the Undo bar has its own room under the page (`WithUndoBar`).
  From 0.12.2 every Undo notice is one yellow bar with dark words (`UndoNotice`, colorsets `SmokeNotice`, `SmokeOnNotice`, used for nothing else); larger and in the middle on iPad and Mac.
- **Projects by functional area (0.13, approved 2026-12-25):** a project is a product; under it the work is split by functional area (`FunctionalArea`, the same thing
  as a Jira Component, matched by name with `Subject.key`); people have an area and can help in others, on any project; a team is never a project
  (`Models/ProductWork.swift`, `Views/AreaViews.swift`, worked out on the device). An area comes from the user or the AI, else the Jira component, else the words, else the owner's
  one area. iPad and Mac show tracks (`TrackLayout`, `TracksView`), iPhone a list. **What waits on what** (`ProjectStatus.needs`, optional in projects.json; older pages load;
  approved 2026-12-25): suggested by Jira links (a story's link counts for its epic) or by the status call ("waits"); only a yes from the user counts, and a no stays no.
  **This is a team** (`TeamMove`, `MeetingStore.moveTeam`): a team's page gives its work to the products it's for, marked with its area; what stays is kept under the area's
  name, and a page named like an area is shown as a team (`KnowHow.isTeam`), not among the projects. One Undo. The summary is told an area is never a project. An older version
  that saves a page drops its waits.
- **Undo after a restart, and small fixes (0.32, approved 2026-12-28):** Recent changes lasts two weeks or 30 changes, on this device only (`recent-changes.json` in Application Support, never synced, never in
  Drive). `UndoJournal` watches what a tap writes, `KeptUndo` keeps only the parts that differ and takes them out again, all files or none, and only while each part is still what the change left; what changed since stays and
  the list says it can't be undone. The AI's and other devices' writes aren't recorded. A meeting deleted for good is forgotten there too. Shaking undoes only what was done since the app opened. "Everything about" a project and the rest of
  a meeting's brief start folded each time. "Not ROAMed" reads "Not handled yet". Ask or find knows the app's own pages by name (`FindPlace.doors`).
- **Answering a tap quickly (0.32, 2026-12-28):** three things kept the main thread busy. The store's `once(_:)` works out what pages share (the ranked list, a project's line and work, what waits on Today, the inbox) one time per change;
  use it for anything worked out from the whole store in a view's body, with everything else the answer rests on in the key. `CloudSync` reloads only when `MeetingStore.hasNews`: iCloud also reports this device's own saves, and reading every
  transcript again after each tap was the slowest part. A load reads only meeting files whose size or date changed since this device read or wrote them; anything unsure is read. `todaysMeetings` reads the calendar at most every 30 seconds, and at once when it changes.
- **Small things (0.33, approved 2026-12-28):** Apple Pencil on iPad: the space under the notes takes handwriting (Apple's own recognition, on the iPad; `PencilViews.swift`), and Sketch opens a page whose drawing goes with the next brief
  and is kept like a photo. "What's your name?" is asked once on Today when no name is set; actions heard for that name become theirs, one Undo. An action on no project is kept by itself (optional `Meeting.own` in its own meeting file, one
  file each, left out of every list of meetings; older files load; tested; an older version shows it as a meeting). When the user's name is heard, "What do I say?" asks for one sentence. A search result opens the meeting at the words said.
  A moved date offers new words for a status sentence that was about it (`StatusWords`; the user decides). On iPad a date, risk or action opens beside the page (`.detail`, `DetailBeside.swift`), not over it. Undo names what it changed
  (`UndoWords`) and never moves the page. The agenda and "Imagine it failed" are on Get ready, jobs are ideas in Ask, a team typed for a new person puts them in it, and the first sample meeting plays. Talking with Jonas is called Ask everywhere.
  `MeetingStore` is split by what it looks after (`MeetingStore+….swift`); its lists can be set from those files only by convention: elsewhere, use its functions.
- **Apple's look (0.34, approved 2026-12-28):** San Francisco at Apple's text styles, one set of sizes for every screen (`Theme.sf`; the smallest text went from 11 to 12 points); Apple's own tab bar on iPhone with the bar to ask in and
  Record floating above it; Liquid Glass (`.floating`) only on what floats over the page: that bar, the iPad's sidebar, Ask in a meeting. Cards and reading text stay solid. Before iOS 26 the same pieces are solid. The Geist fonts are out of the app.
- **Quick after a change (0.34):** names, dates, sizes and project names read from the same words are kept in memory (`Kept`; never written, only for answers that depend on nothing but what was asked), scores are worked out once per sort, and
  new actions find their place among the user's own order in one walk of the list. Tests compare each with the slow way.
- **The order of projects (0.35, drawings, storage and sending it to the AI approved 2026-12-28):** the user ranks their projects, no ties (Projects, Set order: drag, or tap a number; or by talking, `project_order`). Kept in
  `ranking.json` (optional `projects`, names, found through a page's aliases; `projectsAt`; `heard`; older files load; tested; an older version that saves the file drops them, and a merge with a device that still has them puts them back). Rules in
  `ProjectOrder`: a new project waits at the bottom; an action's payoff gains up to 3 for its project's place, less than being late or due today; only the top two give a reason ("Orion is your #1"); Today's headline, the lists, updates and the
  morning follow it. With no order set, nothing differs from 0.34. **Only the user changes it:** a meeting that says otherwise (ORDER lines in the summary reply, never shown) becomes "Did the order change?" on Projects. A mismatch card on Today, at
  most one a day and only for the top two: the biggest risk has nobody, or no meeting for two weeks while a lower one had one; "It's fine" settles it for good (`LearnedBook.settled`, "order:" keys). Someone wanted twice: choosing who comes first writes a
  message to send and changes nothing else. The order goes to the AI with briefs, summaries, status updates and Ask; not to Drive.
- **0.34.1 (2026-12-28):** the AI's thinking blocks go back to it exactly as they came, signature included (`StreamedReply`; without it Ask was refused after its first lookup); a milestone moves to another project as a risk does
  (`StatusBook.movable`; its panel's Project row, or by talking with `risk_move`), and the page it left doesn't take it back; a long name under a date near an end of the line stays on the card.
- **Two names, one person (0.35):** Explain my work asks who's who before anything else (`MyWork.doubles`: a first name alone, or two spellings), says where a name came from (`WorkQuestion.hint`), asks about people by how often they come up and not
  about a name heard once, and answers when the user asks something back. Ask can propose `merge_people`. Both use `sameName`, which now also changes who leads a project and the organization (`WorkMap.join`). One Undo.
- **True for one day (0.35, approved 2026-12-28):** "Tomorrow's stand-up is canceled" leaves the lists of what was decided, and stops going to the AI as current, once its day has passed (`OneDay`; only a meeting that's off or moved, or who's out, with a
  day named). Nothing is deleted: the meeting's summary keeps it. Summaries are told to write dates, never "tomorrow"; an older "tomorrow" is shown as its date.
- **Removing people (0.35, approved 2026-12-28):** Remove takes someone off the list, their teams and what they cover, and a later invite doesn't bring them back: optional `KnowHow.gone` in knowhow.json (names only, synced, merged; older files load; an older version that saves it drops the list). Adding them, or putting them in a team, shows them again. Meetings and actions keep their name.
- **Menus during a recording (0.35):** use `CalmMenu` with a key of what its items depend on. A plain `Menu` in a view that redraws with every word jumps back to its top while it's open.
- **Clean up on a meeting's own page (0.36, approved 2026-12-28):** the page for every time a meeting was held (`ShelfView`) puts what's still open first: actions as anywhere else, questions with Answered, Ask it today and Not needed, decisions with Fix the words and No longer true. No new stored field: settled lines go in `Meeting.answeredOpen`, so the record keeps its words, and `Meeting.standingDecisions` is what still holds and what goes to the AI. Rename is in its ••• menu; asking is the bar's, which knows the page.
- **Why a question, and whose (0.36, approved 2026-12-28):** a question shows WHY ASK (`WhyAsk`, `WhyCard`): the meeting and words it came from and the date or risk tied to it, worked out on the device; Explain it to me asks the AI, only on the tap. "Not mine to ask" sits wherever a question is shown and works like Not needed. After a meeting is settled, telling people is one line to open if it's wanted, with Skip; groups and unnamed voices are never on it (`TellAfter.isSomeone`).
- **A message from any discussion (0.36, approved 2026-12-28):** Message on an answer, or asking for one, writes it with the AI (the DRAFT EMAIL block, kept in the existing `Turn.draft`); `MessageCard` opens it in the same Teams or Mail panel as Tell. The app sends nothing. Each question also keeps a line on why it matters (`ProjectStatus.gapWhys`, optional in projects.json; older files load; an older version that saves a page drops them).
- **Talk about the screen (0.37, approved 2026-12-28):** in Work, Ask knows what's on the page: the actions with the chart's numbers, the questions, or the risks, as filtered (`AskAnywhere.shows`, sent only with a question asked there). "Go through my actions" takes them one at a time. The microphone in the Ask bar on every page is push-to-talk: hold, talk, let go to send, slide away to cancel; a quick tap opens the conversation listening, as before.
- **Yes out loud (0.37, approved 2026-12-28):** in a spoken conversation a plain "yes" makes the one change just read back (`SpokenYes`), with the usual checks, receipt and Undo. Never on silence or on more than a yes; several changes at once, merges and words the AI wrote still need a tap.
- **Siri (0.37, asked for 2026-12-28; dropped earlier, now back):** `App/SiriIntents.swift`: Ask Jonas (says the answer within Siri's half minute, kept as a discussion), What needs me and Next meeting (on the device, no AI), Add an action. The device must be unlocked. A change it proposes waits for the user's yes in the app.
- **What I follow (0.37, drawing approved 2026-12-28):** the user's people (`KnowHow.myPeople`; nil: their own team) and, for each project, Everything, My people or Nothing (`ProjectStatus.follow`; nil: everything). Both optional, synced, merged; older files load; an older version that saves drops them. `Follow` decides, on the device, what Work, Today, Questions, Risks, updates, meeting pages and the Inbox show; the user's own work always shows, and so does what holds up their people (a switch, this device). Never what is recorded: summaries, project pages, Find and Ask keep everything, and "N more you don't follow" opens the rest. The AI is told, with the order of the projects, to lead with what's followed (`followText`).
- **Started for you (0.38, drawing approved 2026-12-28):** finished work instead of questions (`Models/Started.swift`, `Services/StartPrompt.swift`, `Views/StartedViews.swift`). After a new meeting's
  summary and project updates, one AI call (`Starter.afterMeeting`, once per meeting, only on what the user follows, at most 4, none with Pause everything) writes tickets, better words for a ticket, messages and
  meetings; they show at the end of the settling and wait on Today. The app checks each: parents, components and keys must be in the export, and only the app says whether the export had one like it. Email it to me,
  Send to, Change it, Drop it; never sent by the app, never put in Jira. Dates that moved stay in the settling. An action with one waiting isn't also asked about on Today. **Add to Jira** (any action's menu and page,
  VoiceOver) does the same for one action: already there, belongs in one with better words, or a new ticket; "Not that one" looks again without it. Data: optional `started` in jobs.json (`WorkBook.started`, last 200,
  the later answer wins between devices, older files load; approved 2026-12-28). Every device should run 0.38: an older one that saves jobs.json drops it. Never in Drive.
- **What can we close? (0.38, drawing approved 2026-12-28):** at the top of Work, on the tap: open actions, questions and risks the user follows, read against up to 25 meetings from the last 45 days
  (`Services/CloseOut.swift`). Looks done needs a meeting at or after the item and a quote really in its record (else words of its own, never in quotes); Out of date; The same thing twice; up to 3 stuck, each with a next step
  kept as Started. Ticked by default, only rows in sight close, one Undo per group. An out-of-date action is `dismissed` = "old". The list itself isn't stored.
- **"Next week" (0.38):** means the Friday of the week after, or the day named with it, and wins over "today" in the same words. Words typed in Edit or said in a chat count from today (`ActionDue.typed`), kept as a date.
  A chat about one action knows the open ones near it and can propose changes to those too (`actionsNear`).
- **The user names projects, not the AI (0.13, 2026-12-25):** a name heard in a meeting makes no page; Today and Projects ask (`NewProjectNames`: Yes, name it; Part of…; No), and
  `StatusUpdater` skips it until then. Actions on a project itself (rename, merge, delete, this is a team, report) are in the … menu beside its name; what's in it stays on the page.
- **Who is talking (0.14, approved 2026-12-25):** voices are told apart on the device (`Services/VoiceEngine.swift`; pyannote segmentation and WeSpeaker embedding, Core ML,
  shipped in `Resources/VoiceModels`, revision and checksums in SOURCE.txt, credits in Settings, Voices; nothing is downloaded; no graphics chip, which iOS refuses with the screen
  off). Only with SpeechAnalyzer (iOS 26, macOS 26). Ten seconds at a time; the sound is let go after. `Models/Voices.swift` holds the rest: `VoiceBook` (which voice is which),
  `namingVoice` ("Voice 2" is replaced in what the AI wrote; a real name being corrected isn't). The live screen asks "Who is this?" after 8 seconds of a new voice; Later puts it
  off. The AI gets a short name before each line (`VoiceLabel.text`), told it can be wrong. **What a voice sounds like** is kept only for people the user turns on, one by one,
  in `KnownVoices` (iCloud Keychain), else in memory until the app closes; guard rule 9: nothing that sends may touch it. **Mac:** Listen to has The call and your microphone
  (`MacMicrophone`, now the default); when the microphone is clearly louder than the call it's the user. **Teams transcripts** (.vtt, `TranscriptFile`): a new meeting, or the words and names of a recorded one, whose
  briefs and notes stay; one Undo. iPhone and iPad can't hear a call on the same device (Apple). Data: optional `Lap.said`, `Meeting.voices` (older files load; approved
  2026-12-25); an older version that saves a meeting drops them. Tuned without real meetings yet: thresholds in `VoiceBook`.
- **Across projects, the Jira page and Maps (0.15, approved 2026-12-25):** Shared capacity's place is **Across projects** (`Models/AcrossProjects.swift`): who two
  projects want within three days, actions from combined meetings nobody put on a project, and the last combined meeting sorted by project; the earlier list opens from it.
  **Jira** is `JiraPlanView` (`Models/JiraPlan.swift`): a sentence, then Roadmap (full width, dates too close to draw apart are one point with a number), To fix, All items;
  import, the query and Send to Jira in the … menu; the advice list is under To fix. **Maps** (`Models/WorkMap.swift`, `Services/MapPrompt.swift`,
  `Views/MapViews.swift`): the organization, or how a piece of work runs, drawn while the AI asks one question at a time. It changes only the map; what it took from meetings stays
  dashed ("sure" false) until the user confirms it, and a guess never moves someone the user placed. Undo takes out only its own change (`WorkMap.merge` with the saved copy as base). The app
  draws it; Mermaid, picture and PDF are for sharing. Calls to the AI only on the user's tap or answer: the map, the talk, areas and people (first name, last initial), and who meets
  with whom or meeting lines and notes about the subject. New `maps.json` (`MapBook`), synced and merged like `knowhow.json`; never sent to Drive.
- **Updates by project, team or person; "Team" (0.15, approved 2026-12-25):** the morning, evening and weekly updates can be seen three ways, with a team filter on project and
  person (`DailyUpdate.View`, `UpdateView.swift`); the week by project with no filter is still the full report. Now holds only work due in the next days; the rest is Coming up or Open, no date.
  An action's owner words are read as people or a group (`Models/OwnerNames.swift`): shared work shows under each person. **Names to check:** one person under two spellings, a first
  name alone, someone in no team. The app only asks; an answer (`MeetingStore.sameName`) corrects actions, risks, teams and the people list as one Undo; "two people" is kept on this device
  (`namesSettled`). On screen a functional area is a **Team** everywhere; code, stored data and prompts keep `FunctionalArea`, `area`. No new saved fields.
- **Questions, ask these first (0.15, approved 2026-12-25):** at most five, each with its reason (`Models/AskFirst.swift`, worked out on the device): tied to a dated milestone, part
  of why a project is at risk, someone who can answer it is in a meeting still ahead today, or more than one project needs it. No reason, no place there. The rest is folded by project, then
  "Asked, waiting to hear" and "Came up in meetings"; nothing is left out. "Ask at 2:00" puts it first in that meeting's brief (`AskAt`, this device only, a day); a brief lists what
  someone coming can answer before other questions.
- **Moving something on Today (0.15.1):** "Move it to" goes to the workday after today, or after the day it's already due (`TodayTalk.nextMove`), and the item is off Today until then
  (`TodayLog.did(leaving:)`, this device), even when nothing else is due.
- **People, once each (0.16, approved 2026-12-26):** `Models/PeopleBook.swift` (on the device) joins the people list, teams, who was at recent meetings and the user's invites into one entry
  a person, with a clean name (`PersonName`: "Reyes, Dana M CTR ORG HQ (USA)" is Dana Reyes; a middle initial isn't someone else). Two addresses are never guessed between: the user picks
  (`AddressSheet`), and that settles it. Schedule it shows who's coming, who else was there, and "Is James the same person as James Myers?" once. `AddPeopleSheet` finds, adds or reads a pasted To
  line (`PastedPeople`); whoever is added is saved. Settings, People is the whole list. Invites with over 30 people give addresses only for people already known; one with no name gives it from
  the address. Saved as before (people.json, `KnowHow.contacts`); addresses still never go to the AI, Drive or a log.
- **Inbox words (0.16):** "Keep" is "Looks right" on an action and "Keep in Maybe" on an idea.
- **Emails never say what wrote them (0.16).**
- **Changes by talking (0.17, approved 2026-12-26):** a conversation can propose a change to anything the app keeps: risks (wording, owner, board, score, project, merge), any line on a project,
  questions, actions (merge), projects (rename, merge), people and roles, teams, terms, notes, meeting names and links (`ChatChange.Kind`, `ChatProposal`, `ChatChanges`). Still only on a tap, each
  with its own receipt and Undo; several show as one list with ticks ("Do all 3"), and the user can put the wording their own way first. A merge (`StatusBook.merged`) keeps everything heard, the worst
  score and whoever has it; the others are remembered in `movedAway` so a later meeting doesn't bring them back; merged actions become duplicates, not deleted. Never from a conversation: deleting
  for good, sending mail, changing Jira, email addresses, the key, voices. By hand: "Merge another into this" in a risk's menu. iPad and Mac: Work, Risks, Change by talking opens beside the board.
  Data: optional `ChatChange.with`, `also`, `owner`, `column` in discussions.json and meeting files (approved; older files load; tested).
- **Colours for red-green colour blindness (0.15, 2026-12-25):** nothing is told by red against green. `Theme.live` is blue; ROAM's Mitigated is blue (`SmokeRiskBlue`, was
  RiskGreen); on track is an outlined mark, at risk filled, off track a solid label.
- **What Jonas has learned (0.18, approved 2026-12-26):** `made.json` (`MadeBook`, 0.21), `learned.json` (`LearnedBook`, `Models/Learned.swift`; synced and merged like `maps.json`, never sent to Drive): thumbs with
  reasons and the piece itself, corrections, settled quick checks, and suggestions kept and not (counted per device). No model is trained. **Thumbs** (`ThumbBar`) go under what the AI wrote (briefs,
  summaries, answers, drafts), for exceptions only; facts keep Looks right and Not right. `styleText` sends the reasons and up to two pieces called great of that kind, as style only; `correctionsText`
  sends what the user said was wrong with that meeting's later calls. "Fix it" opens a conversation that suggests changes; each still needs its tap. **Rules:** a one-to-four-word swap made in 3 places, or 4 ideas
  nobody owns moved to Maybe, is only ever asked about (`RuleIdea`); a yes makes a standing note, so rules go to the AI and Drive as notes do. **Quick checks** (`QuickCheck`): at most three a day on Today, and on the
  project's page: still true (a decision nobody mentioned for 6 weeks on an active project), does this replace it (the status call's "replaces"; the AI never closes the older one). **History**
  (`Models/ItemHistory.swift`): `saveProject` and `StatusBook.apply` remember every date, owner and wording a line had, with the meeting; Undo and Not right take the entry out. It goes to Drive on the project's Doc, and with status calls
  and Ask lookups. Data (approved 2026-12-26; older files load; tested): new `learned.json`; optional `Item.versions`, `mayReplace`, `stillTrueAt` in projects.json. An older version that saves a page drops its history.
- **Haptics (0.19; felt only since 0.30, product owner 2026-12-27):** `Services/TubeDrums.swift` marks what the user did with taps in a drum rhythm (`Drum`; Core Haptics, iPhone only). The sounds were removed; add none back
  without his yes. Only the user's own taps play one, once per tap (`weight`); "Your name was said" is felt during a recording. One switch: Settings, Haptics, on this device. No stored data changed.
- **Follow-ups and Gone quiet (0.20, approved 2026-12-26):** `Quiet.find` (`Models/Quiet.swift`, on the device) lists actions others have, actions the user owes someone and projects that no meeting mentioned for a while (5 days,
  settable; projects 14; not before a due date; nothing older than 60 days). It leans to "it was mentioned", and says plainly that Jonas can't see email. **Write follow-ups for me** (`Services/FollowUps.swift`, off by default) is the one AI call besides
  a meeting brief's first line made without a tap: when Today opens, one call per quiet action others have, at most 3 a day on each device. The draft is a turn in the action's own chat (question starts with `FollowUps.marker`), never exported to Drive, never
  sent by the app. Answered, fine and "never follow up with" are settled keys in `learned.json` (`quiet:`, `never:`); no new stored fields. Mail's outcome goes on the draft, and the count of quiet days starts again.
- **Make something from a project (0.21, approved 2026-12-26):** on a project's page, four things. **Slides** (`MakePrompt.deckRules`, one AI call on the user's tap; for leaders, the team or the customer; one, 4 or 8): each slide keeps the page's
  lines it rests on (`Slide.from`), so every claim opens what was said; dates come from the page (`MakeDate`), never the AI; saved as PowerPoint on the device (`Services/SlideFile.swift`: a plain zip; theme, master and layout are fixed in
  `Resources/Deck/deck-base.json`; XML names there are not hosts, guard exception for that file only). **One page to paste** (`OnePageCard`): a picture for leaders or the team, light or dark, no AI. **How it got here**: only turns in the record, a cause only when a line
  gives it. **Practice**: 5 hard questions asked aloud by a skeptical leader, answered aloud or typed, then how it landed, honestly, never flattery. Wherever there is sound, the wave is `JonasWave`, never plain bars (product owner, 2026-12-26). Data: new `made.json` (`MadeBook`: decks, stories,
  practices; newest 40 of each), synced and merged like `learned.json`; never sent to Google Drive.
- **Jobs, and every new feature with a switch (0.22, approved 2026-12-26):** **Give Jonas a job** (`Services/Jobs.swift`, `JobPrompt.swift`, `Views/JobViews.swift`): the user's own words (answered with lookups) or five ready-made ones: pre-mortem, agenda, what keeps coming up,
  one update for several readers, retrospective. One AI call on the user's tap (own jobs: as many as their lookups need); the app checks the sources itself: a pre-mortem reason, a theme (two meetings or more) or a retrospective point with nothing behind it is dropped, and "5 of 8" is counted on the device. A next
  step opens New action; nothing is added without a tap. **Without asking** (`Alone`, off by default; product rule: never sends, never deletes, never changes a status): confirms dates and other lines heard in 2 meetings, drops word-for-word repeats (its own switch, off). Each is kept in a list with what Undo needs, so it can be undone after a restart, and
  once undone it's never done again to the same thing. Marking a scheduled meeting's action done was there before and keeps its own switch. **Pause** stops everything Jonas does by itself: follow-ups, a meeting brief's first line, automatic briefs, without asking.
  **One conversation per project** (`ThreadPage`): Ask about it opens the newest discussion about the project, with what changed since (on the device). **One-press Record** (`Shared/RecordIntent.swift`, a Control Center control): opens the app, then records; the microphone is never opened out of sight.
  **New features** (`Feature`, Settings): every feature since 0.18 has a switch, its uses, ratings and AI calls, and "Keep it?" once after two weeks. Every later feature goes here too (product owner, 2026-12-26: he evaluates changes and can take them back). Data: new `jobs.json` (`WorkBook`), synced and merged like
  `learned.json`; never sent to Google Drive. Follow-ups and haptics keep their switches per device.
- **Jira triage and the PI plan (0.23, approved 2026-12-26):** `Triage.build` (`Models/Triage.swift`, on the device) sorts open work items into new (made in the last 14 days), older (10 at a time, worst first) and not in the plan. Each gets a suggested High, Medium or Low with its reason: High when open items wait on it, its date is within 14 days (settable), or it's a
  fault in a committed objective; Medium when it's in this PI (without a plan: in a sprint or due within 90 days); else Low. **Age is counted from the day it was made, and never raises a priority**; it only says it's time to decide. The user's priority wins. Answers (`TriageEdits.swift`) go on the Jira change list (new fields Priority, Assignee, Status, PI; the next import drops
  those Jira has), never to Jira; one Undo each. Too many High (more than 1 in 5): one list, strongest first, with where High should stop. Exports need the Priority and Created columns. **PI plan**: read once from pictures, a file or pasted words (`PlanPrompt`), checked by the user before it's used, pictures not kept; objectives match items by the user's word, by words, or
  by their epic. A commitment with nothing in Jira can be proposed as an epic. Data: new `triage.json` (`TriageBook`), optional `JiraItem.priority` and `created` (older files load); With Drive connected, the PI plan, jobs, stories and maps are kept in Docs of their own (`LivingDocs.more`, switch `GoogleDrive.includeWork`, on; product owner 2026-12-26: Drive is better for people other than him); practice, ratings, uses, triage answers and Jira items never go. This replaces "never sent to Google Drive" in 0.15, 0.21 and 0.22 for stories, jobs and maps. No Confluence (product owner, 2026-12-26: upkeep).
- **Your morning, out loud (0.24, approved 2026-12-26):** from Today, in chapters; one voice, statements only, from 0.71 (his ask 2026-12-31: he didn't want to follow who was asking what; two voices before) (`Models/MorningShow.swift`, `Services/MorningPrompt.swift`, `MorningPlayer.swift`, `Views/MorningViews.swift`), with the Jonas wave. Made when it's opened, once a day per device: one AI
  call with the projects' status, what's new since the last workday, the user's top three actions and what went quiet (short names); **today's meetings are added on the device**, never sent for this. Without a key or a connection the same facts are said plainly. 2, 5 or 8 minutes at most, never filled. One voice, Jonas's own or Apple's (the user picks). Plays with the
  phone locked, with the lock screen's and headphones' buttons; the lock screen never names a project. **Never while a microphone is open** (`VoiceTalk.stopAll`, `begin`). Kept in UserDefaults for the day (`morningShow`); no stored data changed. Switch: `Feature.aloud`.
- **Not a risk (0.25, approved 2026-12-26):** the test: a risk hasn't happened yet, might not, and would hurt a date, scope, cost or quality. Any risk has Not a risk (`Views/RiskCheckViews.swift`): Issue or Action (a new action, with the meeting it was heard in), Question (the page's gaps), Dependency (a milestone, and what it holds
  up in `needs`), Just a worry (dropped); an issue can leave a real risk behind. Work, Risks, Clean up checks every open one with one AI call on the user's tap (`RiskChecker.swift`; short names) and suggests; "It is a risk" isn't asked again. Nothing moves without a tap; one Undo each. The status call gets the same test and what the user said weren't risks, from every page
  (`StatusBook.notRiskExamples`), only while the feature is on; the summary still lists every risk it hears, so nothing is lost. Data: optional `ProjectStatus.Moved.became`, `.was` and `Item.riskSaid` in projects.json (older files load; approved 2026-12-26); an older version that saves the page drops them, and may add such a risk again. Switch: `Feature.riskcheck`.
- **A project page to act on (0.26, approved 2026-12-26):** a project's page starts with what needs the user (`ProjectNeeds`: late milestones, ones with no date, actions nobody has; "Back on track?" when the last late one is done), then, on iPad and Mac, the roadmap (`RoadmapCard`: the tracks, with undated milestones in a row of their own), then how it got here
  (`TurningPoints`: decisions, milestones done, dates that moved, the status; at most 12 days, one line until there are three), then the work. A milestone can be marked done, given a date or an owner, reworded, added, or taken off the plan (`Models/Milestones.swift`, `Views/RoadmapViews.swift`). The roadmap is in order, not to scale, so a drag only suggests a date and the user picks it.
  **No stored format changed:** a date is written into the milestone's own words (`MilestoneEdit.dated`), the owner is `Item.roamOwner`, and one taken off is in `movedAway` with `became` "dropped". The status call is told what's done or dropped, and `StatusBook.apply` won't add it again. Switch: `Feature.roadmap`; off, the page is as before, and a milestone's sheet can still mark it done.
- **Ask from anywhere (0.27, approved 2026-12-26):** one Ask button at the bottom right of every page (`Views/AskAnywhere.swift`, put there by `AskSpot` in `PlaceRoutes`); tap to type, hold to talk (also a VoiceOver action), ⌘J. The page stays: a sheet over the lower part on iPhone, the inspector beside it on iPad and Mac (shared with Jira's Talk it through, one at a time).
  `AskAbout.page` says what each page is about; a project's page goes on with its one conversation. Taking the chip off starts one about everything. Closing puts it down as a bar that follows the user; End lets go of it (it stays in Discussions). Pages with a conversation or a bar of their own have no button (`AskAbout.page` returns nil). Not while recording: that screen has its own Ask.
  The AI is told what's on screen (`AppLookup.answer(viewing:)`; people as first name and last initial). No switch (product owner, 2026-12-26). No stored data changed.
- **Asking takes the stage (0.27, approved 2026-12-26):** in Ask, the panel beside a page and an action's chat, the question goes to the top in a plum bubble, the wave and the real lookups show under it (`AppLookup.step`), the answer appears as it's written (`LiveAnswer` keeps out what's only for the app) and nothing moves when it's done
  (`Views/AskingViews.swift`). Send is Stop while it works; what's typed meanwhile waits its turn. An answer under way is kept by question (`AskProgress.going`), so a conversation put down and picked up still shows it. Lists are drawn as lists (`AnswerLines`). No stored data changed.
  Ask sees the whole people list with roles and teams (`list_people`; short names, never an address), may offer team changes when asked who has none (each still needs a tap), and is told when an earlier answer pointed at a card that wasn't there.
- **One list of people (0.27, product owner, 2026-12-26):** `MeetingStore.everyone` (Settings, People: listed, in a team or at a meeting in the last 45 days, and the user) feeds every place that picks someone; never read `people` alone for a picker. A person's sheet and page have their team (`TeamPicks`, `setTeams`); a team's sheet picks from everyone (`PeopleChecklist`). No stored data changed.
- **Select words, ask Jonas (0.28, approved 2026-12-26):** text to read is `ReadingText` (the system's text view, since SwiftUI's Text can't add to the menu): select, then Ask Jonas. `EnvironmentValues.askSelected` says where the words go: the Ask panel about that page (on iPad it sits beside the whole split view, since the inspector is missing on pushed pages) (`AskAnywhere.ask`), the conversation itself, or a recording's own Ask; a sheet closes first (`AskFromSheet`, in `sheetStyle`). Where it's nil, the plain Text is shown.
  The words are kept inside the question (`AskQuote.with`, taken apart by `AskQuote.read`), so no stored data changed. Rows with a menu or a drag aren't selectable; a risk's menu has Ask about this. Not in the desk's Inbox, where selected text would take its keys.
- **Ask fixes (0.27):** a team that isn't on the list yet is made with the same tap (`ChatChange.isNewTeam`); a reply never says to tap when no change could be found (`ChatProposal.withoutTap`); Ask can read the app's own updates (`daily_update`, short names).
- **In the car (0.29, approved 2026-12-26; Apple granted the CarPlay voice-based conversation entitlement 2026-12-27):** `Car/CarScene.swift` (the only file that uses CarPlay) and `Car/CarTalk.swift`, iPhone only, iOS 26.4 and later. Opens listening; quiet ends a turn
  (`CarWords.isFinished`), the answer is spoken, then it listens once more. Morning update, next meeting, what went quiet and practice by button or by name (worked out on the device). **Nothing it says is shown, and it changes nothing**: a proposed change waits for a tap in the conversation, which is
  kept with the others. Never while a meeting records. The wave is drawn as short loops (`CarWave`), since Apple's screen takes pictures only. A car screen is made with at most five states (0.51), so a recording meeting has a screen of its own. The microphone opens through `Microphone.open`, which uses the microphone's own rate, tries again while a car hands it over, and turns what Apple's audio refuses into an error (`CarefulTry`, the app's only Objective-C) instead of a closed app. `VoiceTalk.holdsSound` keeps the car's sound between question and answer. The entitlement is in `project.yml` and needs the capability on the App ID; the upload checks for it.
- **Brief me's purpose (product owner, 2026-12-27):** it gives someone enough understanding of an unfamiliar topic to add value right then; it isn't a recap. What it is and how it works comes first and largest, then where it stands, what to say or ask, and the terms, none of it hidden. When the two styles become one, Understand is the one that stays.
- **Small fixes from the whole-app evaluation (0.29):** Undo shows inside every sheet (`SheetUndo`, in `sheetStyle`); a milestone stands in the column of its week (`TrackLayout`); going through a meeting isn't over while an action has nobody (`nobodyHas`); + in Work adds what's in front of you.
- **Jira from review to email (0.30, approved 2026-12-26):** `Models/JiraReview.swift` turns what's off in Jira into one card at a time (`JiraCard`): a tap answers, on the app's copy. `JiraMail`
  writes the email to the user's Jira administrator (or themself): numbered steps and import files, update files first as a two-item trial. Files carry current values, because an update import may
  reset columns it isn't given. What the import can't do (assignee, status, links) is listed as by hand. The next export shows what went in (`JiraDiff.proof`). Optional `JiraChange.sentAt`,
  `JiraDiff.proof` in jira.json (older files load). The app still never reaches Jira.
- **Bring in old meetings (0.30, approved 2026-12-27):** Find or ask, Bring in old meetings: one file (`OldMeetingsFile`, JSON, kind `jonas-old-meetings`) from another recorder, with words, voices and
  summaries. A long recording is split where it went quiet (5 minutes; 90 seconds after a goodbye; 30 seconds where the calendar has a new meeting), on the device; A stretch with
  hardly any words beside a real meeting is the recorder left on: it stays out unless the user keeps it. Join, Rename, Leave out and Keep it as one are the user's. Meetings keep their dates and the other recorder's summary (`Meeting.cameFrom`, optional; older files load); the same recording always gets the same id, so a file opened twice adds nothing; one Undo
  takes them all out. They're read into project pages only for the projects the user picks (`OldMeetingReader`: a new summary and one status call each, oldest first). Old actions are marked `past`, off
  every list, and old changes don't wait to be confirmed. **Never put a real file of meetings in this repo.**
- **Up to three addresses for a person (0.27, asked for 2026-12-26):** `KnowHow.setAddresses`, the main one first; Jonas writes to the main one and recognizes someone by any of them. Data: optional `Contact.main` in knowhow.json (older files load; an older version that saves it asks which one again). Addresses still never go to the AI or Drive.
- **Today around the meetings (0.31, drawings approved 2026-12-27; replaces the card stack and See all):** `TodayPlan` puts each thing once, under the first meeting today it matters for (a person
  who's coming, or a question it can answer); the rest is ANY TIME. Meetings run down a dotted line: the next with Get ready, two more (three on iPad), then "5 more today, 2 things to bring". One
  item is open at a time; ••• holds what a press and hold did. A meeting that started stays ten minutes as Now. No meetings: the same list, with the project lines. Today never turns into a brief by
  itself. "2 done, 1 for another day" opens to Undo all day: `TodayLog.Line.back` puts a change back after a restart or thirty newer changes, isn't offered once the thing was changed again, and ends
  at midnight (kept in UserDefaults on this device).
- **Record on one device, work on another (0.31, 2026-12-27):** a code each time; devices never find each other by themselves (built and taken out the same day, his call: don't propose it again). Nothing is
  announced until Show on another device is tapped, under a label with no meaning (`nb7k2`). The other device shows the same meeting screen as the recording one (`CompanionDesk`): Brief me (hold to reach back),
  Ask, notes to actions, thumbs, photos and files, speakers, End. Ended there, it goes on to "Did we lose anything?" when the summary arrives by iCloud, and the recording device goes back to Today
  (`endFromAfar`). `finish` tells followers it's over. Follow a meeting sits under Record in the iPad and Mac sidebar, and in Meetings on iPhone; `JoinCard` joins on the fourth digit. Notes that waited through a drop never land in another meeting (`Ended.unsent`).
- **People where the work is (0.31, his yes 2026-12-27):** a person's circle opens their page from an action, a project's next steps or a question (`PersonFace`, `openPerson`); in a sheet it's only a picture. On
  iPhone the People list isn't on Projects any more: Ask or find and Settings have it, for upkeep.
- **After the reviewers' second look (0.31, his yes 2026-12-27):** Ready names its meeting on iPhone; a question's tick belongs to one meeting (`AskedHere`; a later one the same day says "Asked at
  9:05"); what the user owes late is orange too; while a meeting records the thumbs are two small icons on the "What this is" line (`QuickThumbs`: a tap fills it, a second takes it back, nothing opens; the saved brief offers "What was off?"); "Open a new export" is on the Jira page itself; Teams or Mail is kept for each person (`TellWay`).
- **Telling people, See all, the line by date, record first (0.31, five drawings approved 2026-12-27):** once the changes are right, `TellAfter` lists who they touch with the words ready
  (`TellList`; the user presses Send); "Ask me on Today" keeps them three days on this device (`TellLater`, UserDefaults). Changing someone else's action offers to tell them in the yellow bar. `PicLine.places` spaces a project's line by date, with a break before a far one. A new person records at once; `KeySheet` asks for the key, and says who
  receives what, at the first Brief me or Ask; `Starters` asks about reminders and words on Today after the first meeting.
- **Explain my work (0.32, drawings approved 2026-12-27 and 2026-12-28):** one interview for the organization, teams and projects (`Models/MyWork.swift`,
  `Services/MyWorkEdits.swift`, `ExplainPrompt.swift`, `Views/ExplainWorkView.swift`); it replaces Maps in the menus, and the process maps are its "How work runs" row.
  The questions are worked out on the device from what's missing, so a tapped answer needs no AI; only spoken or typed words go (names short, with teams, who
  works for whom, projects, their lead, people and next steps). Being on a team isn't working for its lead until the user says so (dashed). An answer lands where
  it belongs (maps.json, knowhow.json, projects.json) as one Undo. `WorkDrawing` is the one picture the screen, PNG, PDF, PowerPoint (`SlideFile.page`: connectors tied to
  the boxes) and Mermaid are made from. Start over clears only who works for whom. Data: optional `ProjectStatus.lead` (projects.json; "" = nobody yet, nil = not
  said; older files load; approved 2026-12-28): short name to the AI with that project, full name in its Drive Doc; an older version that saves a page drops it.
- **Every screen as in the approved picture (0.31, product owner 2026-12-27):** the "Jonas, the whole app" picture is the measure for every screen; where another note here says otherwise about looks or
  places, the picture wins. Four places: Today, Meetings, Projects, Work, with Ask or find on every page and Record. Shared pieces: `Views/Picture.swift` (`Theme.Pic` sizes). Today is one card at a time
  (`TodayCard`); the brief before a meeting is `ReadyPage`; the live screen is always dark and keeps Brief me's rule (it explains the topic; asked of you first); after a meeting, `SettleView`; telling
  someone about a change, `TellPanel` (Mail or Teams, the user presses Send); Share, `ShareView` with `ShareWords` (words written on the device; the customer's leave out status, risks, people and why).
  A new person's first screen is the meeting screen itself with a sample brief (`SetupView`, the same `BriefView`), so the two can't drift apart (product owner, 2026-12-27).
  Jira's bars (`JiraBars`) run from an item's start to its end (`JiraItem.targetStart`, optional in jira.json, read from Target start or Start date; asked for by the product owner 2026-12-27); a blank start is drawn as the weeks before it's due, fading in; everything else about Jira is behind More in Jira. An answer may carry one exact quote on lines starting
  with "> " (`AnswerLines.quote`). **Settings** (`SettingsHome.swift`): what's wrong first, five groups with their switches, a search; a sheet on iPhone, a page on iPad and Mac; opened from Ask or find and
  the sidebar's menu. The New features page and "Keep it?" are gone: what was tried since 0.18 is always on, except Without asking, follow-ups and haptics, and Pause stays. If something should look
  different from an approved picture, show a new picture first.
- **Put it on my calendar (0.39, approved 2026-12-28; replaces "the app never picks a time or touches the calendar" in the 0.9.1 and 0.10 notes):** meeting details in an
  action's chat, in Started for you and in Schedule it open Apple's own event form (`Services/PutOnCalendar.swift`; Mac: an .ics file the calendar app opens), filled in with title,
  length, agenda, repeats and the first time open on the user's calendar (`Models/OpenTime.swift`: workdays 9 to 5, or the day and time the user said). The user adds it; the app never
  saves an event. It starts on the calendar most of their meetings are on. Apple lets no app fill in invitees, so known addresses are copied to paste. Email it to me stays. An action's chat
  can also change the other open actions near it. Data: optional `MailDraft.repeats` and `when` (older files load; tested). Guard rule 4 allows the calendar in that file too.
- **Reports (0.39, drawing approved 2026-12-28):** the Updates page is now Reports: "Your own" (ask in words) beside Morning, Evening, Weekly, 2 weeks, Leaders and One line, which are as they were.
  A request takes two AI calls (`Services/ReportWriter.swift`): one turns the words into dates, projects, people and sections, checked against the app's own lists and shown as chips; the app then gathers
  only those records and the second writes the sections. The app itself says when it heard nothing about someone. Copy, Email, Change it, Keep it: `KeptReport` in jobs.json (words, how often; never what
  it said), written fresh each time; one that's due is a card on Today; nothing runs by itself and nothing is sent. Data (approved 2026-12-28; older files load; tested): `WorkBook.reports`, and optional
  `ActionItem.doneAt`, the day it was marked done, set only in `updateAction`. An older version that saves the meeting or jobs.json drops these.
- **From risk to done (0.40, drawing approved 2026-12-28):** a risk opens to its story (`Models/RiskTrail.swift`, `Views/RiskStoryViews.swift`): heard, met, decided, its actions, its ticket, work done, over;
  only steps it really had are shown. What belongs to it is kept on the risk (`Item.links`, optional in projects.json; older pages load; approved 2026-12-28): found by the call after a meeting's summary
  ("links"), or on a tap ("Work out the next step", `Services/RiskSteps.swift`, one AI call), or added by the user; "Not part of this risk" stands on every device. The AI writes the smallest step (message or
  ticket before a meeting), kept as `Started.riskID`. A ticket's status is what the last Jira export says. When everything on it is done the user is asked whether it's over; it never closes itself. Work, Risks
  lists them by where they stand (needs a next step, moving, accepted); the board by who has them, with dragging, is in Filter. An older version that saves a page drops the links.
- **Plan backwards (0.41, drawing approved 2026-12-28):** from a project's milestones, the user picks what has to be ready and by when. One AI call (`Services/BackPlanPrompt.swift`) says the steps, how many
  working days each takes, where that came from (said, Jira, its guess) and what waits on what, and asks at most three things it can't find; the app works out every date (`Models/BackPlan.swift`; weekends out,
  holidays unknown), says when it doesn't fit and offers to move the goal, shorten a step or ask for another way. Nothing changes until Use these dates: milestones take their end in their words as before and
  optional `Item.startsAt`, `days`, `daysFrom` (projects.json; older pages load; approved 2026-12-28), new steps join the plan, waits are kept as the user's yes, and linked Jira items get Target start and end on
  the list the user emails. One Undo.
- **Talking uses the dictation model (0.41):** on iOS and macOS 26 and later, talking to Jonas (Ask, practice, notes said out loud) uses Apple's `DictationTranscriber` with up to 100 names and words from the
  user's people, projects and glossary (`ModernEngine.terms`), because `SpeechTranscriber`, which meetings use, takes none (Apple). Anything that fails falls back to the meeting model. On the device, as before.
- **The portfolio's order (0.41, drawing approved 2026-12-28):** a second order of projects beside the user's own (Projects, Set order, The portfolio's), with who set it and when. The user's own still runs Today, Work,
  the sidebar and what's suggested first; the portfolio's orders the Leaders update and is told to the AI as leadership's. Projects shows both side by side, and one card when a project near the top for the
  portfolio is well down the user's list with something waiting on them ("That's right" settles that gap). Data (approved 2026-12-28; older files load): `RankFile.portfolio`, `portfolioAt`, `portfolioBy`,
  `portfolioFine` in ranking.json. An older version that saves the ranking drops these. Like the user's order, it never goes to Drive.
- **Words that need no explaining (0.41, product owner, 2026-12-28):** on screen a risk stands at Nobody has it, Someone has it, Made smaller, Living with it or It's over (`RiskBoard.Column.plain`), each with one
  line saying what it means and the ROAM word (`meaning`) where it's chosen. `words` (Owned, Mitigated...) stays for the AI, Drive and what's stored. A risk with a name on it counts as Someone has it even when
  its column was never set (`Item.column`); use that, never the stored value, to count or sort. Prefer a plain word over a term with an info button anywhere in the app.
- **A risk two projects share (0.42, approved 2026-12-28):** the same words from the same meeting on two pages show once in Work, Risks, with both names (`Models/SharedRisks.swift`, worked out on the device);
  each page still has it. The user's changes to one (`editRisk`, wording, its story) go to both as one Undo. "They're separate" keeps them apart (optional `Item.apart` in projects.json; older pages load).
- **Sort into teams (0.43, drawing approved 2026-12-28):** People, Sort: pick a team, tap everyone on it, one button and one Undo (`Models/TeamSort.swift`, `Views/TeamSortViews.swift`). Guesses are worked out on
  the device with their reason: work of one team, or 3 or more small meetings with one team's lead. "They aren't on my teams" is kept as a settled answer (`never:team:` in learned.json, synced, never ages) and
  folds them away. The Undo bar keeps clear of a panel beside the page (`UndoCenter.panels`).
- **Return and Shift-Return (0.43):** in every box that sends, Return sends and Shift-Return starts a new line (`ReturnSends.swift`; the only way to do it, never a bare onSubmit on a box with several lines).
- **A chat does what it says (0.43):** a chat can propose a new project (`new_project`, done before anything moved into it in the same reply), move any line on a page (`risk_move`) and move a question (`question_move`).
  A reply that says it made a change with no card and no receipt gets "Nothing has changed yet" under it (`ChatProposal.claimsChange`).
- **An action's place (0.43):** a new due date takes that one action out of the user's stored order, so it lands where it now belongs; the rest stays. A chat can move one first, last, above or below another (`action_order`).
- **For a whole team (0.44, drawing and saved data approved 2026-12-28):** an action's `project` or a meeting's `project` can hold a team's name, and the team's own page (`KnowHow.isTeam`) holds its risks, dates and
  questions; no new field (`Models/WholeTeam.swift`, `Views/WholeTeamViews.swift`). A planning meeting, or one over several projects, asks once per series on its page; after that every meeting of the series takes the
  team before its summary is written. The summary call then lists up to 6 projects and puts each action on a project or the team (sixth field); the status call keeps the team's page to what belongs to no single project.
  "Who is it for?" moves an action, risk, date or question; a chat can too. The team's page shows its own work, then its work on every project in the user's order, and opens a report ready to ask. Renaming a team
  renames its page.
- **A calendar file for Outlook (0.44, approved 2026-12-28):** "Email it to me" on a meeting attaches an .ics file (`EventFile`, `PutOnCalendar.file`) to the email to the user's own work address, so Outlook opens it
  filled in. No invitee is in the file; their addresses are in the email, to paste.
- **Jira, worked out (0.45, drawing and saved data approved 2026-12-28):** the review brings the fix, not just the gap. `JiraGaps.find` (`Models/JiraFix.swift`, on the device) finds 14 kinds: no criteria, no dates,
  another team's work inside, epics with no initiative, too much in a sprint, twins, too big, old, priority, finished epics, risks with no ticket; a meeting shows the rest (status, decision, blocker). Opening one makes
  one AI call (`JiraFixPrompt`, `JiraFixer.work`); after a meeting about a project in Jira, and when the review opens, one call sets up to 6 new meetings against Jira (`listen`). Every edit is checked against the
  export (items, teams, statuses, link types, sprints, days); what doesn't hold is dropped. A number nobody said becomes a question, sent with the Tell panel. Using one goes on the change list with one Undo; "It's fine as
  it is" holds until the item changes (`JiraFix.basis`). Kept in jira.json (`fixes`, `heardFrom`, optional; older files load; an older version that saves the book drops them and they're worked out again). Five a day,
  then Keep going. Settings, Features, Jira, worked out, turns it off and the earlier advice comes back.
- **End of sprint reports (0.46, drawing 30 approved 2026-12-28):** Reports, End of sprint. An export only says how things are now, so the app keeps each sprint's tickets from its first days (`SprintList.planned`, on the
  user's tap) and as it ended (`closing`); the user says once when a sprint starts and how long it is (`SprintSetup`). Counts are worked out on the device (`Models/Sprints.swift`); the words are one AI call for each
  project (`SprintPrompt`, `SprintWriter`): its tickets, the PI plan, the page, answers, and the meetings in those days. What nobody said becomes a question with taps for answers. Sections are set once for every project. A line
  the user wrote stays when the rest is written again. Copy, Word (`DocxFile`), Share. Today asks at a sprint's start and end. Data: optional `WorkBook.sprints`, `sprintSetup` in jobs.json (older files load; tested);
  drafts stay on the device. Never to Drive.
- **One after another (0.47, drawing 31 approved 2026-12-28, after two reviewers argued it):** on a project's page the work is LATE, then NEXT (`StepRun.order`), each row with a tick. The order is frozen when details open or a row is
  ticked (`StepRunner`), and marking done, taking off the plan or moving to another project goes on to the next; a date, owner, team or words stays put. The button rests for half a second; Undo brings the item back into the details;
  after the last one, what's done and still late. "Marked on track, but 3 dates have passed" with Change status. Late dates are one mark on the line. Orange means late, and nothing else. No swipe. No stored data changed.
- **Today's brief and the end of a page (0.48):** under Today's headline, a few sentences from the records (`TodayTalk.brief`): why, its dates, the other projects, what changed since yesterday, the next meeting. No AI call. On iPhone the Ask bar
  lies over the pages and each page keeps room for it (`RoomForBar`); an inset on the NavigationStack doesn't reach the pages in it, so never go back to one.
- **Today, worked through (0.49, approved 2026-12-29, drawings 32 to 37):** Jonas joins what's known about one thing (action, question, risk, date, ticket) into a `Matter` with one next step (`Models/DayBook.swift`), at most 5, and follows it until it's finished. One AI call (`DayPrompt`,
  `DayWorker`) in the evening, in the morning only when something is new, never within 45 minutes of the last try, at most 4 a day on a device; after a recorded meeting a small call says which of the user's questions it answered. Only what the user follows is sent or shown. Everything that comes back is
  checked: handles, days, people, Jira items, and which one thing a choice changes (`Choice.ref`, never a guess). **Today** (`Views/TodayDayView.swift`) has three orders (`DayMoment`): morning ("Where you left things"), between meetings, evening ("Before you stop", with "Done for today"). IF SOMEONE ASKS is a line to
  say for each followed project that's late, at risk or waiting on the user. Each meeting shows one question; ticking questions is in its brief. "Everything else" holds the other cards. A matter opened (`MatterPage`, a page on iPhone, beside Today on iPad and Mac): choose, what isn't known yet, what the button does, who needs
  to know, Jira now and new, HOW I GOT HERE, Same thing?, Details for the team. "Not today" on three days asks what to do with it. "I sent this" on a report keeps what people were told, so Jonas says when it stops being true. Nothing is sent or changed without a tap; each is one Undo.
  **Jira, now and new** (`NowNew`, `NowNewView`): wherever Jonas suggests a change, what Jira has now is crossed out, or BLANK, with the new value under it. Data: jobs.json gains `days`, `matters`, `told`, `answers` (missing fields read as defaults; merged; never to Drive; a meeting deleted for good takes what came from it).
- **Talk an action through (0.50, approved 2026-12-29, drawing 38):** each action can have a `TalkSheet` (`Models/WorkSheet.swift`, `Services/WorkSheetPrompt.swift`, `SheetWorker.swift`, `Views/SheetViews.swift`): what's known and from whom, what's only assumed, what's missing and who could say, the dates, what done
  looks like, and what Jira should say (now and new). Made in one AI call when the user opens it (one person's actions together, 8 at most), then filled in by talking: Jonas asks one question at a time, with short answers to tap. People, dates and Jira items must be in the records. **What to ask someone** (`AskPersonPage`): everything only
  they can say, across all actions; ask it in the next meeting with them (`Open.askIn`, so the device that records knows) or write one message; what they answered there fills the sheets once the user says it's right. Undo takes back only what that change added (`TalkSheet.without`). Data: jobs.json gains `sheets` (missing reads as none; merged; never to
  Drive; a sheet goes when its meeting, or one it rests on, is deleted for good).
- **Select across lines (0.51, asked for 2026-12-29):** text to read is one system text view (`ReadingDoc`, `ReadingPart` in `Views/ReadingText.swift`), so a selection runs across lines and a brief's
  sections; VoiceOver still reads it a paragraph at a time. Use it for any new page with more than one line to read. On iPhone, Settings opens from a gear on Today. No stored data changed.
- **Give Jonas something (0.52, approved 2026-12-29):** an email, photo, file or pasted words is read like a meeting (`Models/Given.swift`, `Models/EmailText.swift`, `Services/GivenReader.swift`,
  `Views/GiveViews.swift`): the + in the Ask bar, or dropped anywhere on iPad and Mac. Kept as a record beside the meetings (optional `Meeting.given`; older files load; an older version shows it as a
  meeting), so the summary, project changes, settling, sources and Undo are the meeting's own. One extra AI call takes the words out of a picture or file; a word it can't read is asked (`Given.Unsure`),
  never guessed, before anything is worked out. It keeps the day it was written, so a newer meeting still wins. Email addresses are taken out of its words. **The email, picture or file never goes to Google Drive**, only
  what was found. Nothing is saved or sent before Read it. The Share button (an app extension) needs its App ID first. **Where a date came from** (`HistorySheet`): the date crossed out and now, each meeting, email
  or photo that said it, and what waits on it.
- **Old meetings from Teams (0.52, approved 2026-12-29, drawing 41):** Bring in old meetings takes several Word or .vtt transcripts at once (`Services/DocxFile.swift` reads the .docx on the device; `Models/TeamsFile.swift` knows Teams' two layouts).
  The day comes from the file, else from words like "tomorrow, December 30", else the user is asked. People are matched to the list; a first name alone is asked, never guessed; nothing about a person is kept until Bring them in.
  A meeting already in Jonas isn't added twice, only its names and photos. **People's photos** (`Services/PersonPhotos.swift`): one 240-pixel picture each, `person-<hash of the name>.jpg` in Attachments, from a transcript or the person's page; Teams' drawn initials are left out.
  They follow a corrected name, go with a removed person, and never go to the AI, Drive or another person's device (guard rule 10). No JSON changed; an older version ignores them.
- **Note this (0.53, approved 2026-12-29, drawing 42):** a button between Brief me and Ask writes the comment for the ticket being talked about (`Models/MeetingItems.swift`, `Services/NotePrompt.swift`, `Views/NoteViews.swift`):
  the decision, one to four lines, and what nobody said, as a question to ask. "No decision recorded" offers Approved, Denied, Held; a decision is never guessed, and quoted words are checked against the transcript on the device. It doesn't close the lap.
  The agenda comes from a photo or PDF (one AI call, `AgendaPrompt`), pasted words or an invite that lists two or more numbers (both read on the device), or it's typed; given ahead it syncs like the meetings, one `agenda-<hash>.json` each (`MeetingStore+Agendas.swift`; asked for 2026-12-29; the later change wins; removed a week after), and whichever device records takes it, also when it arrives after recording began. `AgendaFollow` works out the item on the device: a number or most of a title said,
  never a list being read out, and a passing mention only when it's repeated. The other device has the same buttons over the link. Afterward `ItemNotesView` comes before the settling: every note, the items with none, email or copy. Nothing reaches Jira.
  Data: optional `Meeting.items` (`MeetingItem`, `ItemNote`; older files load; tested; approved with the drawing). Notes go to Drive with the meeting's record (approved 2026-12-29). An older version that saves the meeting drops them.
- **Refresh Today (0.54, approved 2026-12-29, drawing 43):** pull down and let go (⌘R on a keyboard and the Mac; a VoiceOver action). The wave stretches, rings and lights a dot for each step done (`Views/PullWave.swift`); the words say exactly what he's doing when that's known (`RefreshWords`: "Comparing notes from Orion sync"; never something this refresh doesn't read), and a playful one only for what's left of the wait (`BusyWords`).
  It reads iCloud's files and the calendar again; the AI works the day through only when there's something it hasn't read (`hasNewForDay`). A long think goes on under the title. Still with Reduce Motion. No stored data changed.
- **Today after the argument (0.54, drawing 45, approved 2026-12-29):** rules in `Models/TodayNow.swift` (tested), the store's part in `Services/TodayMoves.swift`, the page in `Views/TodayDayView.swift`.
  One matter, its button the real next step (`NextMove`; a new date also says who still has to hear), Not today, Why; then the next meeting, one line if someone asks (`StandLine`), and one row
  for the rest that says what's due today (`MoreLine`). iPad and Mac: the next meeting beside it, replaced by Why or a row. Ten minutes before a meeting (iPhone) the meeting is on top, never while
  recording. Someone invited today who'd know, in a meeting about that project: the question goes there and the matter comes back after it. Evening: "You can stop" only when it's true (`StopLine`); at most
  three checks, answerable tonight, chosen once and never refilled (`EveningCheck`). One count for the page and its number (`DayList`). A status not known is a dotted ring, never a check (`LevelMark`).
  Nothing Today could do was removed: `docs/feature-map.md`. How Today is doing (`TodayUse`) is counted in jobs.json with the other uses, as numbers only, on the user's devices, never sent. No stored shape changed.
- **Meetings (0.55, drawing 48, approved 2026-12-29):** `Views/MeetingsView.swift`, `Models/MeetingFind.swift`. The next meeting, then a list by day with no cards; a row says its project, who was there and
  what's the user's own ("2 yours"), and one line that isn't a date or a blank (`MeetingLine`). The bar there finds a meeting by who, what and about when (`MeetingQuery`: "early dec", "last week", "three weeks ago"), all
  matches with the sentence, on the device; Ask Jonas and Look everywhere are lines in it. A calendar goes to a day. One menu for a project, a series or what was given. iPad and Mac with room: the whole meeting beside the
  list (`MeetingDetailView.beside`), the next meeting always in sight. Invited people and projects now count in every search (`MeetingSearch.haystack`).
- **Decision log (0.55, drawing 47, approved 2026-12-29):** `Models/DecisionLog.swift`, `Services/DecisionPrompt.swift`, `Views/DecisionViews.swift`. Eight kinds plus Small calls. The words stay in the meeting's record;
  kind, who, why and what replaced it are optional `Meeting.decided` (`DecisionNote`, by the words' key; older files load; an older version that saves a meeting drops them). The AI sorts a meeting's own after its
  summary, and a page's older ones once, 40 at a time, when its log is first opened (text of the decisions only). A sure replacement is marked and can be taken back; an unsure one is asked once. What the user said
  is never changed by the AI. A replaced decision, or one that isn't one, no longer goes to briefs and other AI calls (`standingDecisions`).
- **Projects (0.56, drawings 52 and 53 A, approved 2026-12-29):** its one job is to show where work is stuck across every project, the one thing to push and who can move it. `Models/Push.swift` picks it on the device:
  a late step others wait on (confirmed links only), one due in two weeks nobody has, or outside help asked for lately; never something unsaid for 30 days. Not sure: it asks one question instead (`maybeStuck`). Today and
  Projects share the pick (`MeetingStore.pushing`, first in `liveMatters`), and what's done with it is a `MatterMark` like any other; written to, it's theirs for two working days. `ProjectStand` is the one honest line and mark
  for a project, the same in the sidebar; quiet for 10 days is "Not enough known", never a tick. The soft plum (`Theme.push`) is only behind that one thing. No stored data changed.
- **Alfred (0.54.1; this version, "g050", approved by the product owner 2027-01-01, from 0.79):** the voice for everything said out loud, and the only name it has. The stock Kokoro v1.0 model and a voice pack
  (`g050_pack.f32`, bm_lewis 0.80 and bm_daniel 0.20), both on the device. From 0.81 each topic is said in one go (`flow`, up to 300 sounds), with the pack's row for its length (`AlfredVoice.row`), once, at `voice.json`'s `speed` (1.24, about 200 words a minute; he chose both by ear) times the user's pace;
  the voice's own pauses inside a topic, 1 s between topics (0.81: a blank line in what's read is a new topic, so anything that reads a brief keeps its topics apart with one); 5 more steps on the last sound so a final M or P is whole. Plain reading only: nothing is reworded to be spoken, and no pace changes inside a brief (he turned that down). Use the full-precision model only: the smaller
  ones break the sound. Settings, Voice can make the approved sample beside its recording. Every number lives in `Resources/JonasVoice/voice.json` and the files it names. The model (326 MB) isn't in the repo:
  `scripts/voice/get_model.sh` makes and checks it in the TestFlight workflow; without it Apple's voice speaks. `Models/VoiceShaping.swift` is the kit's steps after the model, tested against the kit's numbers.
  ONNX Runtime (MIT) runs it on iPhone, iPad and, from 0.72, Mac (`App/AlfredEngine.m`; Apple and Intel chips, one library in the app's own Frameworks folder), from Microsoft's NuGet package, checked by `scripts/voice/get_engine.sh`. Nothing is sent. Real names never go in the voice files here.
- **Every page is a conversation (0.82, drawings 102 and 103, approved by the product owner 2027-01-01):** on iPhone a page that holds its content in `TalkScroll` (`Views/TalkPage.swift`) has its own part of the one conversation under it, by its
  name (`AskAbout.place` for the first pages, else its project, person or meeting); there's no sheet there. iPad and Mac keep it beside the page. Nothing new is saved: a page shows the turns kept with its key, and a project's page
  also what was asked elsewhere about it alone (`OneTalk.also`). `AskAnywhere.owner` is the page that takes what's asked. Tiles are for things to pick from; actions, risks and questions stay lines. The up arrow sits half way down the right edge
  and the down arrow in the middle over the box, each from two thumb swipes away (`TalkSpot`). No microphone in the box: hold it to talk (`HoldBox`, `AskField`), or + then Talk to Jonas.
- **Deleting any report (0.80, product owner 2027-01-01):** every report, ready-made ones too, has Delete in the … beside it. A deleted ready-made one is a mark (`nostarter:` in jobs.json's existing marks), so it's gone on every
  device; "Bring back the ready-made ones I deleted" undoes it later. On iPhone a place's first page isn't drawn again by a tap on another tab (`StillPage`).
- **Alfred reads briefs (0.69, his go 2026-12-30):** any brief, from its words, the way the kit's say.py does it: `VoiceWriting` (text and numbers), `VoiceSounds` (British sounds from misaki's lists, the user's words
  first), `VoicePieces` (a sentence at a time, pauses), then the model and `VoiceShaping`. Every number and file name is in `voice.json`. `VoiceTextTests` holds it to the kit's own output; change the kit first, then the fixtures.
  A word on no list is guessed by espeak-ng (GPL 3, built by `scripts/voice/get_guess.sh`), behind `WordGuesser`: **only for the product owner's own devices. Swap it in `WordGuess.swift` before anyone else gets the app, TestFlight
  testers included.** Guessed words show in Settings, never saved or sent. Until 0.71 a choice, Apple's voice first. It covers briefs into headphones,
  the brief before a meeting, Today out loud and, from 0.71, the morning (made a few lines ahead); missing, failing or short of memory (`AlfredMaker.hasRoom`, so a recording is never at risk), Apple's voice reads. Never through the speaker while a meeting records.
- **One thread per thing (0.70, drawings 76, 77 and 78, approved 2026-12-30 with what they save; from 0.70):** `threads.json` (`Models/ThreadBook.swift`, synced and merged like `knowhow.json`) says which action, page line,
  question and ticket are the same work, the four links (blocks, parent, relates, answers), how each date is known (said, worked out, set by the user, from Jira) and what the user owes Jira. It only points at the other files, so an
  earlier version loses nothing. Only a confirmed link blocks; a refused one stays away; a worked-out date is never late; the user's date is never moved. `Models/ThreadImport.swift`: an import moves the dates that follow a ticket (with it,
  one Undo) and everything that doesn't fit is a question (`importNews`), never a change. A ticket missing from an export never counts as finished.
  The page for one thing (0.71, `Views/ThingViews.swift`, `Models/ThingStory.swift`): something that shares its words is asked about ("Part of this?"), never joined by itself; a no is remembered. "If it's done" lists everything that would
  change, ticked, one Undo; a ticket goes on the Jira change list. A date from words like "next week" is "worked out"; a day somebody named is "said".
- **One voice (0.71, his ask 2026-12-31):** everything said out loud is Alfred where it's in the build (`AlfredMaker.isWanted`): answers and Listen (`VoiceTalk`, a sentence at a time), briefs, the morning, practice and the
  car. Oliver, Apple's, is the only other choice, for now (`AppSettings.oliver`); the list of Apple's voices is gone. Apple's voice still steps in when Jonas's can't be made. The Mac has him too from 0.72 (his ask 2026-12-31).
- **Notices and Discard (0.72, his report 2026-12-31):** no notice starts a recording by itself; a meeting's reminder opens the app and asks, Start recording or Not now (0.73, his ask) (`ReminderNotificationHandler.tapped`); "Due today" opens Today, any other just opens the app. A new notice needs its own case there.
  Discard closes the screen at the tap and doesn't wait for the last words (`stop(throwAway:)`).
- **Found by walking the Mac app with him (0.73, 2026-12-31):** a settings page opened from a page goes on the path (`PageLink`, `ShownPage`), or the sidebar can't take it away on the Mac; use it, not `NavigationLink { }`, on any page beside
  the sidebar. Forms are `.grouped` on the Mac. Jonas never says "No meetings today" when it can't see the calendar (`CalendarAsk`), and Settings calls working only what's on. The sidebar marks a project the way Today does (`ProjectStand`).
  On the Mac the pages share one stack that going somewhere empties (`NewStack`): a stack swapped for another with a page open on it stays on the screen. The user's own name is said as "you" (`ToYou`, in `store.named`), never in words
  they'll send; a device that doesn't have their name says so in Settings. The name goes to the user's other devices as a mark in jobs.json (`SharedName`, approved 2026-12-31; the latest wins; older versions keep it). Today is worked through once each new day, new things or not (one AI call; "only when something's new" still turns it off). A day ahead carries its date (`Push.ahead`). From 0.84 answers go the same way (`SharedAnswers`): "That's right" under what Jonas joined or placed, names settled, gaps that are fine, meetings nobody recorded and "Done for today", so one answered on a device isn't asked again on another.
- **One answer everywhere (0.74, drawing 83, approved 2026-12-31):** something needs the user when only they can do the next step, and that's what Today lists. `MeetingStore.needed()` (`Services/NeedsYou.swift`) says it for the
  sidebar, Projects and Work; never work it out a second way. Projects is one list in the user's order with the one to push opened over it; what two projects want at once is in Change the order; the chain and what it beat are behind
  "Why this one". Words: Check (not Approve) where a tap opens the changes, Write nudge (Jonas never sends), Mark handled, Also needs you, No owner heard yet. On iPad and Mac Settings is beside the sidebar's button and nowhere else.
- **One conversation (0.75, drawing 84, approved 2026-12-31):** `Models/OneTalk.swift`. The same conversation on every page and device: each day's (`TodayThread.shared`) and the ones about one action, read as one, opening where it was left. Each part keeps what it was about and the device it was said on
  (optional `Turn.aboutKey`, `aboutTitle`, `aboutScope`, `device` in discussions.json; older files load); names at the top show one subject, with that project's conversations from before. A question is taken as about the page on screen, said over the box, and looks everywhere. Closing never ends it. Older conversations stay in Everything you asked.
- **Today after a meeting (0.75, approved 2026-12-31):** when the user has gone through a meeting (or 30 minutes after it), one small AI call sends only that meeting and the projects it touched, and gets back only what changed on Today (`DayUpdate`, `DayWorker.updateIfReady`). Meetings close together go in one call; one that changed nothing makes no call.
  Everything is read again only in the morning, in the evening, when Jira is new, or on the reload button. Saved in jobs.json: `DayRun.updatedAt`, `updatedAfter`, `covered`, `Matter.at` (optional; older files load). Usage counts it apart ("Today, updated after a meeting").
- **It keeps going in another app (0.57, his ask 2026-12-30):** `Services/KeepGoing.swift` holds iOS to what the page says, for What can we close? and what's made in Work: iOS's own continued task from iOS 26 (shown with its
  progress, and the user can stop it), about half a minute before that. A plain notice says it's ready, never what's in it, only if notices are already allowed. Cut off anyway, What can we close? tries once more when Jonas is open.
  `JonasWave` (thinking) is for the AI working; `PicWave` is for the voices in a meeting. `Theme.voices` has its own light colours.
- **Who a new voice probably is (0.58, drawing 54 approved 2026-12-30):** `Models/VoiceGuess.swift`, on the device, from what people say: their own name, called on and answering, thanked right after, the only one left on the invite.
  It's asked ("Is this Priya?") with the reason, never decided; one clue is enough only for their own name or with the person on the invite too; two that disagree ask "Priya or Kim?". Live it shows for 20 seconds over the end of the brief
  (iPad and Mac: top of the right side), then waits in the menu and on the meeting's page; a voice with no clue never shows there. No is kept on this device (`VoiceNo`, UserDefaults). An unknown voice's sound is never kept from one meeting to the next. No stored data changed.
- **A question (0.58):** everyone listed under "Don't know yet? Ask" can be asked. Not mine to ask chooses who should: the message is written (`Tell.yourQuestion`), the user sends it, and the question waits with the asked ones. Not needed drops it.
- **Gone quiet (0.59, drawing 55 approved 2026-12-30):** first on What can we close?: open actions, questions, dates and risks nobody has said in 60 days (30, 60 or 90, this device), by the meeting that said them last (`Models/GoneQuiet.swift`, on the device).
  Set aside, never called done: actions `dismissed == "aside"`, lines closed with `Item.asideAt`, questions not needed with `GapState.asideAt` (both optional in projects.json; older pages load). Never in reports, "done" lists or the AI's list of what not to ask.
  A later meeting that brings one up brings it back. Kept open: a date ahead, something waits on it, a serious risk, asked and waiting, being worked on. One tap sets all aside, also ones not looked at (his yes); one Undo, and a list to bring any back.
  An older version that saves a page drops `asideAt`: the line then reads as done. Every device should run 0.59.
- **Clues from earlier meetings (0.60, drawing 56 approved 2026-12-30):** `Models/VoiceHistory.swift`, words only, on the device: who usually speaks in this series (2 or more of the last 4) and whose action
  the voice says they did. They back up a clue from the meeting itself or put a name first with the reason; alone they never make a guess. Teams files being brought in ask about each "Speaker 2"; More, Voices
  without a name (`UnnamedVoicesView.swift`) lists finished meetings that have some. A name goes on one voice in one meeting; nothing about how anyone sounds is learned from it. No stored data changed.
- **How Jonas speaks up (0.62, drawings 63 to 67 approved 2026-12-30):** `Models/News.swift`, `Views/NewsViews.swift`. Everything raised has what was found, what it means, what's been
  started and what's needed, with one step on a wide button and the rest as words. Names of people are bold in the app's colour (`store.named`, `SmokeName`). A project's state is a shape and a
  word (`LevelShape`). Today is led by the clock (`TodayDayView`): a meeting coming up, one that just ended (`EndedChanges`: one yes for what it changed, the status asked by itself), the
  one matter, the evening. When something rests on what nobody has confirmed, the user is asked before a message says it as if it were so. A plain spoken yes to changes just read back makes them.
  What's sent to Jonas can go with an item (`Given.about`, optional; approved 2026-12-30), and that item lists what happened.
- **Live briefs are quick (0.62.1):** `BriefRequest.quick` asks for the least thinking each model allows (`ClaudeClient.quickly`; each refuses the others' way), and the brief shows as it's
  written (`MeetingSession.drafting`). `BriefPace` keeps times and sizes, never words, on the device (Settings, AI model). `CrashNotes` keeps Apple's own reports of closing by itself or
  stopping, on the device; only the user shares one. A recording takes its name from the calendar in one tap (`CalendarNames`). Pages behind Settings are made when opened: never build one for a list.
- **Pages start with what needs the user (0.63, drawing 69 approved 2026-12-30):** `Views/FrontViews.swift`, `Models/FrontLines.swift`. Meetings: Coming up, Waiting for your yes, What came out of
  the rest. Work (`WorkFront`): Yours next, Waiting on others, Nobody has these, Also. People (`PeopleFront`): Between you now, You'll see today, Everyone. Two or three lines each, large gaps,
  then All, which opens the list that was there before. A meeting's page starts with what it changed, its record folded below; a person's with the one thing to do. The sidebar has what
  needs the user, what they pinned (this device, `sidePinned`) and the rest in one line that stays open; only Today has a number.
- **Excel files (0.63.1):** .xlsx and .xlsm can be given to Jonas or added in a meeting, and Word files can be added in a meeting too (`Services/XlsxFile.swift`, `OfficeText`). Read on the
  device into plain words; only what the cells show. Macros are never opened, hidden sheets are left out and counted, email addresses are taken out. Kept as text under the file's own name.
- **Clean up (0.63.2, asked for 2026-12-30; to be taken out when it's done):** Settings, Clean up exports pages, slim meetings (no transcripts, briefs, photos, voices), people, teams and Jira items to one file, without email addresses
  (`Services/Cleanup.swift`), and applies a file that comes back holding how things were (`base`) and how they should be (`clean`): a three-way merge, so what changed since stays. Old lines go aside (`Item.asideAt`), never deleted. A full copy
  and a way to put everything back are kept in Application Support/Cleanup. The exported file and what comes back are the user's work data: never in this repo.
  From 0.63.3 what comes back can carry addresses (added, or put under the right name; one the user typed stays) and joined names, so photos move to the right name.
- **The name someone goes by (0.63.3, asked for 2026-12-30):** `Person.name` is the name they go by, shown and said everywhere; `Person.also` (optional in people.json; older files load) holds the other ways they're written, and `Person.called` what the user calls them for short (else first name and last initial, `Person.short`). A first name
  that fits two people is never guessed (`MeetingFocus.matchPerson`), and an invite's official name joins the same person (`PeopleBook`). An older version that saves the people list drops `also`.
- **What a milestone is (0.63.2):** a date the project is held to; a person's task is never one. A first name two people share is no longer answered once for every action.
- **Files and words kept together (0.64, drawing 70, approved 2026-12-30):** Send to Jonas takes the user's words and any number of files, emails, photos and pasted words, read as one, for one or several
  projects (`GiveDraft.others`, `projects`; `Given.projects`, `parts`, `with`: optional, older files load; an older version that saves the record drops them, and `Meeting.project` stays the first). Words already text and
  attached pictures or PDFs go in one call. Something added later is its own record that stays with the first (`Given.with`, `Models/GivenGroup.swift`), so its changes are found and undone by themselves. For several projects
  the changes show under each project's name with one yes. Each project page lists its Documents (`Views/GivenViews.swift`), worked out, not stored.
- **Pull to refresh (0.64):** a pull on Today counts only after the page has rested at the top for a second (`PullGate`), so scrolling back up never refreshes.
- **Today is the conversation (0.65, drawing 72, approved 2026-12-30):** Today is a `DiscussionView` whose opening is the day's page (`TodayPage`, `Views/TodayThread.swift`). What's typed or said there is answered there, under what it's
  about; settled things and their talk move above, and the next thing comes last. No sheet on Today. The box grows upward as it's typed in (10 lines, then it scrolls) and the page moves up with it. The day's conversation is one of
  `discussions.json`'s, found by a day and id kept on the device (`todayThread`); which question was about what is kept there too (`todayThreadAbout`). No stored data changed. The sheet's starters and jobs are short buttons over the box.
- **The wrap-up (0.66, drawing 71 made smaller, approved 2026-12-30):** while recording, a page that keeps only what was settled (`Models/WrapUp.swift`, `Services/WrapPrompt.swift`, `Views/WrapUpViews.swift`): decided, who does what by when,
  still open, and what was only talked about. Nothing is sent for it until the user opens it in that meeting; from then on it's brought up to date after each brief and every 5 minutes when enough was said, with only the words heard since. "Wrap up now" adds the last words and gives
  a text to read out; owners who didn't clearly say yes are asked. After that a changed owner, date or decision is crossed out, replaced and timed; rewording isn't a change. A line the user corrected is never changed by the AI, and the summary keeps it. After End: copy for Teams or email,
  clean or with the changes. Data: optional `Meeting.wrap` (older files load; tested; an older version that saves the meeting drops it). Not on a device that only follows a recording.
- **What Jonas uses (0.67, drawing 79, approved 2026-12-30):** every AI call is counted in `ClaudeClient` (`Models/Usage.swift`, `Services/UsageLog.swift`, `Views/UsageViews.swift`): tokens read and
  written, an estimate in dollars from Claude's published prices (`UsagePrice`; change it when they or the models change), what it was for (`UsageJob`, a fixed list), the meeting's ID, whether it ran by
  itself, with nothing new, or failed. Data: new `usage-<device>.json` beside the meetings, written only by its own device; days for 90 days, then months without meetings for a year. Never to the AI or Drive (guard rule
  11), and it holds no names. "Tell me at $25" shows on Today once when a month passes it; nothing stops by itself. "Only run when something changed" is a switch in jobs.json (`dayonlynew`). A new file that calls the AI is added to `UsageJob.from`.
- **The ••• in a meeting (0.67, drawing 80, approved 2026-12-30):** a page (`Views/MorePanel.swift`), never a menu: a menu was drawn again while people talked and jumped to its top. Sorted by what the user
  wants to do; empty things aren't shown. On iPad and Mac the notes always stay in sight, whatever else is open (product owner, 2026-12-30).
- **What's due on Today (0.68, drawing 81, approved 2026-12-30):** in the evening the user's own late and due actions are on the page with Done, New date (`NewDays`) and Ask them (`Tell.asking`, only when the action is to ask that person) or Open it, over the quick
  checks. One count (`DayList.count`, `dueCount`). "Tell" lines say the news, from the first sentence of the words already written (`TellNews`); a matter to find out says "You need an answer". Titles are whole. No stored data changed.
- **Never a message to the user (0.68, product owner, 2026-12-30):** `isMe` knows every way their name is written (`SharedOwner.isSame`). What's theirs says "you" and is done, never told or asked; two
  projects that want the user put the picked one at the top of their own list (`putFirst`). `TellPanel` refuses the user as a last check. A new "Ask" or "Tell" button checks `isMe` first.
- **People without a page (0.76, drawing 85, approved 2026-12-31):** any name in a sentence opens the person, any team the team (`NameLinks`, `Views/NameOpener.swift`): the next page on iPhone, beside the page on iPad and Mac. People left the sidebar; the chart, everyone, who is on what, who to go to for what and people not known yet are
  in Ask or find. Jonas puts someone on a team by itself only when the team's work and small meetings with its lead agree, and joins two names only when they share an address and part of a name (`Services/PlacePeople.swift`, `Did.Rule.placed`): listed on Today for a day, with Undo, never done again once taken back. `PersonFacts` in
  knowhow.json: who else they help and how much, customer of, the user's words, not known or doesn't matter, who placed them. One question about someone, only before a meeting they're coming to.
- **Three places (0.77, drawings 94 to 97, approved 2026-12-31):** Today, Projects, Reports. Nothing was taken out: docs/feature-map.md says where each thing went. **Today** has the plan on the page (`matterTop`,
  `thenList`), what one thing sets free (`Matter.then`, `frees`, `FreesPage`), and in the evening what today's meetings put on people first (`Views/EveningRecap.swift`, worked out on the device; "Worth knowing" is
  `DayStory.worth`, from the story's own call, each resting on what was said). **Projects** are cards, and one project is five parts (`Views/ProjectParts.swift`). **Reports** (`Views/ReportsPlace.swift`): recipes made by
  talking (`RecipePrompt`), written by `ReportRunner` while the app is open on a device (no server; a local notice otherwise), filed (`WorkBook.filed`, 300) and shown on Today; advice says what to do, what it rests on
  and what isn't known, from open and due work, never hours; and the filing cabinet. Each call is the user's own recipe; none runs until they keep one. Nothing is sent by the app. On iPhone the tabs sink while
  scrolling down (`TabSink`). Data (approved 2026-12-31; older files load; tested): optional fields on `KeptReport`, `Matter` and `DayStory`, `WorkBook.filed`, and "known:" marks, all in jobs.json. An older version
  that saves jobs.json drops them. Filed reports never go to Drive.
- **After the fresh review (0.77.1):** a report about a sprint, a PI or Jira reads the sprint's tickets; failed tries are spaced (10 minutes, then an hour); the evening recap comes back with only what's new; Ask finds old reports
  (`search_discussions`); "big change" means a worse status or a moved milestone; Settings says what reports send. A person is edited in one place (`PersonEditSheet`, from Edit on their page). The tabs glide with the Ask bar (`BarRoom.sink`), nothing stands in for them. After Grok's review:
  a recipe's menu keeps its rules, an edit and "it came" merge (`KeptReport.both`), the iPad and Mac wait 5 and 10 minutes, a sprint that ended unseen still gets its report, and a due one says why it waits.
- **What people go by (0.78, approved 2027-01-01):** a person's Edit page has Goes by (`Person.called`) and Also called (`Person.also`), both stored since earlier; no stored data changed. `Models/GoesBy.swift` is
  the one place that knows them: `TeamName.short` and `MeetingBrief.first` use it, so what's shown, written, said and sent to the AI agree. Without one: first name and last initial (`GoesBy.shown`; the whole name when two people would
  read the same). Full names stay in the data and match invites. `GoesBy.say` swaps names inside shown sentences (`MeetingStore.named`); never inside text that's saved. Ranks are said in full (`GoesBy.aloud`) and never match as a first name.
  The page What people go by (People, •••) reads a pasted list and keeps nothing until "That's right"; one Undo. Screens showing a name directly use `GoesBy.shown`.
- **The newest at the top, and what he's doing (0.78, asked for 2027-01-01):** in every conversation (Today, Ask, an action's chat, Jira, maps, a recipe) what the user sends moves to the top and the answer fills the space under it (`AskStage`, needs the scroll
  view's height); opened again, the last exchange is at the top. Today no longer keeps the item in sight when something is sent. While an answer is coming, one line says what's being done and for how long (`WorkingLine`, `StatusMark` in
  `Views/StatusLine.swift`); its picture is "Connecting thoughts" (`ThoughtWeb`, worked out from the time alone); the icon's wave is no longer used there. A person's page starts with what Today needs with them (`MeetingStore.mattersWith`), so the two never disagree.
- **A photo or file with a message (0.78, drawing 99, approved 2027-01-01):** the + puts photos, PDFs, Office files, emails and text in the box (`AttachTray`, up to 6; paste and, on iPad and Mac, drop too). Sent, they sit over the words, and the words are
  what goes to the top (`toTop`, `AttachedRow.height`). They go to the AI with the question and with the next few (`TurnAttachment.recent`), never to Drive. "Keep what's in it" is the ordinary Give check. The old way in stays under the +, Read it like a
  meeting. Data: optional `Discussion.Turn.attached` (`TurnAttachment`) in discussions.json (approved 2027-01-01; older files load; tested); the files are in Attachments with no meeting note. Deleted conversations' files are removed a day later, only from a
  list of what was let go (`TalkFiles.left`, `clearLeft`). An older version that saves a conversation drops the list; joining puts it back.
- **Who said it, on the line (0.78, asked for 2027-01-01):** in Who was talking?, each line of What was said has the voice's name as a menu (`VoiceWho`): Me, likely people, those already in the meeting, or a typed name. It names the whole voice through `nameVoice`, with Undo.
- **Choosing a person (0.78):** `WhoButton` / `WhoSheet` (`Views/WhoViews.swift`), a page that scrolls and searches, likely people first with why. Never a menu of everyone: with 40 people it ran off the screen (his report, 2027-01-01).
- **Today is a loop (0.76, drawing 90, approved 2026-12-31):** Jonas prepares one finished thing, the user takes it outside the app, Jonas listens for what became of it. `Handed` (`Models/Handed.swift`, `Services/HandOver.swift`,
  `Views/HandedViews.swift`): a ticket, change request, meeting or Jira list emailed to the user, or a message opened in Teams or Mail. It leaves Today until it's done or the day the user says; "out with you" opens the list. It closes when the user says so
  (Did it, a chat's `handed` change, the evening's question), when a meeting or something given says it happened with a quote, or when a later Jira export shows it; each has Undo. The action behind it is never closed by that, only asked about.
  "No, here's why" keeps the words and goes on in Today's conversation. `Matter.outcome` leads on Today only when the records say what it's for; else the task does. Two choices show as cards. Newly saved in jobs.json: `handed` (with the words written) and
  `Matter.outcome` (older files load; tested); never in Drive. An older version that saves jobs.json drops them.
- **Someone told me (0.76, drawing 84):** the + in the bar: who it was, what they said (typed, dictated, pasted or a picture). Read like anything given (`GiveDraft.byWord`, `Given.told`, `Given.from`), then `StillNotAnswered` lists that person's open questions it didn't settle, and one message asks them. Nothing newly saved.
- **In a meeting (0.76, drawing 84):** All projects is a choice (`MeetingFocus.allProjects`, `MeetingSession.coversAll`), remembered for meetings of that name (a mark in jobs.json, "allprojects:" and the title's key); briefs then get each followed project's status line. An action the user asks for in Ask is added to the meeting at once, with Undo (`addAsked`). My questions has Why? (one Ask). A following device shows the wrap-up to read and copy (`LinkState.wrap`, optional).
- **Work's other lists on top (0.76, drawing 89, approved 2026-12-31):** Risks, Questions, Jira and To close are four cards under the title (`WorkFront.cards`), each with what needs the user; the "Also" list at the bottom is gone. People on iPhone is a tapped name, or Ask or find.
- **Finished is finished (0.76, drawing 86):** done takes its copies, its unsent drafts and questions that only asked whether it was done, listed, as one Undo, and offers the words for whoever waited. After a meeting at most one of the user's own jobs is asked about, only with the words that said it's finished (`HeardAnswer.action`); nothing closes by itself.
  A stand-up's page has the user's words, person by person, from the last story (`StandUp`): copy, listen, change, email to self.
- **Starting the day (0.75, drawing 87, approved 2026-12-31):** Today opens with the order to work in, each with why, and "Ready to start on the first one?" (`Views/DayOrderView.swift`, `DayOrder`: this device, this day). Then one thing at a time; what's done keeps its
  place, crossed out. On iPad and Mac the order sits beside the conversation. "Help me understand" shows the records' own lines, then what was said and that part of the project. When the next meeting is sooner than the first thing takes, a later one that fits is offered. The
  morning's call writes `DayRun.opening` and `Matter.place`; a number that isn't in the records isn't said. Work's "Yours next" follows the same order.
- **A project in groups (0.75, drawing 87):** `Models/ProjectGroups.swift`, `Services/GroupWriter.swift`, `Views/ProjectGroupsView.swift`. 3 to 7 parts named for what people will be able to do: where it stands, what it waits on, what comes after. One AI call when the page is opened and has
  8 or more open things and no groups, and at most daily after changes. A user's name for a group and what they move stand. The page's own lines never change; everything it had is under "Everything on X". Saved in jobs.json (`maps`), never in Drive. iPad and Mac open the
  conversation beside the page by themselves, and a group opens in place, so nothing covers it.
- **The same job heard twice (0.75, drawing 86):** `SameJob` (nearly the same words, same person, same numbers; unsure means no). An older open copy joins the newer one by itself, listed, with Undo (`Did.Rule.repeats`, on for everyone); finishing one finishes its copies as one Undo.
- **The day as a story (0.75, drawing 86, approved 2026-12-31):** the evening says "You can stop", or "except for these 2": two at most, chosen once (`EveningTwo`), the rest keeps until morning. Under it each project is a short
  story (`Models/DayStory.swift`, `Services/StoryWriter.swift`, `Views/StoryView.swift`): what it's trying to reach, what moved and who moved it, what it waits on, then Watch. One AI call in the evening, and again after a later meeting.
  A sentence without a source, or with a number that wasn't given, is dropped; a first line needs two sources. Tap a sentence: where it came from, and Not quite. Tap a name: that person's day, and Copy it. Data: optional `WorkBook.stories`
  in jobs.json (two weeks; older files load; tested). An older version that saves the file drops them.
- **Each thing is a page with its own conversation (0.83, drawings 104 to 107, approved 2027-01-01):** a tap on an action, a page line or a ticket opens its page (`.thing`, `ActionPage(full:)`, `ThingPage`, `JiraItemView`), everything about it on top and
  what's said about it under it. `ThingKind` names the kinds and has their icons (told apart by shape, drawn in `KindMark`), worked out from what's kept. The top (`PageTop`, `PageTopBig`, `PageTopSmall`): a round picture fading into the name, then one small line once it has gone up; Today shows the app's wave.
  The AI ends an answer about one thing with ITEM, or asks with MAYBE when it isn't sure which (`TalkItem`, never shown): the title follows, a line marks where it changed, "Change it back" undoes it, and `MaybeCards` asks "Is this what you're talking about?". The project's page shows what was said about its things too. No stored data changed.
- **A ticket in the user's order, and its email (0.83, drawings 110 to 112, approved 2027-01-01):** `TicketPage` has the type and key on top, the Summary, what's checked most, Description and Acceptance Criteria on the first screen, then a "Show changes" switch (off to start, this device) and the rest, by Jira's names (`TicketFact`).
  "Email me these" sends only what to change, each in a box with nothing but the text to paste (`TicketMail`). Settings, Email keeps Send from and Send to me at in iCloud Keychain (`AppSettings.sendFrom`, `workEmail`); never to the AI, Drive or a log.
- **Pages say the next move (0.84, approved 2027-01-01; drawings 113 to 124):** every page starts with where it stands, the one line that was said, and one thing to do (`Models/PageMove.swift`, `Services/MeetingStore+Moves.swift` and
  `+PageMoves.swift`, `Views/PageMoveView.swift`), put together on the device from what's kept. A question only the user can answer highlights no answer. **Show details** is the last line (`DeskRoute.details`, `Views/DetailViews.swift`): everything
  the page showed before, and every field to change. No "Something's off" button anywhere: the user says what to change. People are never rated, and "Nothing I know of" is never "free"; names, never he or she. A date holds only when what it waits on is done;
  knowing nothing is "I can't tell". Data (approved 2027-01-01; optional, older files load, merged): `Item.happenedAt`, `holdsAt`, `knows`, `ProjectStatus.rest`, `restAt` (on hold or finished: followed like "Nothing"), `PersonFacts.awayUntil` (the day, never why; not to Drive
  or the AI), `KnowHow.myTeam`, `MeetingRecord.known` (from the summary's own call). Every device should run 0.84: an older one that saves a page drops these.
- **A call with Jonas (0.84, approved 2027-01-01; drawing 125):** "Talk to Jonas" is a call (`Services/JonasCall.swift`, `Views/CallViews.swift`): he listens, knows by the quiet that the user has finished, answers out loud, opens what was asked about, and listens again,
  until End, "that's all", a minute of quiet, leaving the app, or a recording. One clear change is made at once with Undo (`CallWords.doNow`: never for a question, several, words the AI wrote, or anything taken away; those are read back and wait for a plain yes). "Undo that" works. The microphone is off while he talks;
  a tap cuts in. Never while a meeting records. He can't send or change Jira. Holding the text box is answered on the screen only; talking out loud is for the call, Listen and the car.
- Inclusive design per the playbook: Dynamic Type, 44 pt targets, every gesture also a button and a VoiceOver action
  (swiping to earlier briefs = Latest button and Earlier/Newer actions).

## Build

```
brew install xcodegen
xcodegen generate
open RecapLaps.xcodeproj
```

Minimum iOS 18 (iPhone portrait; iPad any orientation) and macOS 15.

## Always reviewed in full

Stored data, `PhotoStore.swift`, `TopicsViews.swift` (camera), `GoogleDrive.swift`, `DeviceLink.swift`, `CloudSync.swift`, `MacAudioSource.swift`, entitlements, `CalendarReminders.swift`, `Keychain.swift`, `ClaudeClient.swift`, `LiveTranscriber.swift`, `VoiceTalk.swift`, `ModernEngine.swift`, `LegacyTranscriber.swift`, Info.plist keys, the privacy manifest,
the privacy guard, CI workflows, new dependencies, `VoiceEngine.swift`, `KnownVoices.swift`.
