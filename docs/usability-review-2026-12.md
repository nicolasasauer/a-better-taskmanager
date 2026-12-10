# Usability review – December 2026

*Review of 2026-12-10, at commit `b99777f`. Report only: no code was changed, because four other sessions were
changing the UI at the same time (summary sentence, sensors, export/fuzzy search/columns, stacked area charts).*

**Persona and question.** Someone who is not an expert. Their PC was just slow, and they open Afterlag to find
out why. The test question is *"Why was my PC slow at 14:30?"*, and the target is an answer in under a minute
(the core promise in `docs/CONCEPT.md`, sections 2.5 and 2.6).

**Verdict.** The answer is in the app, and it is good once you find it: click the CPU chart at the spike, and
the popover shows the busiest processes of that moment, with the antivirus scan and the build as events on
the timeline. Finding it is the problem. If the slow moment was a few minutes ago, a non-expert gets there in
about a minute, but only if they read the hint line and know to click a chart. If it was an hour or more ago,
or the user is on a phone, it takes longer, and the first thing on screen ("All quiet") says nothing happened.
The top 10 below are mostly about **getting from "it was slow at 14:30" to "that moment" faster**, and about
**reading the answer** once you are there.

---

## Top 10

| # | Screen | Problem | Severity | Effort | Running session likely covers it |
|---|---|---|---|---|---|
| 1 | Overview (O1) | The status line only describes *now*. Right after a slowdown it says "All quiet", with nothing about what happened 3 minutes ago | High | Medium | Partly (summary sentence) |
| 2 | Overview / history (O2, H4) | You cannot go to a clock time. "14:30" means picking a span (1 h / 24 h) and then hitting the right pixel in a chart | High | Medium | No |
| 3 | Moment popover (M1) | Lists processes, not apps: 5 identical rows "rustc.exe ended 9.9 %" instead of "rustc (6 processes) 59 %" | High | Medium | Partly (stacked areas answer "who" visually) |
| 4 | Overview (O3) | The timeline slider has no times, labels or explanation. Its purpose is not clear | High | Small | No |
| 5 | Processes, narrow (P1) | On a phone, names are cut to about 5 characters ("robo…", "OneD…", "Code…"), so the list cannot be read | High | Small–medium | Possibly (configurable columns) |
| 6 | Overview, narrow (O10) | The charts, where the drill-down starts, are below the fold, after the 7 tiles. The hint talks about "Ctrl + mouse wheel" on a touch screen | Medium | Small | No |
| 7 | Overview tiles, header (O5) | Jargon on the first screen: "Memory pressure", "Page file", "Committed", "Not in RAM", "1000 ms", "logical cores"; in German "Speicherdruck", "Zugesichert" | Medium | Small | No |
| 8 | Navigation, German (X4) | "Speicher" (storage) is easy to confuse with "Arbeitsspeicher" (memory) and "Speicherdruck" | Medium | Small | No |
| 9 | Overview (O4) | The disk is 84 % active (backup running), yet the status says "All quiet" and the tile shows no assessment. Below 90 %, the tiles give no hint either | Medium | Small | Partly (summary sentence) |
| 10 | Rail / app bar (C1) | Capabilities and Settings are unlabelled icons at the bottom of the rail. The narrow app bar has 4 unlabelled icons, including the update interval | Medium | Small | No |

The **suggestions** for each are under "All findings" below.

---

## How this was checked

- The screens were rendered on Linux with Flutter 3.50.2 (stable). I used the scripted demo of
  `app/tool/readme_screenshots_test.dart`: 8 minutes on a 16-thread Windows PC with a browser, an editor, a Rust
  build at 3:20–5:30, an antivirus scan and a backup. For storage, capabilities, startup and history I added fake
  sources from `app/test/`. The script was a throwaway and was not committed.
- **Screens:** overview, the "busiest processes at a moment" popover (spike drill-down), process list (apps
  view), process details, storage analyser (before and after an analysis), "What works on this computer",
  settings (incl. history), startup programs.
- **Variants:** English and German, light and dark, wide (1440 × 900), medium (900 × 800) and narrow
  (400 × 860). 44 screenshots were rendered. The narrow drill-down could not be shot, because the chart is off
  screen there (finding O10).
- Keyboard use and screen-reader labels were judged from the code (`CallbackShortcuts`, `Semantics`), not with
  a real screen reader.
- **Not covered:**
  - the network and locks pages;
  - hover states (paused chart, tooltips), which golden tests cannot show;
  - a real 24 h / 7-day history. The demo has 8 minutes, so the "go to 14:30 two hours ago" path was judged
    from the controls, not walked through with data.
- **Demo artefacts were ignored:** "17 of 17 processes" next to "229", the browser command line on robocopy,
  and Linux drive names in the Windows look.

### The test question, step by step (wide window, English)

1. You open the app and see "All quiet – nothing is putting much load on the computer right now". **The first
   answer is misleading** (finding 1).
2. You look for the past. The CPU chart (5 min) shows the build plateau, and there are two event markers above
   it. Hover tooltips explain the markers, but only if you think to hover them.
3. You read the hint "Click a chart to see which processes were busy at that moment" and click the plateau. The
   popover "Busiest processes at 14:06:35" opens where you clicked. This is the strongest part of the app.
4. You read the popover. It has four lists (CPU, Memory, Disk, Not in RAM) with five rows each. The CPU list
   shows five identical "rustc.exe ended 9.9 %" rows, so you have to add them up yourself to see that the build
   took most of the CPU. The "ended" label and the focus icons per row are not explained (finding 3).
5. You scroll down to the event track and the event list ("14 events") to confirm: "rustc.exe ×6" and "Virus
   scan".

Time on the happy path: about 40–60 s for someone who reads the hint line. If it was 14:30 and it is now 16:00,
step 2 becomes: pick "24 h", find 14:30 on a chart about 600 px wide (about 2.5 minutes per pixel), and click
it. There is no time field or "go to" (finding 2). On a phone, step 2 starts with a full screen of scrolling
(finding 6).

---

## All findings

Severity:
- **High:** gets in the way of the core question.
- **Medium:** slows it down or confuses.
- **Low:** polish.

Effort:
- **small:** under a day.
- **medium:** a few days.
- **large:** a week or more.

### Overview

**O1 – The status line ignores the recent past** · High · medium · *summary-sentence session: partly*
- **Problem:** `dashboard_page.dart` builds the headline from the latest sample only, with thresholds of
  CPU ≥ 85 %, disk ≥ 90 % and GPU ≥ 90 %. A user opens Afterlag *after* the lag (that is where the name comes
  from), so the most common first screen is "All quiet", directly under the build that ended two minutes ago.
- **Suggestion:** when nothing is busy now, say what was busy recently: *"All quiet now. 3 min ago: the
  processor was at its limit for 2 min (14:05–14:07), mostly rustc (6 processes)"*. Link to that moment, so
  clicking it opens the popover there. The events already hold this. The headline just has to look back over the
  shown span, or the last 15 min.

**O2 – No way to go to a clock time** · High · medium
- **Problem:** the question names a time, but the UI has only spans (1 min … 7 days) and a click on a chart. At
  24 h, one pixel is minutes wide, and the popover then shows a whole bucket.
- **Suggestion:** add a "Go to…" field with a time (and a date for 7 days), next to the span buttons and also in
  the search field ("14:30"). It opens the moment popover for that time. Also make each row in the event list a
  link that jumps there.

**O3 – Unlabelled timeline slider** · High · small
- **Problem:** a long slider with a knob at the right end sits next to "Pause". It has no start or end times, no
  label and no tooltip. A non-expert can't tell whether it zooms, scrolls or sets the volume of something.
- **Suggestion:**
  - Show the times at both ends ("14:02 … now").
  - Show the knob's time while dragging.
  - Add a semantic label ("Position in the history").
  - Optionally draw the event markers on the track, so that it becomes a mini map.

**O4 – Status and tiles disagree** · Medium · small · *summary-sentence session: partly*
- **Problem:** the disk is 84 % active (a backup is copying at 445 MB/s), but the status is green "All quiet". The
  tiles show values without an assessment, except the memory-pressure tile.
- **Suggestion:** give every tile a short word under the value, with a colour *and* an icon: "busy" from about
  70 %, "at its limit" from 90 %. Let the status use an amber state such as "Busy, but responsive".

**O5 – Jargon on the first screen** · Medium · small
- **Problem:** "Memory pressure – Relaxed – Page file: 2.1 GB / 8.0 GB – Committed: 18.7 GB / 40.0 GB",
  "16 logical cores" and "1000 ms" in the header. In German: "Speicherdruck – Entspannt – Auslagerung –
  Zugesichert". Tooltips exist (`commitHint`, `pressureRelaxedHint`), but the tile shows three technical lines
  before any explanation.
- **Suggestion:**
  - Show only the assessment on the tile ("Memory: enough free"). Move page file and commit to the tile's
    details.
  - Rename the tile: "Is memory enough?" / "Reicht der Arbeitsspeicher?".
  - Move the update interval into Settings, or show it as a quiet "Updates every second".
  - In the narrow app bar it is the second icon and costs room for nothing a non-expert needs.

**O6 – Drill-down is discoverable only through a hint line** · Medium · small
- **Problem:** the hint "Click a chart…" can be dismissed. After that, nothing on the chart suggests that it is
  clickable. The event markers are thin dashed lines with tiny triangles.
- **Suggestion:** show a crosshair cursor and a "Click for the processes at 14:06:35" tooltip on hover (the
  tooltip exists, but check that it says so). Draw the event markers with their icon. Keep a small "?" next to
  the chart title after the hint is dismissed.

**O7 – "Summary" label** · Low · small
- **Problem:** "Summary – CPU and memory over time – a tile above shows all charts of its resource" reads like a
  heading with a caption, but it is the name of a view and how to change it.
- **Suggestion:** "Showing: CPU and memory · click a tile above for its charts".

**O8 – Medium width (900 px): uneven tile grid** · Low · small
- **Problem:** the grid has 4 + 3 tiles with a hole in the second row. The memory-pressure tile wraps
  "2,1 GB / ⏎ 8,0 GB", so the first row gets taller than the others.
- **Suggestion:** let "Processes" span the hole, or use a 4-column grid with the processes tile at full width.
  Keep "used / total" together with a non-breaking space.

**O9 – Event track labels truncated in German** · Low · small
- **Problem:** "Auslagerung gew…" (swap grew).
- **Suggestion:** use a wider label column for German, or shorter labels ("Auslagerung +").

**O10 – Narrow overview: charts below the fold** · Medium · small
- **Problem:** at 400 px, the status, 7 tiles, span picker, slider and hint fill the screen. The first chart starts
  after about one screen of scrolling. The hint mentions "Ctrl + mouse wheel" on a phone.
- **Suggestion:**
  - On narrow screens, show the tiles as a 2-row horizontal strip, or collapse them to 4 tiles plus "more".
  - Put the CPU chart directly under the status.
  - Use a touch-specific hint ("Tap a chart…, pinch to zoom").

### Spike drill-down (moment popover)

**M1 – Processes instead of apps** · High · medium · *stacked-areas session: partly*
- **Problem:** at the build peak the CPU list is five rows of "rustc.exe ended 9.9 %". The user has to add them
  up to see that the build took about 60 % of the machine, and the sixth process isn't shown. This is the case
  the concept calls out (section 1: "40× chrome.exe"), and the process list already groups by app.
- **Suggestion:** group by app, as in the process list's Apps view: "rustc.exe (6) 59 % – 6 ended", expandable.
  Show each list's total ("CPU 92 % in all") so that the shares have a reference.

**M2 – Unexplained row parts** · Medium · small
- **Problem:**
  - "ended" sits in the value column and looks like a status of the value.
  - The focus icon (⌖) on every row has no label, so it is a mystery to a non-expert.
  - The chevron ">" on some rows but not others is unexplained.
- **Suggestion:**
  - Put "ended" as a small badge after the name.
  - Label the focus action ("Highlight") in its tooltip and semantics.
  - Explain the chevron in a tooltip ("Show details").

**M3 – No one-line answer at the top** · Medium · small · *summary-sentence session: possibly*
- **Problem:** the popover title is "Busiest processes at 14:06:35", followed by four equal lists.
- **Suggestion:** start with one sentence built from the same data: *"At 14:06 the processor was at 92 %, mostly
  from rustc.exe (6 processes, a build). An antivirus scan started a minute later."* Then the lists, with the
  resource that was at its limit first and the others collapsed.

**M4 – "Not in RAM" list in the popover** · Low · small
- **Problem:** the fourth list is the most technical one, and it has the same weight as CPU.
- **Suggestion:** show it only when memory pressure was tight or swapping at that moment.

### Process list and details

**P1 – Narrow list cuts names to 5 characters** · High · small–medium · *columns session: possibly*
- **Problem:** at 400 px the name column is about 60 px wide. The expander, window icon and colour dot take the
  rest. The Android viewer (phase 3) will live at this width.
- **Suggestion:** on narrow screens use a two-line row: name on top, CPU / memory below. Alternatively, drop the
  window icon and let the name take all space left of the numbers.

**P2 – Executable names, even in the Apps view** · Medium · medium
- **Problem:** "firefox.exe (6)", "Code.exe (2)", "MsMpEng.exe". The details already know "Description: Firefox",
  and "MsMpEng.exe" means nothing to a non-expert (it is Microsoft Defender).
- **Suggestion:** in the Apps view, show the description (product name) as the name, with the executable as a
  quieter second label. Use the same names in the popover and the events.

**P3 – "Not in RAM" column on by default** · Low · small · *columns session: likely*
- **Problem:** a technical column (with a correct tooltip) is shown by default and takes the room the name needs.
- **Suggestion:** hide it by default. Show it automatically when memory pressure is tight.

**P4 – Details: actions without hierarchy, one truncated** · Low · small
- **Problem:**
  - Six outlined buttons of equal weight, in rows of three.
  - "CPU cores …" is cut off.
  - "End process" sits in the middle of harmless actions.
  - The Windows admin note under the core grid is long and comes before the actions.
- **Suggestion:**
  - Group the actions: common ones (Open file location, Search the web) first, then "More ▾" (Suspend, CPU
    cores, Priority).
  - Put "End process" last, separated.
  - Shorten the note to one line with an ⓘ.

**P5 – Mini charts are hard to read** · Low · small
- **Problem:** "Last 15 min" CPU and memory charts have no axis. A process that started 1 min ago fills only the
  right edge.
- **Suggestion:** scale to the process's lifetime when it is shorter than the span ("since 14:08"). Add the peak
  value.

### Storage analyser

**S1 – Mixed spelling "Analyze" / "Analyse"** · Low · small
- **Problem:** the buttons say "Analyze", but "Analyse fixed drives in the background" and "being analysed" use
  the other spelling. `app_en.arb` uses "analyse" 12 times and "analyze" 7 times.
- **Suggestion:** pick one spelling and use it in every user-facing string.

**S2 – Sizes not scaled** · Low · small
- **Problem:** "1,000.0 MB in 120 files" (German "1.000,0 MB").
- **Suggestion:** switch to GB from 1,000 MB ("1.0 GB"). Check `formatBytes` for the 1,000–1,023 MB band.

**S3 – Empty space history takes a lot of room** · Low · small
- **Problem:** each drive card reserves chart height for "Recorded from now on while the app runs – check back
  later".
- **Suggestion:** use one line under the bar until there are two points.

**S4 – Treemap: the "files in this folder" box dominates** · Low · small
- **Problem:** inside "projects → app" the grey "Files in this folder" box is the biggest shape on the page, and
  its label is cut ("Dateien in d…").
- **Suggestion:** use a hatched or lighter fill for loose files, and a short label ("Files" / "Dateien").

**S5 – Feature toggle with a paragraph of explanation** · Low · small
- **Problem:** "Notice big new files and growing caches right away" is followed by four lines of thresholds.
- **Suggestion:** one sentence ("Tells you when a big file appears or a cache grows fast"), with the numbers in
  an ⓘ tooltip.

### "What works on this computer"

**C1 – Hard to find** · Medium · small
- **Problem:** the page opens from an unlabelled checklist icon at the bottom of the rail (and in the narrow app
  bar). The concept wants the in-place hints ("available with the background service – What does that mean?").
  Those hints are the main entry, so check that every degraded view links here.
- **Suggestion:** add a label under the bottom rail icons like the top ones ("This PC", "Settings"). Add a link
  from the status area when something important is missing (e.g. "History only while the app runs –
  install the background service").

**C2 – A flat list of 18 features** · Low · small
- **Problem:** the list mixes available, partial and missing features in the concept's order. A non-expert wants
  to know what they are missing and whether it matters.
- **Suggestion:** sort by "Not available" → "Partly" → "Available", with the available ones collapsed. Name the
  user-visible effect ("You can't see which program uses your bandwidth").

### Settings and history

**H1 – Two save models in one dialog** · Medium · small
- **Problem:** Appearance and chart lines apply immediately ("Applied right away"), but History needs "Save",
  which is disabled until something changes. Users won't know whether "Cancel" undoes the theme.
- **Suggestion:** apply everything immediately and replace Save/Cancel with "Close". Alternatively, mark the
  history section as "changes apply when you save".

**H2 – Segmented buttons truncated on narrow screens** · Medium · small
- **Problem:** "Smoo…", "Straig…", "Steps" at 400 px (with icons).
- **Suggestion:** drop the icons below about 480 px, or stack the options vertically.

**H3 – No language choice** · Low · small
- **Problem:** the app follows the system locale. A German user with an English Windows can't switch, and
  CLAUDE.md requires English and German to work.
- **Suggestion:** add Language (System / English / Deutsch) under Appearance.

**H4 – History is not a place** · Medium · medium
- **Problem:** looking back is the core feature, but it hides behind the span buttons on the overview. There is
  no "History" entry, and the 24 h / 7-day views only work through the same small charts.
- **Suggestion:** combine with O2 (Go to time), O3 (a labelled slider) and feature idea F3 (a slowness strip).
  An own nav entry is optional.

### Startup programs

**T1 – No hint of impact** · Low · medium
- **Problem:** the list shows name, command and scope, but nothing on which entries make startup slow (concept
  section 2.2 asks for "impact on boot time").
- **Suggestion:** until there is a measurement, show the memory / CPU of the running instance ("uses 150 MB
  now") next to each entry.

### Cross-cutting

**X1 – Keyboard** · Medium · medium · *fuzzy-search session: partly (Ctrl+F already exists)*
- **Problem:** the shell binds only Ctrl+F, Space (pause, overview only) and Escape. There are no keys for:
  - switching pages;
  - "back to live";
  - stepping through moments (← / → on a paused chart);
  - opening the moment at the hover line (Enter);
  - a shortcut overview.
- **Suggestion:**
  - Ctrl+1…6 for the pages.
  - L or End for "back to live".
  - ← / → to step one bucket while paused, Enter to open the popover.
  - "?" for a shortcut sheet.
  - Make sure the chart is focusable and shows a focus ring.

**X2 – Screen-reader labels are thin** · Medium · medium
- **Problem:** the UI code (about 19,000 lines) has about 15 `Semantics` widgets. Charts have one generic label
  ("History of the last 300 seconds") with the current value. The event markers, the per-row focus icons, the
  timeline slider and the tiles' sparklines have no description.
- **Suggestion:**
  - Give every chart a summary value ("CPU, last 5 min: average 48 %, peak 95 % at 14:06").
  - Label the event markers with the event text.
  - Treat the moment popover as a dialog with a heading.
  - Check with TalkBack / Narrator once, and add a `SemanticsTester` test for the overview.

**X3 – Colour carries meaning in places** · Low · small
- **Problem:** the capability states use a filled check, a half-moon and a minus. This is fine, because there is
  text too. But the storage bars turn red near full with no word, and the process colour dots are the only link
  between a list row and its chart layer. Principle 6 says that colour must never be the only signal.
- **Suggestion:** add "almost full" text next to a red bar. Keep app names next to every swatch in the coming
  stacked areas (as the concept already says).

**X4 – German "Speicher" means two things** · Medium · small
- **Problem:** the storage page is "Speicher" in the navigation. The overview uses "Arbeitsspeicher" (memory)
  and "Speicherdruck" (memory pressure) a few centimetres away. Someone looking for "why is my Speicher full"
  can land on either.
- **Suggestion:** use "Speicherplatz" (page title: "Was belegt den Speicherplatz?" already uses it) or
  "Laufwerke". Use "Arbeitsspeicher" consistently for RAM, and avoid "Speicher" on its own.

**X5 – Contrast and stability** · ✓
- The secondary text colour (`tokens.muted`) is about 7.5:1 on the dark page and is documented as ≥ 4.5:1, so
  the grey captions pass WCAG AA. In all rendered states, opening the moment popover, the details sheet and the storage result kept the page in
  place. The storage progress card keeps its size (there is a test for it). Principle 1 holds in what could be
  checked statically.

---

## Feature ideas (not in section 6.1)

1. **"While you were away" card.** When the app opens and the history (or the service) recorded busy moments
   since the last time the window was shown, show a card at the top: *"Since 13:10: 2 slow moments – 14:05 build
   (rustc), 14:31 virus scan"*. Each entry opens its moment. *Why:* this is exactly the "after the lag" situation
   the name promises. It turns finding 1 from a status line into an answer, and it reuses the events that
   already exist.

2. **"It's slow right now!" bookmark.** A global hotkey and a tray menu item store the current time as a marked
   moment, optionally with a note. The overview lists the marks. *Why:* the user notices the slowness while
   working in another app, and by the time they open Afterlag they have forgotten whether it was 14:28 or 14:35.
   A mark makes finding the moment trivial and costs almost nothing.

3. **Slowness strip.** A single row above the charts, one cell per minute (or per bucket), coloured *and*
   patterned by a combined "how hard was the computer working" score (CPU at its limit, memory swapping, disk at
   its limit, GPU full). Clicking a cell opens that moment. *Why:* non-experts shouldn't have to scan four charts
   to find the bad minute. One strip answers "when" before any chart answers "who", and it fits a phone.

4. **Responsiveness, not just load.** Measure how late our own sampling tick fires, and on Windows count windows
   that stop responding ("Not responding" / hung-window detection). Record "the computer reacted late for 3 s at
   14:31" as an event. *Why:* "slow" is a feeling of lag. Resources can look fine while the system stutters (DPC
   storms, a hung driver, thermal throttling). Measuring the lag itself makes the timeline find the moment the
   user felt, even when no single resource was at its limit.

5. **Guided question.** A "Why was it slow?" button that asks *when* (just now · about … · pick a time) and *what
   felt slow* (everything · one app · the mouse · the internet), and then opens the matching view and moment with
   one sentence of explanation. *Why:* it replaces the expert's mental map (which chart, which span, which
   resource) with two questions a non-expert can answer.

6. **What to do about it.** Every explained cause gets one concrete next step, with a link to where it can be
   done:
   - a backup during work hours → "schedule it for the night";
   - browser memory → "these 3 tabs use 2 GB";
   - a startup app that runs a scan at logon → "turn off at startup".

   *Why:* an explanation without an action leaves the user where they started. Principle 5 (safe actions) still
   applies: suggest, never act on its own.

7. **Plain-text moment report.** "Copy as text" on the moment popover gives a short, readable block (time, the
   one sentence, the top apps per resource, events within ±2 min) to paste into a forum post or a support chat.
   *Why:* non-experts often ask someone else. Section 2.4 mentions export and sharing a snapshot in general.
   This is the smallest useful form, with no files and no screenshots of numbers.

8. **Try-it demo on first start.** With an empty history, offer the scripted demo that the README screenshots
   come from ("See what Afterlag can explain") as a guided 3-step tour: spike → click → answer. *Why:* the
   drill-down is the core interaction, and today it is learned from one dismissable hint line. Users learn it
   best before they need it, and the demo already exists in `app/tool/`.

9. **Friendly process names and categories.** A small offline table that maps well-known executables to a
   product name and a category (browser, antivirus, backup, update, system, development), shown as text badges
   in lists, the popover and events. For example, "MsMpEng.exe → Microsoft Defender (antivirus)". *Why:* "what is
   this and is it normal?" is the next question after "who". Section 2.3 has a knowledge base as a phase-4 idea.
   A small table of the 100 most common names would help much earlier.

---

## Which findings the running sessions will probably address

| Session | Findings it probably touches |
|---|---|
| Summary sentence at the top | O1 (partly: it should also look back, not just at *now*), O4, M3 |
| Sensors | none of the above (new tiles: check O8 and O10 again afterwards, as the grid gets fuller) |
| Export / fuzzy search / columns | P1 and P3 (columns), X1 (search part only); feature idea 7 overlaps with export |
| Stacked area charts | M1 (partly: the chart will answer "who" visually, but the popover rows still need grouping), X3 (swatches with names) |

After these sessions merge, it is worth rendering the same set of screens again (wide / medium / narrow × EN / DE ×
light / dark). The overview will change most.
