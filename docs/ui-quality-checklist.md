# UI quality checklist

*What every screen of GlassTask is checked against before it ships. Written in December 2026, together with the
design review (`docs/design-review-2026-12.md`) and the design tokens in `app/lib/src/ui/design.dart`.*

The goal: GlassTask looks **modern, professional and calm**, and has **no UI quirks**. Nobody should look at it
and think it was thrown together. This list turns that goal into items you can check with a screenshot, a widget
test or a look at the code.

The usability principles in `docs/CONCEPT.md` (section 2.5) say *what* the app must do for people. This list
says *how it must look and behave* while doing it. Where both cover the same thing, the principle is named
(e.g. "→ 2.5.1").

## Sources

Each item names where it comes from. The short names:

| Short | Source |
|---|---|
| **M3** | Material Design 3 – layout, states, motion, components, accessibility (m3.material.io). Flutter's widgets follow it. |
| **Fluent** | Microsoft Fluent 2 and the Windows app design guidelines – density, focus, typography, title bar, context menus, DPI (fluent2.microsoft.design, learn.microsoft.com/windows/apps/design). Most users run GlassTask on Windows. |
| **HIG** | Apple Human Interface Guidelines – clarity, deference, consistency, touch targets, motion. |
| **WCAG x.y.z** | WCAG 2.2, level A and AA success criteria (w3.org/TR/WCAG22). The number is the criterion. |
| **NN-n** | Nielsen's 10 usability heuristics (nngroup.com), heuristic *n*: 1 visibility of system status · 2 match with the real world · 3 user control and freedom · 4 consistency and standards · 5 error prevention · 6 recognition rather than recall · 7 flexibility and efficiency · 8 aesthetic and minimalist design · 9 help users recover from errors · 10 help and documentation. |
| **LoUX** | Laws of UX (lawsofux.com): Fitts, Hick, Jakob, Miller, Doherty threshold, aesthetic-usability effect, Tesler, Postel, peak-end. |
| **Flutter** | Flutter's performance and accessibility guides (docs.flutter.dev/perf, /ui/accessibility). |
| **i18n** | Unicode CLDR and the W3C internationalisation guidelines (number, date, plural and unit formats). |
| **Own** | Not on any of these lists, but learned from this app (e.g. a quirk the owner hit). |

## How to use it

Each item has an ID. Reviews and pull requests refer to it ("breaks L1"). 🧪 means there is an automated test,
or there should be one.

Severity in reviews:

- **High** – breaks an item in a way users hit on the main path (overview, process list, details), or loses data.
- **Medium** – breaks an item in a secondary place, or makes the app look unfinished.
- **Low** – polish.

---

## L – Layout stability (nothing jumps)

The quirk people notice first, and the one the owner hit with the CPU "total / per core" toggle.

| ID | Item | Source | How to check |
|---|---|---|---|
| L1 🧪 | **A control never moves or resizes when it is clicked, or when its own state or label changes.** Toggles and segmented buttons keep their position and width in every state ("Total / Per core", "Pause / Back to live", "Suspend / Resume", "List / Tree / Apps"). A label that changes is laid out at the width of its longest version. | Own (→ 2.5.1), LoUX Fitts | `test/stable_controls.dart`: tap every segment, the rects must not change. |
| L2 🧪 | **Neighbours don't move either.** A header whose value or legend changes must not push the toggle beside it; variable parts sit in a fixed slot, or on a row of their own. | Own (→ 2.5.1) | Same helper, `neighbours:`. |
| L3 🧪 | **Content that comes and goes keeps its space** while it replaces other content: empty, loading, filled and "off" states have the same height; hints and banners appear in reserved space. Hiding something must not pull the page up under the pointer. | WCAG 3.2.2 (spirit), Own (→ 2.5.1) | Switch the state with the page scrolled to the bottom. |
| L4 | **Numbers that update use equal digit widths** (tabular figures), right-aligned in columns; one style for all values of one kind. | Fluent typography, Own | Watch a live tile for 10 s. |
| L5 | **Variable-length values get a fixed slot** (a minimum width, or two lines reserved where German wraps). | Own | Render in German. |
| L6 | **Lists don't reorder under the pointer** (frozen order while hovered); selection and scroll position survive data updates. | Own (→ 2.5.1), NN-1 | Hover a sorted list for 5 s. |
| L7 | **Layouts change at named breakpoints** (`Breakpoints` in `design.dart`), not at a different width per widget, and don't flicker while resizing. | M3 window size classes | Resize slowly from 360 to 1600 px. |
| L8 | **A scrollbar appearing doesn't shift content** sideways. | Fluent | Make a list longer than the window. |
| L9 🧪 | **Dialogs whose content changes grow downwards from a fixed top**, so the control just used stays under the pointer (a centred dialog moves everything when it grows). | Own | Change a choice in the dialog; the toggle's rect stays (`mcp_dialog_test`). |
| L10 | **Images and icons have their size before they load** (process icons, the app icon): no reflow when they arrive. | M3, WCAG 2.2 (cumulative layout shift is a web metric, the rule is the same) | Cold start with an empty icon cache. |

## S – States and feedback

| ID | Item | Source |
|---|---|---|
| S1 | **Everything clickable has hover, pressed, focused and disabled states**, the same for the same kind of control. Hover changes the fill, never the size. | M3 states, Fluent |
| S2 | **Visible keyboard focus everywhere**: a ring of at least 2 px with ≥ 3:1 contrast that nothing covers. | WCAG 2.4.7, 2.4.11, Fluent |
| S3 | **Disabled looks disabled and says why** (tooltip: "Per core – only for the live span"). Missing permissions are explained in words, not only by a greyed control. | NN-1, Own (→ 2.5.2) |
| S4 | **Selected state does not rely on colour**: a check, weight, indicator bar or fill as well. | WCAG 1.4.1 |
| S5 🧪 | **Every view has an empty, a loading and an error state** with a sentence, an icon and, where possible, an action ("No processes match 'xyz'. Clear the search"). A blank panel is a bug. | NN-1, NN-9, M3 |
| S6 | **Work that takes longer than about 400 ms shows progress**: determinate when the amount is known, else indeterminate with a sentence. No spinner without words. | LoUX Doherty, NN-1 |
| S7 | **Paused, frozen, filtered, limited, offline** are stated in words, always in the same place. | NN-1, Own (→ 2.5.2) |
| S8 | **Status messages reach screen readers** without moving focus (snackbars, "Copied", "Process ended"). | WCAG 4.1.3 |
| S9 | **Optimistic changes are undone visibly when they fail** (a switch that snaps back, with the reason). | NN-9, Own |

## H – Hit targets and pointer

| ID | Item | Source |
|---|---|---|
| H1 🧪 | **Targets ≥ 24 × 24 px on desktop, ≥ 48 × 48 dp on touch** (44 pt on Apple). Small icons get padding, not a smaller target. | WCAG 2.5.8, M3, HIG |
| H2 | **The cursor says what happens**: hand on links and clickable rows, crosshair on clickable charts, resize on splitters, text cursor in fields. | Fluent, Own |
| H3 | **Every icon-only button has a tooltip**, with its shortcut ("Search processes (Ctrl+F)"). Tooltips wait 400–800 ms, never cover their control, and can be dismissed with Escape. | Fluent, WCAG 1.4.13 |
| H4 | **Related actions sit together, destructive ones apart** and last ("End process"). | LoUX Fitts, NN-5 (→ 2.5.5) |
| H5 | **Drag gestures have a click alternative** (zoom by drag also by Ctrl + wheel or buttons; reorder columns also by menu). | WCAG 2.5.7 |
| H6 | **Right-click opens a context menu wherever a row or item has actions**, with the same entries as its "⋮" button; long-press does the same on touch. | Fluent context menus, Jakob |

## V – Visual system (consistency)

Everything here comes from the tokens in `app/lib/src/ui/design.dart`. A literal number in a widget is a smell:
it needs a token, or a comment saying why not.

| ID | Item | Rule | Source |
|---|---|---|---|
| V1 | **One spacing scale** | 4 · 8 · 12 · 16 · 24 · 32 (`Space`). 2 px only inside small parts. No 5, 7, 10, 14 px gaps. | M3 layout (4 dp grid), Fluent (4 px ramp) |
| V2 | **One padding per kind of container** | Panels 16 px (12 dense), page margin 24 px wide / 16 px narrow, 12 px between panels. All controls in a toolbar row share one height (`ControlSize`: 32 desktop, 40 touch). | M3, Fluent density |
| V3 | **One type scale** | 11 · 12 · 13 · 14 · 16 · 18 · 22 · 26 px (`AppText` roles); at most three sizes and two weights per panel. Upper case only for the small tile headings. | M3 type scale, Fluent type ramp |
| V4 | **Two fonts, one job each** | Inter for text; JetBrains Mono for live numbers only, with the unit in Inter (`ValueText`). | Own |
| V5 | **One radius scale** | 4 px small parts, 6 px controls and panels, 10 px dialogs and popovers (`Radii`). Nothing fully round except status dots. | M3 shape, Fluent (4/8 px corners) |
| V6 | **Elevation is rare** | Panels are flat with a 1 px border. Only what floats casts a shadow – popovers, menus, the side sheet – and all the same one (`Elevation.floating`). | M3 elevation, Fluent depth |
| V7 | **Colour has a job** | Greys for structure; the accent for the primary action, selection and focus; fixed app colours only for data; green / amber / red only for assessments, always with an icon or a word (`Tone`). | WCAG 1.4.1, NN-8 |
| V8 | **Contrast** | Text ≥ 4.5:1 (large ≥ 3:1); icons, borders of controls, chart lines and focus rings ≥ 3:1, in both looks. Status colours have a light and a dark variant (`ToneColors`). | WCAG 1.4.3, 1.4.11 |
| V9 | **One icon set, one style** | Material icons: outlined in general, filled for a selected state and for status signs. 16 / 18 / 20 px. No emoji. | M3 icons, Fluent iconography |
| V10 | **Alignment** | Left edges line up down a page; numbers right-aligned; label and value on one baseline; icons centred on their text. | Own, NN-8 |
| V11 | **Dark mode parity** | Both looks have the same hierarchy; no hard-coded colour that only works in one. | M3 colour roles, Fluent themes |
| V12 | **Colour-blind safe charts** | Neighbouring app colours differ in lightness as well as hue; a series is also identified by its name in the legend, the tooltip and the list (never by colour alone). Red/green pairs are never the only distinction. | WCAG 1.4.1, Own (→ 2.6) |

## M – Motion

| ID | Item | Rule | Source |
|---|---|---|---|
| M1 | **Short and purposeful** | 150 ms (hover, press), 200 ms (expand, popover, fade), 250 ms (sheet, page) – `Motion`. Ease-out to enter, ease-in to leave. | M3 motion, Fluent motion |
| M2 | **No motion on value updates** | Live values and bars change in place: no tweening each tick, no numbers counting up. | Own (→ 2.5.9) |
| M3 | **Respects "reduce motion"** | `Motion.of(context, …)` returns zero; also skipped under heavy load. | WCAG 2.3.3, HIG, Own (→ 2.5.9) |
| M4 | **Motion shows where things come from** | Popovers grow out of the clicked point; sheets slide in from their edge. No bounce, shimmer, parallax. | M3, HIG |
| M5 | **Nothing flashes** more than three times a second. | WCAG 2.3.1 |

## P – Performance and responsiveness

| ID | Item | Source |
|---|---|---|
| P1 | **No dropped frames on the main path**: scrolling a list of 500 processes, hovering charts, opening the details – under 16 ms per frame on a mid-range laptop (check with the performance overlay, profile mode). | Flutter perf, LoUX Doherty |
| P2 | **Input before drawing** under load: clicks answer within 100 ms even at 100 % CPU; charts redraw less often instead (→ 2.5.9). | Own, NN-1 |
| P3 | **Start-up**: the window shows something useful within about 1 s; no white flash (the window background matches the theme from the first frame). | Fluent, Own |
| P4 | **Long lists are virtualised** (built lazily) and keep their scroll position across updates. | Flutter perf |
| P5 | **Our own footprint stays small and steady** – memory, CPU, wake-ups while minimised. A task manager must not show up in its own top list. | Own (→ 2.5.9) |

## T – Text, wording and localisation

| ID | Item | Source |
|---|---|---|
| T1 | **Truncation is deliberate**: single-line text ends in "…" and shows the full text in a tooltip; paths may be cut in the middle. Never clipped under a neighbour, never cut mid-word without an ellipsis. | M3, Fluent |
| T2 🧪 | **English and German both fit**: German is about 30 % longer and has long compounds ("Arbeitsspeicherauslastung"). Every label is checked in German at 400 px; no overflow stripes. | i18n, Own |
| T3 | **One word per concept, one spelling**: "memory" = RAM, "storage" = drives; British spelling ("analyse"); sentence case for labels and buttons; no full stop after single-sentence labels. | NN-4 |
| T4 | **Buttons say what they do**: verb + object ("End process"), not "OK"/"Yes". A button that opens a dialog ends in "…" without a space ("CPU cores…"). | Fluent, HIG, NN-2 |
| T5 | **Numbers, units, dates and times follow the UI language**: decimal and thousands separators, "25%" vs "25 %", 12/24 h clock, units scaled sensibly (1.0 GB instead of 1,000.0 MB). | i18n (CLDR), NN-2 |
| T6 | **Plurals are real plurals** (ICU messages: "1 process", "2 processes"; German "1 Prozess", "2 Prozesse"), never "process(es)". | i18n |
| T7 | **Plain language first**: technical terms get a plain explanation in a tooltip; numbers get an assessment where it helps ("normal", "tight") (→ 2.5.3). | NN-2, NN-10 |
| T8 | **Calm, factual tone**: no exclamation marks, no "Oops!", no blame. Errors say what happened and what to do. | NN-9, Fluent writing style |
| T9 | **No hard-coded user-facing text**: everything goes through the ARB files (CLAUDE.md). | Own |
| T10 | **Language can be chosen** independently of the system (English / Deutsch / System). | i18n, NN-3 |

## E – Errors, safety and data integrity

| ID | Item | Source |
|---|---|---|
| E1 | **Destructive actions name what will happen and ask** where data can be lost ("End firefox.exe (PID 5411)? Unsaved work in it is lost."). The safe choice is the default button. | NN-5, Fluent dialogs (→ 2.5.5) |
| E2 | **Undo where possible** instead of asking (closing a hint, hiding a column, changing a setting). | NN-3 |
| E3 | **Error messages are helpful**: what failed, why (if known), and the next step (e.g. "needs administrator rights – what does that mean?"). No raw exception text on the surface; details behind "Show details". | NN-9, WCAG 3.3.1, 3.3.3 |
| E4 | **Nothing is shown that isn't true**: values the app couldn't read say "not readable", not 0; charts never smooth away peaks (→ 2.6). Ended processes are marked "ended". | Own, NN-1 |
| E5 | **Input is forgiving**: search ignores case and accents, PIDs and paths match, a time can be typed in more than one way. | LoUX Postel |
| E6 | **No keyboard traps**: Escape and Tab always get out of popovers, menus, sheets and charts. | WCAG 2.1.2 |

## R – Windows, sizes and platforms

| ID | Item | Source |
|---|---|---|
| R1 | **Three widths**: narrow < 640 px (phone, Android viewer), medium 640–1100 px, wide ≥ 1100 px. Each screen is rendered at 400, 900 and 1440 px. | M3 window size classes |
| R2 | **No sideways scroll of the page** at 320 CSS px equivalent; only tables may scroll sideways, with the name pinned. | WCAG 1.4.10 |
| R3 | **Touch on narrow**: 48 dp targets, no hover-only information, hints say "tap" instead of "click". | M3, HIG |
| R4 | **DPI scaling and multiple monitors**: crisp at 100 %, 125 %, 150 %, 200 %; moving the window to a monitor with another scale redraws at the new scale; the window reopens on the monitor and at the size where it was closed (and on the primary monitor when that one is gone). | Fluent (DPI awareness, window placement) |
| R5 | **Minimum window size** keeps the main path usable (about 360 × 480), with no overflow. | Fluent |
| R6 | **Platform conventions**: Ctrl on Windows/Linux, ⌘ on macOS; window controls and title bar behave as the OS does; the system's accent and light/dark setting are followed when the user chose "System". | Jakob, Fluent, HIG |

## A – Accessibility beyond the above

| ID | Item | Source |
|---|---|---|
| A1 | **Semantic labels** on charts (a summary value), icon buttons, tiles and status signs. | WCAG 1.1.1, 4.1.2 (→ 2.5.6) |
| A2 | **Logical focus order** matching the visual order; Escape closes the top-most popover or sheet. | WCAG 2.4.3 |
| A3 | **Text scales to 200 %** (system text size) without clipping on the main path. | WCAG 1.4.4 |
| A4 | **Text spacing**: line height and letter spacing can grow without clipping (no fixed-height text boxes for paragraphs). | WCAG 1.4.12 |
| A5 | **Everything reachable by keyboard**, with shortcuts for the frequent things and a list of them ("?"). | WCAG 2.1.1, NN-7 |
| A6 | **Headings and regions** are marked as such, so a screen reader can jump between panels. | WCAG 1.3.1, 2.4.6 |
| A7 | **Tested once per release with Narrator (Windows) and TalkBack (Android)** on the main path. | Flutter accessibility guide |

## D – Discoverability, onboarding and help

| ID | Item | Source |
|---|---|---|
| D1 | **The core interaction is discoverable without reading a manual**: clickable charts look clickable (cursor, hover line, tooltip "Click for the processes at 14:06"). | NN-6, NN-10 |
| D2 | **Hints can be dismissed and found again** (a small "?" stays). | NN-3, NN-10 |
| D3 | **Navigation entries have labels**, not only icons. | NN-6, M3 navigation |
| D4 | **Defaults answer the common question** (simple first, details on demand). | NN-8, LoUX Hick (→ 2.5.4) |
| D5 | **Settings and choices are remembered** across restarts. | NN-6 (→ 2.5.7) |

## C – Context menus, drag and drop, notifications, privacy

| ID | Item | Source |
|---|---|---|
| C1 | **Context menus** are short (≤ about 8 entries), grouped with separators, destructive entries last, shortcuts shown on the right, and open at the pointer. | Fluent context menus |
| C2 | **Drag and drop** (folders onto the storage page) shows a drop target while dragging, says what will happen, and has a button alternative. | Fluent, WCAG 2.5.7 |
| C3 | **Notifications** (tray, system toasts) are rare, actionable, can be turned off per kind, and never steal focus. | Fluent notifications, NN-1 |
| C4 | **Privacy cues**: it is visible what is recorded (history, file paths) and where; sensitive data (command lines, paths) is not sent anywhere; exports say what they contain; the assistant connection (MCP) shows its access level. | Own, NN-1 |

---

## Tells of generic AI-generated UI – avoid

Things that make an interface look "vibe-coded". GlassTask avoids all of them, and a review flags each one as at
least Medium.

1. **Random gradients** on buttons, headers, card backgrounds or text. GlassTask uses flat fills. The only gradient
   allowed is a chart area fading out.
2. **Card soup**: everything in its own card, cards inside cards, each with a shadow. Group with space and one
   border instead. A panel inside a panel is a smell.
3. **Glow and heavy shadows**: coloured glows, a blur radius ≥ 16 on resting elements, neon accents on dark.
4. **Inconsistent paddings**: 14 px here, 10 px there, 20 px in the next panel (V1, V2).
5. **Emoji as icons** (🚀 📊 ⚡) in labels, headings or empty states (V9).
6. **Everything centred**: headings, paragraphs and tables. A tool aligns to the left edge. Only empty states
   and short single messages are centred.
7. **Pills everywhere**: fully rounded buttons, chips and inputs on a desktop tool (V5).
8. **Oversized hero numbers and headings**: 48 px values, "Welcome back! 👋" banners, giant empty headers.
9. **Rainbow palette**: a different accent per section or card. One accent; app colours only in data.
10. **Decorative motion**: shimmer on loaded content, bounces, numbers counting up, animated backgrounds.
11. **Marketing tone in a tool**: "Supercharge your workflow", exclamation marks, "Oops!" errors (T8).
12. **Placeholder leftovers**: lorem ipsum, "Coming soon" tiles, unused tabs, debug colours, the default
    purple-tinted Material seed colours, a floating action button with nothing to do.
13. **Icon salad**: an icon on every label, in mixed styles (filled, outlined, rounded side by side).
14. **Misaligned baselines**: a value and its unit on different lines, icons a few pixels off their label (V10).
15. **Glassmorphism and blur**: frosted panels and translucent sheets over busy content.
16. **Badges and dots without meaning**: "NEW", counters, or coloured dots that say nothing.
17. **Mixed control heights in one row**: a 40 px search field next to a 32 px toggle next to a 36 px button (V2).
18. **Monospace everywhere**: code fonts for labels and words because it "looks techy" (V4).

## Before merging a UI change

- [ ] Rendered at 400 / 900 / 1440 px, in English and German, light and dark
  (`cd app && flutter test tool/design_review_test.dart --update-goldens`, pictures in `app/build/design-review/`).
- [ ] An L1/L2 test added or extended for every new toggle, segmented button or button with a changing label
  (`test/stable_controls.dart`).
- [ ] No new literal sizes, colours or durations outside `design.dart` without a comment.
- [ ] Every new clickable thing has hover, focus, pressed and disabled states, a tooltip if it is icon-only, and a
  semantic label.
- [ ] Empty, loading and error states exist.
- [ ] None of the "tells" above.
