# Laps privacy policy (draft for approval)

Not published. The product owner approves the wording, then it goes on the app's site and its address goes in App Store
Connect. The code it describes is checked by `scripts/privacy-guard.sh`.

**Laps has no server, no account and no analytics.** The developer never receives your meetings, your key or anything
else from the app.

## What stays on your devices

- Speech is turned into text by Apple's speech recognizer, on the device when it supports it. When it doesn't, Apple's
  service does it under Apple's privacy policy. Laps keeps the text, not a recording of the sound.
- Meetings, projects, actions, the glossary, people, photos and files are kept on your device and, with sync on, in your
  own private iCloud, which only you can read.
- Your AI key is kept in your Keychain. With iCloud Keychain on, Apple carries it to your other devices, end-to-end
  encrypted.

## What goes to the AI, and when

Laps uses Claude, made by Anthropic, with your own key. Text goes there only with a saved key and only when you ask for
a brief, an answer or a summary, end a meeting, or turn on automatic briefs. Depending on what you ask for, it can
include:

- the meeting's transcript, your notes, and the photos and files you add;
- summaries of earlier meetings and, for a status update, transcripts of up to three on the same project or series;
- your name, your glossary, and people as first name, last initial and role;
- the invite's list of people, in the same short form, and its description with links, phone numbers and meeting IDs
  removed. Each can be turned off;
- the project's status page, open actions and imported Jira items that fit the meeting or your question.

Anthropic handles it under its commercial terms and privacy policy, on your own account with them.

## If you connect Google Drive

Laps saves each meeting as a document in a Laps folder of your own Drive, with the full transcript unless you turn that
off. It can see only the files it created. Disconnecting stops saving; documents already there stay until you delete them.

## Permissions

Microphone and speech recognition, to write down what is said. Calendars, to remind you and to name a meeting.
Camera and photos, only when you add one. Notifications, for reminders. Local network, only to let your own iPad or Mac
follow a meeting. Each can be turned off in the Settings app.

## Other people in your meetings

You decide when to record. Many places require everyone's agreement first; getting it is your responsibility.

## Deleting

Delete a meeting and it leaves for good after 30 days, or at once from Recently Deleted. Deleting the app removes what
is on that device. Removing your key stops everything that goes to the AI.
