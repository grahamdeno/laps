# Jonas privacy policy (draft for approval)

Not published. The product owner approves the wording, then it goes on the app's site and its address goes in App Store
Connect. The code it describes is checked by `scripts/privacy-guard.sh`.

**Jonas has no server, no account and no analytics.** The developer never receives your meetings, your key or anything
else from the app.

## What stays on your devices

- Speech is turned into text by Apple's speech recognizer, on the device when it supports it. When it doesn't, Apple's
  service does it under Apple's privacy policy. Jonas keeps the text, not a recording of the sound. The same goes for what
  you say when you talk to Jonas; answers are spoken by Apple's voices on the device.
- Meetings, projects, actions, the glossary, people, photos and files are kept on your device and, with sync on, in your
  own iCloud account, under Apple's terms.
- Your AI key is kept in your Keychain. With iCloud Keychain on, Apple carries it to your other devices, end-to-end
  encrypted.

## What goes to the AI, and when

Jonas uses Claude, made by Anthropic, with your own key. Nothing goes there without a saved key. With one, text, photos
and files go when:

- you ask for a brief, or have turned on automatic briefs, or a device you let join the meeting asks for one;
- you ask a question, about your meetings or about one action;
- a meeting ends: its summary is written, then the status of each of its projects. One cut off when the app closed is
  finished the next time the app opens;
- you write a summary again, or rebuild your projects;
- you draft acceptance criteria, check a meeting against Jira, or talk Jira through.

Depending on what you ask for, it can include:

- the meeting's transcript, your notes, and the photos and files you add;
- summaries of earlier meetings and, for a status update, transcripts of up to three on the same project or series;
- your name, your glossary, and people as first name, last initial and role;
- the invite's list of people, in the same short form, and its description with links, phone numbers and meeting IDs
  removed. Each can be turned off;
- the project's status page, open actions and imported Jira items that fit the meeting or your question.

Anthropic handles it under its commercial terms and privacy policy, on your own account with them.

## If you connect Google Drive

Jonas saves each meeting as a document in a Jonas folder of your own Drive, with invited people's full names and, unless
you turn it off, the full transcript. Its photos and files, your discussions and any email drafts written in them are
saved there too. It also keeps documents there up to date as things change: one for each project (status, your
position, milestones, risks, decisions and open actions), one of everything open now, and one with your people list and
glossary. It can see only the files it created. Disconnecting stops saving; documents already there stay until you delete them.

## Permissions

Microphone and speech recognition, to write down what is said. Calendars, to remind you, to name a meeting, and for who was invited and the agenda.
Camera and photos, only when you add one. Notifications, for reminders. Local network, only to let a device with the code
on your screen follow a meeting. On the Mac, system audio, to hear a call you're in. Each can be turned off in the Settings app.

## Other people in your meetings

You decide when to record. Many places require everyone's agreement first; getting it is your responsibility.

## Deleting

Delete a meeting and it leaves for good after 30 days, or at once from Recently Deleted. Deleting the app removes what
is on that device; copies in your iCloud and Google Drive stay until you delete them, and so does your key in iCloud
Keychain unless you remove it in Settings first. Removing your key stops everything that goes to the AI. What was already
sent is deleted on the provider's own schedule.

## Still to add before publishing

The developer's name, a contact address, the date, and the provider's current retention period.
