# Ready for 1.0?

What is still owed before an App Store release, and who does it. Audit results are added here as they come in.

| Item | State | Who |
|---|---|---|
| Go or no-go | Run 2026-12-24: **not yet**, see below | Product owner decides |
| First use, UX and accessibility audit (from the code) | Run 2026-12-24, see below | Fixes to plan |
| Security and privacy review | Run 2026-12-24; findings kept outside this repo | Fixes to plan |
| VoiceOver, largest text and small-phone pass on real devices | Not done | Product owner, on devices |
| Privacy policy | Drafted | Product owner approves, then published |
| App Privacy answers | Drafted | Product owner approves, then entered |
| Listing, keywords, review notes | Drafted | Product owner approves |
| Store screenshots | Not done: chosen from demo screens once the design settles | |
| Price, storefronts, age rating, support address | Open | Product owner |
| Will other people bring their own API key? | Open: the biggest product question | Product owner |

## Results, 2026-12-24

**Go or no-go: not yet for a public 1.0.** It works end to end, runs no server and costs nothing to run, but only one
person has used it. Keep going on TestFlight and get evidence from people outside the project first.

**Who it is for:** a program or delivery manager who sits in technical meetings across several projects, is allowed to
transcribe them, and will set up an API key.

**What sets it apart:** a brief on demand that explains the last stretch in plain language, a project page that builds
across meetings, and no company holding the data.

**Before 1.0, in order**

1. Ask once per device before anything goes to the AI: who receives it and what is sent.
2. Learn whether people outside the project get a key working unaided (5 to 10 testers). Then choose: key only, a
   subscription, both, or a basic brief on the device with a key for the rest.
3. Setup: what a key is, what a meeting costs, a link that opens, and a check that the key works.
4. A sample meeting on an empty Home, which also serves App Review.
5. With no key, the end screen says the transcript is saved and offers Add a key.
6. Permissions explained in setup, with Open Settings when one was refused.
7. A one-time reminder to tell the room it's being transcribed.
8. Decide the scope of 1.0. The review suggests recording, briefs, Ask, summaries, actions, project pages and Snapshot,
   with Jira, the risk board, ranking games and Drive left for later.
9. Plain labels instead of ROAM and PICK; sections appear when they have something in them.
10. The live screen's top row at large text sizes; every control at least 44 points; no text under 12 points.
11. Privacy policy, App Privacy answers and the privacy manifest agree, with the policy linked in the app.
12. A device pass: VoiceOver, largest text, Reduce Motion, a small phone.

**Passed from the code:** all type scales with Dynamic Type, text contrast is 4.8:1 or better, gestures have buttons and
VoiceOver actions, and destructive actions ask first or can be undone.
