# Design review – December 2026

*Review of 2026-12-10, on `main` after PRs #65–#67 (stacked areas, "What's going on?" sentence, export / fuzzy
search / columns). PR #64 (sensors) was still open. It builds on the usability review of the same day
(`docs/usability-review-2026-12.md`), which looked at **what** a non-expert can find. This one looks at **how the
UI looks and behaves**: quirks, consistency and polish, measured against `docs/ui-quality-checklist.md`. The IDs
in brackets (L1, V2, …) are items of that checklist.*

**Verdict.** Afterlag already avoids most "generic AI UI" tells: flat panels with thin borders, one accent, a
real dark mode, no gradients except under chart lines, no emoji, almost no shadows. What made it look less
finished than it is were **small inconsistencies that add up**:

- controls that jump (the event filter, a dialog, a chart header that overflows in German);
- values that don't line up (process list, overview tiles in German);
- controls of different heights in one row;
- paddings and radii that are each a little different.

The direction is to keep the calm, dense look and make it *exact*: one set of tokens and four shared components,
used everywhere. The redesign in this PR does that for the overview, the process list and the process details.

---

## How this was checked

- **Build.** The Linux app builds and starts (`flutter build linux --release`, Flutter 3.50.2, Rust 1.97). It ran under Xvfb to check the redesign with real data from this machine (findings O13, O14).
- **Screens.** `app/tool/design_review_test.dart` (new) renders the scripted demo from the README screenshots
  (moved to `app/tool/demo.dart`) for the overview, the "busiest processes" moment, the process list (list and
  apps view) and the process details. Each is rendered in English and German, light and dark, narrow (400 px),
  medium (900 px) and wide (1440 px): 60 pictures before and 60 after.
- **Interaction.** Widget tests tap every segmented toggle and every button whose label changes, and compare
  the rects before and after (`app/test/stable_controls.dart`). These tests found three of the quirks below; a
  screenshot can't show them.
- **Code.** I counted literal sizes, radii, durations and icon styles in `app/lib/src/ui`.
- **Not covered:**
  - hover and focus states, which golden tests can't show;
  - a real screen reader;
  - DPI changes and multi-monitor setups;
  - the network, locks, startup and storage pages (only their toggles were tested);
  - the sensors from PR #64, which wasn't merged yet.

Severity:

- **High:** users hit it on the main path.
- **Medium:** a secondary place, or it makes the app look unfinished.
- **Low:** polish.

Status:

- ✅ fixed in this PR (✅ (rollout): fixed when the design was rolled out to every screen);
- ◐ partly fixed;
- ○ open (see the rollout list at the end).

---

## Overview

| # | Finding | Checklist | Severity | Status |
|---|---|---|---|---|
| O1 | **The event track jumps when it is turned off.** Choosing "Off" collapsed the track from five rows to one line. With the page scrolled down, the scroll view clamped and everything moved down about 100 px, toggle included, under the pointer. Found by the new test in all four language/width variants. | L1, L3 | High | ✅ the rows' height stays and shows "Event track is off" in it |
| O2 | **German chart headers overflow.** After switching to a stored span (1 h, 24 h), the average/peak legend joins title, value and the "Gesamt / Pro Kern" toggle in one 24 px row, which overflows by 30 px at medium width (yellow-black stripes in a debug build, clipped text in release). | T2, L2 | High | ✅ legends get a row of their own; the header (`PanelHeader`) lets only the title give way |
| O3 | **German values have a wide gap.** "25 %" in the monospaced number font puts a full character cell between number and unit, so the German tiles read "25   %". The network tile used a smaller value size than the others, and units were as big as the numbers. | V3, V4, T5 | Medium | ✅ `ValueText`: number in the number font, unit smaller in the text font, a thin space |
| O4 | **The tile grid has holes.** At 900 px the seven tiles form 4 + 3 rows with an empty cell. At 400 px "Processes" sits alone in the left half of the last row. | V2 | Medium | ✅ rows are balanced (4 + 3 at 900 px) and the last row fills the width |
| O5 | **Controls in a row have different heights.** Time span 36 px, Pause 32 px, the CPU toggle 24 px, the event filter 32 px, and the labels sat at different heights. | V2, tell 17 | Medium | ✅ `SegmentedToggle`: 32 px in toolbars, 28 px in panel headers, all centred |
| O6 | **Off-scale paddings.** Tiles 14/7/14/10 px, chart cards 14/10/14/12 px, the event track 14/8/14/10 px. | V1, V2 | Medium | ✅ 16/12 px from `Space` |
| O7 | **Status colours lack contrast in the light look.** `StatusColors` are the same in both looks. The amber (#FBB315) is about 1.8 : 1 on white, so the "Tight" sign fails non-text contrast. | V8 | Medium | ✅ (rollout) every status colour comes from `ToneColors`; `StatusColors` is gone |
| O8 | **A thin top bar marks the selected tile.** It was 3 px wide, and the tile's padding didn't account for it. | V1 | Low | ✅ 2 px, taken off the padding |
| O9 | **The event track always reserves five rows.** With three events, a band of about 50 px stays empty. This is intentional (L3), but it looks unfinished. | L3 | Low | ○ e.g. reserve three rows and scroll inside |
| O10 | **The hint line is cut on a phone** ("… Ctrl + mouse …") with no tooltip, and it talks about the mouse on a touch screen. | T1, R3 | Low | ✅ (rollout) touch screens get "Tap a chart…" without the mouse wheel |
| O11 | **"2.1 GB / ⏎ 8.0 GB" wraps** in the memory pressure tile, so the first row of tiles gets taller. | L5 | Low | ○ (usability review O5 suggests moving these lines into the tile's details) |
| O13 | **The app legend of a chart is clipped mid-word** ("Andi…" without an ellipsis) when it doesn't fit, as seen in the real Linux app at 1280 px. | T1 | Low | ✅ (rollout) the legend fades out at its end; it scrolls sideways |
| O14 | **The first seconds after start show a wrong stack.** In the real Linux app, the stacked area for Afterlag itself filled 100 % of the CPU chart while the total line was at 34 %. The first per-process sample seems to count CPU time since the process started. This is a data issue, not a design one, but users see it on the first screen. | E4 | Medium | ✅ fixed on main by the QA pass (#68): Linux read every process about ten times too high |
| O12 | **The timeline slider has no label or times**, and its large knob is the only round control. | D1, V5 | Medium | ✅ (rollout) a label (tooltip, screen readers), the oldest time and "now" at the ends, a smaller thumb |

## "Busiest processes at a moment" popover

| # | Finding | Checklist | Severity | Status |
|---|---|---|---|---|
| M1 | **Each row carries three extra signs:** a swatch, an "ended" word in the value column, and a focus icon. With five identical "rustc.exe ended 9.9 %" rows, this is icon salad and hard to scan. | V9, tell 13 | Medium | ✅ (rollout) rows are added up per app ("rustc.exe (6)"), "ended" is a badge after the name |
| M2 | **At medium width the inline panel uses the left two thirds** and leaves the right third empty. | V10 | Low | ○ |

## Process list

| # | Finding | Checklist | Severity | Status |
|---|---|---|---|---|
| P1 | **CPU and Memory values sit 2–3 px higher than the rest of the row,** because the bar under them lifts them. This affects every row of the main table. | V10, tell 14 | High | ✅ the value stays on the row's centre line; the bar hangs below it |
| P2 | **Values wiggle while they update.** Proportional figures make "1.1 %" narrower than "8.8 %". | L4 | Medium | ✅ tabular figures in all number columns |
| P3 | **The toolbar has three heights:** a 40 px search field, a 36 px view toggle and 40 px icon buttons. | V2, tell 17 | Medium | ✅ (rollout) field, toggle and icon buttons are all 32 px (desktop) / 40 px (touch) |
| P4 | **The selected row was lavender** (`secondaryContainer`, derived from the seed colour). That colour appears nowhere else. | V7, tell 12 | Medium | ✅ the accent at 14 %, like every other selection |
| P5 | **A full-contrast "⋮" on every row** competes with the data. | NN-8 | Low | ✅ muted |
| P6 | **Names are cut to about 5 characters at 400 px.** | R1, T1 | High | ✅ (rollout) below 640 px no program icon, no row menu (long-press opens it) and no empty expander slot |
| P7 | **Processes without an icon show an empty window outline,** which looks like a checkbox. | V9 | Low | ✅ (rollout) a quiet tile instead of the window outline |
| P8 | **The "Live" side panel has no frame,** and its sections differ in height (GPU has no second line). | V2 | Low | ○ |

## Process details

| # | Finding | Checklist | Severity | Status |
|---|---|---|---|---|
| D1 | **Six equal outlined buttons in one wrap.** "End process" sat between harmless actions, depending on the width. "CPU cores …" (with a space) reads as cut off. | H4, E1, T4 | Medium | ✅ two groups (look up · change), then "End process" on its own row in the critical tone; "CPU cores…" |
| D2 | **"Suspend" ↔ "Resume" changes the button's width** and reflows the buttons after it. | L1 | Medium | ✅ as wide as the longer label; covered by a test |
| D3 | **Live values in the proportional text font** wiggled, unlike the overview. | L4, V4 | Medium | ✅ `ValueText` |
| D4 | **The CPU core cells were outlined in the accent colour,** so they read like checkboxes, and each value animated for 300 ms. | V7, M2 | Low | ✅ a filled track, no animation on value updates |
| D5 | **Loose info rows:** 40 px per one-line row and a 140 px label column, much looser than the list beside it. | V1 | Low | ✅ 28 px rows, 128 px labels |
| D6 | **The sheet had its own Material shadow** (elevation 8), not the popover's, and the slide ignored "reduce motion". | V6, M3 | Low | ✅ `Elevation.floating`, a border on the open edge, `Motion.of` |
| D7 | **Section labels in three different styles** ("Last 15 min", "CPU cores", none for the actions). | V3 | Low | ✅ the small upper-case heading of the tiles |

## Other screens (toggles only)

| # | Finding | Checklist | Severity | Status |
|---|---|---|---|---|
| X1 | **The assistant (MCP) dialog moves its toggle by 38 px** when the access level changes: the dialog is centred and its text changes length. Found by the new test. | L9 | Medium | ✅ anchored at the top, so it grows downwards |
| X2 | Startup tabs, service filter, connection filter, storage span, automatic analysis, history tabs, file order, settings (theme, line style), list/tree/apps, time span, CPU per core, pause: **all stable** in English and German, wide and narrow. | L1 | – | ✅ now covered by tests |

## Cross-cutting

| # | Finding | Checklist | Severity | Status |
|---|---|---|---|---|
| C1 | **12 different corner radii** (1.5, 2, 3, 4, 6, 8, 10, 12 px …) and **14 different durations** (100–800 ms) in `lib/src/ui`. Gaps include 5, 7, 10 and 14 px. | V1, V5, M1 | Medium | ✅ (rollout) all gaps, insets, radii and durations in the UI come from `Space`, `Radii` and `Motion`; chart painters keep their tuned values |
| C2 | **Mixed icon styles:** about 169 filled, 66 outlined and 5 rounded icons, mixed within the same screens. | V9, tell 13 | Low | ○ the rule: outlined, filled for selected and status |
| C3 | **"Reduce motion" is honoured in five places only.** | M3 | Medium | ✅ (rollout) every animation uses `Motion`; those built in a widget honour "reduce motion" |
| C4 | **The colour scheme comes from a seed** with only some roles overridden. Roles such as `secondaryContainer` and `tertiary` still carry the seed's purple tint (see P4). | V7 | Low | ✅ (rollout) every colour role is set from the tokens |
| C5 | **"Tells" check:** no random gradients, emoji, glassmorphism, pills or marketing tone. A few appear: icon salad in the moment popover (M1), mixed control heights (O5, P3) and seed-colour leftovers (P4, C4). | Tells | – | ✅ (rollout) the leftovers named here are fixed |

---

## Rollout to every screen

After the owner approved the direction, the system was applied everywhere:

- **Toggles:** every segmented choice in the app is a `SegmentedToggle`. The one exception is the assistant
  dialog, whose labels may need two lines.
- **Tokens:** all spacing, corner radii, animation durations, colours and floating shadows in the UI come from
  the tokens. Chart painters keep their tuned pixel values.
- **Screens:** the moment popover, the narrow process list, the timeline slider, the chart legends and the touch
  hint were reworked (see the statuses above).
- **Wording:** English uses one spelling ("analyse") and no space before "…" in labels.
- **Screenshot tool:** `app/tool/design_review_test.dart` now also renders the network, file locks, startup,
  storage, "what works on this computer" and settings pages, with demo data from `app/tool/demo_sources.dart`.

Still open, all low severity:

- O9: the event track reserves five rows.
- M2: the inline moment panel at medium width.
- P8: the frame of the "Live" side panel.
- C2: a full pass over icon styles.
- O11: wrapping in the memory pressure tile.

## The design system (this PR)

`app/lib/src/ui/design.dart`, next to the existing colour tokens in `app_theme.dart`:

| Part | What |
|---|---|
| `Space` | 2 · 4 · 8 · 12 · 16 · 24 · 32, and the page margin per width |
| `Breakpoints` | narrow < 640 ≤ medium < 1100 ≤ wide |
| `Radii` | 4 (small parts) · 6 (controls, panels) · 10 (dialogs, popovers) |
| `Motion` | 150 / 200 / 250 ms, ease-out to enter and ease-in to leave, `Motion.of(context, …)` for "reduce motion" |
| `Elevation` | one shadow for everything that floats |
| `ControlSize` | 32 px (desktop) / 40 px (touch) for every control in a toolbar row |
| `AppText` | tile value, value, panel title, tile heading, caption |
| `Tone`, `ToneColors` | good / warning / critical / neutral, with contrast-safe light and dark colours and an icon each |
| `ValueText` | a number in the number font, its unit smaller in the text font; the text itself is unchanged |
| `StatusBadge` | an icon and a word in a tone |
| `Panel` | the flat panel: panel colour, 1 px border, 6 px radius, 16 / 12 px padding |
| `PanelHeader` | a title (gives way, with a tooltip when cut), an ⓘ, and trailing parts that never move |
| `SegmentedToggle` | segments of equal width, no check mark, one height, icons only when compact |

The app colours (`process_colors.dart`) and chart colours (`chart_colors.dart`) stay as they are. They already
follow the concept's "fixed app colours".

Before/after pictures are in `docs/design-review/`.
