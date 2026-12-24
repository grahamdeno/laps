# Meeting record accuracy test

Scores the record Claude writes after a meeting: decisions, actions, owners, dates, open questions and risks.

- **Meetings:** eight made-up transcripts, written the way speech recognition hears them (`meetings.py`). They include
  a quiet meeting with nothing to record, a corrected number, ideas nobody took on, and a planted instruction.
- **Answers:** written with the transcripts, before any model saw them.
- **Claude:** the app's own instructions and all three models it offers, read from the app's source when the test runs.
  The request is the one the app sends for a first meeting, before there is a glossary or a list of people.
- **Scoring changes:** after the first run (2026-12-24) four patterns were corrected by hand review. They had marked
  true sentences as wrong, such as "$42,000 remains (the $60,000 figure was last month's)". No answer was changed.
- **Not covered:** the microphone and speech recognition, live briefs, and questions across meetings.

`python3 tools/record-eval/run.py --check` checks the scoring and calls nothing. The full test needs the repository
secret `ANTHROPIC_API_KEY`. It starts on GitHub when `run-now.txt` in this folder changes on the `eval-records` branch.
