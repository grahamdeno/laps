# App Privacy answers (draft for approval)

The product owner approves the exact answers before they are entered in App Store Connect.

**Does the app or its partners collect data?** Apple counts data as collected when it leaves the device and is kept
longer than needed to answer the request. The developer receives nothing. The AI provider may keep requests for a limited
time under its own terms, on the user's own account, so the careful answer is **yes**, for these:

| Data type | Used for | Linked to the user | Tracking |
|---|---|---|---|
| Other user content (transcripts, notes, summaries, files) | App functionality | Yes | No |
| Photos (only ones the user adds) | App functionality | Yes | No |
| Name (the user's own; others as first name and last initial, though a transcript, photo or file can hold full names) | App functionality | Yes | No |

"Linked" because requests are signed with the user's own key.

**Not collected:** location, contacts, identifiers, usage data, diagnostics, purchases, browsing, health, financial.
**Contacts:** the app never reads the address book. Names from a calendar invite and the people list go under Name above.
**Google Drive:** saves to the user's own account at their request; the developer can't see it.
**Audio data:** not kept and not sent by the app; Apple's recognizer may process it when a device can't.

**To confirm before entering:** that the app's privacy manifest lists the same types, and the provider's current retention terms for API requests, on the day of submission.
