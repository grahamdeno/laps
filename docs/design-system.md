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

## Colour: named only
Ground, surface, surface raised, hairline; ink, ink secondary, ink faint; accent (plum #4C0135), accent text,
on-accent; line (plum in light, platinum in dark) for thin lines, progress, badges, switches; rail (platinum edge on
plum buttons in dark); live (green), warning (amber). Tints are a named colour at a set opacity: 0.08 to 0.16.

## Corners: three sizes
`Theme.Radius.small` 10 (chips, small buttons), `.control` 14 (rows, boxes, fields, banners), `.card` 18 (cards,
the button bar, main buttons). Capsules and circles are fine.

## Buttons
Main action: plum fill, light text, `Theme.Radius.card`, platinum rail. Secondary: surface raised with a hairline.
Every target at least 44 points.

## The wave (0.9.7)

`JonasWave` draws the icon's wave with `Theme.waveEdge`, `waveRose`, `waveMauve` and `wavePoint`. Use it only where the
user talks with Jonas and on the empty Ask screen. Decoration only: words beside it say the same.
