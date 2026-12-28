# Jonas design system (0.5)

One set of choices, in `RecapLaps/Views/Theme.swift` and the `Smoke*` colorsets. Views use these names only;
`scripts/design-guard.sh` fails CI when a view writes its own font, colour or corner size.

## Type: Geist only
| Name | Use |
|---|---|
| `Theme.title()` | Meeting and page titles |
| `Theme.heading()` | Card headings, "Just now" |
| `Theme.briefLead`, `Theme.briefHeadline` | The first line of a brief (Understand, Catch up) |
| `Theme.body`, `Theme.callout`, `Theme.subheadline` | Reading text, from largest to smallest |
| `Theme.caption`, `Theme.caption2` | Times, counts, notes under a line |
| `Theme.label()` | Section labels in capitals ("SUMMARY") |
| `Theme.lapButton` | Brief me, Start recording |
| `Theme.code(size)` | The pairing code (even-width digits) |
| `Theme.icon`, `Theme.iconLarge` | SF Symbols, two sizes |

Screen titles, segmented switches and search fields get Geist through `Platform.applyTypeface()`. Every size follows Dynamic Type.

From 0.31 the approved picture sets the sizes: `Theme.Pic.*` (big 31 and 36, question 24, say and answer 19, mail 18, text 17, sub 15, button 16, label 13). Use these on every new screen.

## Colour: named only

**Never red against green (2026-12-25).** About 1 in 12 men can't easily tell them apart. Good is blue, trouble is orange or red, and the difference also shows without colour: on
track is an outline, at risk is filled, off track is a solid label. Risks: red, yellow, blue, grey, with a gap between the parts of a bar. Check a new pair with a red-green
simulation before using it.
Ground, surface, surface raised, hairline; ink, ink secondary, ink faint; accent (plum #4C0135), accent text,
on-accent; line (plum in light, platinum in dark) for thin lines, progress, badges, switches; rail (platinum edge on
plum buttons in dark); live (blue: good, done, listening), warning (orange). Tints are a named colour at a set opacity: 0.08 to 0.16.

## Corners
`Theme.Radius.small` 10 (chips, small buttons), `.control` 14 (rows, boxes, fields, banners), `.box` 7 (a box to tick, a bar), `.notice` 18 (the yellow bar), `.bar` 27 (the ask bar), `.card` 20 (cards,
the button bar, main buttons). Capsules and circles are fine.

## Buttons
Main action: filled (`Theme.button`), one on a card. The others: an outline. `SmallButtonStyle(primary:compact:)`; a page's one button is `PrimaryButtonStyle` across the bottom.
Every target at least 44 points.

## The wave (0.9.7)

`JonasWave` draws the icon's three ribbons with `Theme.waveEdge`, `waveRose` and `wavePoint`; `JonasWave.metal` shades them,
with a soft glow in dark mode only. Give it a height of 140 or more: it's 1.6 times as wide as it's tall. Use it only where the
user talks with Jonas and on the empty Ask screen. Decoration only: words beside it say the same.
