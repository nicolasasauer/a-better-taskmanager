# GlassTask – Concept

*Formerly "a-better-taskmanager" (see the decision of 2026-12-09).*

> Goal: a task manager that doesn't just show numbers but **explains what is happening on your computer right now** –
> with better charts, history instead of a snapshot, and clear answers to questions like
> *"Why is my PC slow right now?"* or *"What has been eating my bandwidth for the last 10 minutes?"*

---

## 1. What's wrong with the Windows Task Manager?

| Problem | Consequence | Our answer |
|---|---|---|
| Only a snapshot, the list keeps jumping | Spikes are gone before you see them | **Timeline with history** (rewind, pause) |
| Processes instead of applications | 40× `chrome.exe`, 30× `svchost.exe` | **Grouping by app / service / container** |
| Numbers without context | "87 % RAM" – is that bad? | **Assessment + explanation** ("high memory pressure, paging active") |
| Network & GPU per process barely visible | Bandwidth hogs can't be found | **Every resource per app**, including connections |
| No root-cause analysis | The user has to guess | **"What's going on?" view** with the top culprits |
| "What was using my CPU/disk earlier?" | Windows keeps no per-process history; you only see what happens *now* | **Background recording** from login (tray) + timeline |
| "Which process is locking this file?" | Deleting/moving fails with no hint why | **File lock lookup** (drop a file → holding processes) |
| "Disk at 100 %, but no process stands out" | Users guess at drivers or hardware | **Explain the gap** (paging, system/driver I/O) |

These rows come from recurring user complaints in forums and reviews (see section 9).

---

## 2. Features

### 2.1 Core (MVP)
1. **"What's going on?" dashboard** – a start page that sums things up in one sentence + traffic light:
   *"High CPU load from `Visual Studio Code` (3 processes, 62 %) for 2 min."*
2. **Live charts** for CPU (total + per core), RAM, disk, network, GPU – smooth (≥ 10 fps), with hover values.
3. **Stacked area charts per app**: not just "CPU 70 %", but *who* makes up those 70 % – over time.
4. **Process tree with app grouping** (parent/child, services under `svchost` resolved, browser tabs where possible).
5. **History / time travel**: ring buffer of the last 1–24 h, a timeline to scroll back, "pause".
6. **Process details**: path, signature/publisher, command line, start time, threads, handles, open files, network connections, resource history.
7. **Actions**: end process, end process tree, priority/affinity, suspend/resume, open folder, look up online.

### 2.2 Deeper insights (phase 2)
- **RAM treemap / Sankey**: how is memory split up? (apps, cache, kernel, compressed, standby, paging)
- **Disk activity**: which file is being read/written by whom right now (live list + heatmap).
- **Network view**: connections per app, remote host/country, bandwidth per app, optional map.
- **GPU**: usage per engine (3D, video decode, compute) and VRAM per process.
- **Temperatures, clock speeds, fans, battery/energy** (estimated energy use per app).
- **Startup & services** with "impact on boot time".
- **Event markers** on the timeline: process started/ended, spike, crash, and the usual hidden causes
  of periodic spikes – **scheduled tasks** (Task Scheduler history), **Defender scans**, **Windows Update**.
- **"Who is locking this file?"**: drop a file or folder onto the app (or use the search) → the processes
  holding open handles to it, with "end process" right there. Windows offers the Restart Manager API for this,
  which needs no admin rights for the user's own processes.
- **CPU breakdown**: user vs. kernel time per process, plus system-wide **DPC/ISR time** (driver load) –
  answers "the system stutters, but no process is to blame".
- **System logs on the timeline** (section 2.2.3): the Windows event log / the systemd journal next to the
  charts, each entry tied to its moment.

### 2.2.3 System logs on the timeline
Goal: answer *"the network dropped at 14:32 – what did the system log say then?"* without opening the
Event Viewer or `journalctl` and lining up timestamps by hand. The log is shown **at the same time as the
charts**, on the same timeline, and each entry points at its moment.

**Sources** (read only, nothing is written or deleted):

| | Without admin | With the optional service |
|---|---|---|
| Windows | The `System` and `Application` event logs (`EvtQuery` for the past, `EvtSubscribe` for new entries) – readable by every user | Also `Security` and the operational channels that need elevated rights |
| Linux | The systemd journal (`sd-journal`, falling back to `journalctl -o json`): the user's own journal; the system journal if the user is in the `systemd-journal` or `adm` group | The whole system journal |

**Status (December 2026):** first version done – the reading (Windows `System` and `Application`, the
systemd journal via `journalctl`), the panel beside the charts (pages from 1400 px wide) or below them, the
level filter (remembered), the hover link in both directions, a click for the whole message with its event ID
and "copy". Still open: the search and source filter, "look up online", errors as event markers, storing the
markers in the history, the Capabilities page row and the service's extra channels.

**Showing it**
- A **log panel under the charts** (wide windows: beside them) lists the entries of the visible span, newest
  first: time, level (icon + word, never colour alone), source (provider / unit) and the message's first line;
  a click expands the full message, with "copy" and "look up online" for the event ID.
- **Errors and warnings by default**; a level filter, a source filter and the fuzzy search narrow it down. The
  panel follows the charts' span, pause and zoom – it is one more view on the shared timeline (section 2.6).
- **Hovering a log entry** draws its moment as a solid line in every chart (like an event marker pointed at
  from the event track) and shows each chart's value at that moment; **hovering a chart** highlights the
  log entries near the pointer and scrolls them into view without moving the row under the mouse
  (usability principle 1). A click on an entry pins the moment, as a click on a chart does.
- Errors and critical entries also become **event markers** on the timeline, grouped per minute ("3 errors
  from `Netwtw10`"), so a burst of log entries stands out next to a spike.

**Rules**
- Logs stay local (like the history) and are read, not copied wholesale: the app keeps a bounded cache of the
  entries of the spans looked at; the history stores only the markers (time, level, source, event ID).
- Reading is bounded per tick and runs off the UI thread (usability principle 9); a flood of entries is
  summed up ("1,240 more warnings from …") instead of listed.
- Missing rights are explained in place ("System journal: join the `systemd-journal` group – what does that
  mean?") and on the Capabilities page.

### 2.2.1 Disk & storage insights
Goal: answer *"the SSD was at 100 % for 10 s half a minute ago – who was that?"* and
*"what has been eating my disk space?"* – **without our tool loading the disk itself** (no periodic
scanning of the file system; event-driven wherever possible).

| Insight | Without admin | With the optional service |
|---|---|---|
| Read/write rate per process | Yes, from the process I/O counters – **approximate on Windows**, since they count all I/O (file, network, pipes, devices) | Exact disk bytes per process via **ETW** (disk/file I/O events) |
| Disk busy time ("active time %") per drive | Yes, via performance counters (PDH) / `/proc/diskstats` | – |
| Per-process I/O history + **spike drill-down** | Yes: click a spike in the disk chart → top processes at that moment (from the history ring buffer) | More precise attribution |
| Which **file** is being written by whom | No | Yes (ETW file I/O on Windows, eBPF/fanotify on Linux) |
| **Storage analyser** (which folders take how much space) | Slow fallback: a low-priority directory walk, started by the user only | Fast: read the NTFS **MFT** once (seconds, like WizTree), then keep it up to date incrementally from the **USN change journal** – Windows logs every file change there anyway, so we only read the new entries, no rescanning |
| **Space history** ("what grew in the last day/week?") | Only between manual scans | Continuous, from USN journal deltas |

**Cleanup suggestions** (part of the storage analyser): point out space that can be freed without losing
data – browser and app caches, temp folders, crash dumps, Windows Update leftovers, the recycle bin, and
developer build folders (`target/`, `node_modules/`, `.dart_tool/`, `build/`) of projects that haven't been
touched for a while. Combined with the space history this also answers *"which cache suddenly grew by 10 GB?"*.
Rules: **suggestions only, never automatic deletion**; every item says what it is, why it is safe, and
what happens after deleting it (e.g. "the browser rebuilds this cache; the first page loads are slower");
deleting goes through the recycle bin where possible. Unknown or ambiguous folders are never offered.

When the disk is busy but no process accounts for it, the app **explains the gap** instead of showing an
empty list: how much is paging (section 2.2.2), how much is attributed to the `System` process (drivers,
file system, compression), and – with the service – what ETW attributes elsewhere.

Notes:
- Reading the MFT and the USN journal requires administrator rights – this is one of the main
  reasons for the optional service, and the Capabilities page (section 3.1) says so.
- The USN journal has a fixed size and wraps; if we were offline for too long, the service detects the
  gap (journal ID / first USN) and falls back to a fresh MFT read.
- Linux: `/proc/<pid>/io` gives per-process `read_bytes`/`write_bytes` (real storage I/O); file-level
  attribution via fanotify or eBPF needs root.

### 2.2.2 Memory pressure & swapping
Goal: make it obvious when RAM runs out and the system starts moving memory to the SSD
(Windows: page file, Linux: swap) – the moment a PC "suddenly gets slow".

| Insight | Without admin | Source |
|---|---|---|
| Page file / swap **usage** (used vs. size) | Yes | Already collected (phase 0); shown on the dashboard in phase 1 |
| **Commit charge** vs. commit limit (Windows) – how close the system is to "out of memory" | Yes | Performance counters / `GetPerformanceInfo` |
| **Paging activity** – pages written to / read from the disk per second (the actual "swapping right now" signal; usage alone stays high long after the pressure is gone) | Yes | PDH `Memory\Pages Output/sec`, `Pages Input/sec`; Linux `/proc/vmstat` (`pswpout`, `pswpin`) |
| **Memory compression** (Windows compresses memory before paging it out) | Yes | Size of the compressed store |
| How much of each process is **out of RAM** | Yes – Linux: exact (`VmSwap`); Windows: an upper bound (private memory outside the working set: paged out, compressed or never touched), labelled "Not in RAM" | `/proc/<pid>/status`; `GetProcessMemoryInfo` (`PROCESS_MEMORY_COUNTERS_EX2`) |
| Which process is being paged (hard faults per process) | Approximate: page-fault counts per process (include soft faults) | Exact: ETW hard-fault events via the optional service |

**RAM in plain language:** every memory figure gets a short explanation on hover, e.g.
*"Cached: memory Windows keeps for speed and hands out instantly when needed – no reason to worry."*
Warnings are based on commit charge vs. commit limit and paging activity, not on "in use %", because
a full cache is normal and healthy.

UI: a "memory pressure" state (relaxed / tight / swapping) with icon + label on the dashboard,
a paging-activity line under the memory chart, and an event marker on the timeline when swapping starts.
A "swap / page file in use" chart shows the size over time; an event names how much it grew and which
process grew most ("Swap grew by 2.3 GB – most from firefox (+1.6 GB)"); clicking a moment lists the
processes with the most memory out of RAM. Which *data* lies in the page file can't be read – only how
much belongs to which process.
The disk chart marks how much of the disk activity is caused by paging, which ties into the spike
drill-down of section 2.2.1.

### 2.3 Intelligence (phase 4)
- **Anomaly detection**: "`SearchIndexer` uses 5× more disk than usual".
- **Memory leak detection**: steadily growing private bytes → warning.
- **Compare snapshots**: now vs. an hour ago / yesterday.
- **Notifications & rules**: "If app X > 2 GB RAM → notify".
- **"Can this process be trusted?"** – signature check, unusual path, no window, etc.
- Optional: local explanations of well-known processes (knowledge base).

### 2.4 Comfort
- **Mini overlay / tray widget** (always on top, compact sparklines).
- **Background recording:** a lightweight tray mode (optionally started at login) keeps writing the history
  while the window is closed, so "what happened at 14:32?" can be answered afterwards. Tight CPU/memory
  budget; process list at a slow cadence while nobody is looking.
- Keyboard first, search/filter everywhere (fuzzy search), freely configurable columns.
- **Stable lists while pointing:** while the mouse is over the process list, the row order is frozen
  (values keep updating, a small "sorting paused" hint is shown), so rows don't jump away from the cursor.
  An explicit click on a column header still re-sorts.
- **Still charts while pointing:** while the mouse is over a chart, the charts stop moving (recording goes
  on, the status line says so), so a spot can be read at leisure; leaving goes back to live, a click keeps
  the view paused. Touch is not affected.
- Dark/light theme with a sun/moon toggle in the app bar (circular reveal from the button; follows the
  system until switched; Settings → Appearance goes back to following the system), consistent colours: every app keeps its colour across all charts.
- **Charts you can explore:** drag across a chart (or Ctrl + mouse wheel) to zoom in; the mouse wheel alone
  moves the time axis back and forth (pausing the charts; back at now they are live again). One turn of the
  wheel stays with what it started on, as in a browser: a page scroll that slides a chart under the pointer
  keeps scrolling the page. Hovering an event marker explains it; every stat tile leads to its chart.
- **Live panel:** small sparklines of CPU, memory, disk, network and GPU stay pinned beside every page.
- **Program icons** in the process list (Windows: from the executable; Linux: from the desktop entry).
- Export (CSV/JSON) and sharing a snapshot.

---

### 2.5 Usability principles
Usability is a feature, not polish. Every change is checked against these rules:

1. **Nothing moves under the pointer, and nothing opens out of sight.** Lists freeze their order while
   hovered; details open where the eye already is – in a popover at the clicked point (wide windows),
   in a side panel, or right below what was clicked and scrolled into view (narrow windows) – never
   above it and never somewhere one has to scroll to find; showing or hiding hints must not shift the
   layout. Popovers grow out of the clicked point, close with Escape, their close button or a click
   beside them, and leave the page usable.
2. **State is always visible.** Paused, frozen order, filtered list, missing admin rights – the UI says
   so in words, with an icon, so the app never looks broken or frozen.
3. **Explain, don't just show numbers.** Units everywhere, plain-language tooltips for technical
   terms (commit charge, cached memory), and an assessment where it helps ("normal", "tight").
4. **Simple first, details on demand.** The default views answer the common question; deeper data
   is one click away (expand, drill-down), not in the way.
5. **Safe actions.** Destructive actions (end process, delete files) name exactly what will happen,
   ask for confirmation where data can be lost, and are never automatic.
6. **Keyboard and screen readers.** Every action is reachable by keyboard; controls and charts carry
   semantic labels; colour is never the only signal (icons, labels, position).
7. **Remember choices.** View mode, sort order, time span and similar settings survive a restart.
8. **Works small and large.** Layouts adapt to narrow windows and phones (compact controls, no overflow).
9. **Usable under full load.** A task manager is needed most when the machine is at its limit: CPU at
   100 %, memory full, the disk saturated. Then it must still open, react to input and let the user end
   the culprit. So: collection runs off the UI thread with a bounded amount of work per tick; when a tick
   can't keep up, samples are skipped instead of queued (no growing lag); the UI handles input before
   drawing charts and degrades gracefully (fewer redraws) rather than freezing; our own memory use stays
   small and steady; end-process actions don't depend on a fresh sample. Checked under synthetic load
   (CPU, memory and disk stress) before releases.

### 2.6 Visualisation concept
GlassTask should show at a glance **which process loads which hardware, and how much** – now and at any
moment in the past. The UI answers questions instead of only showing data: *Who is slowing the computer
down right now? Why did it stutter at 14:32?*

**Principles**
- **Overview first, details on demand** (usability principle 4): little by default, more on hover or click.
- **As clear as the Windows Task Manager**, without copying its tab layout.
- **Accurate:** charts show what the hardware really did, never smoothed or prettified values
  (downsampled history keeps the peaks, section 7).
- **One shared timeline:** every view hangs on the same time and can be scrubbed together.

**Overview page**
- **Small multiples:** many compact tiles in a grid, sparkline style without axes, labelled only with the
  current value and the maximum. They show trends, nothing more.
- **Focus chart on top:** the tile that is hovered or clicked appears large, with all details and the split
  by process.
- **Synchronised hover line:** every tile shows the same vertical time line, so the same moment is visible
  everywhere.
- **Density switch:** compact, normal or large tiles.
- **Hardware map (optional):** a schematic view of CPU cores, RAM, GPU with VRAM, drives and network, with
  the processes visibly flowing into them.

**Chart types**

| Chart | Shows | For |
|---|---|---|
| Stacked areas over time | Load per resource, one layer per app | Seeing who caused a spike |
| Treemap | RAM share as tile size, CPU load as colour | Memory split at the chosen moment |
| Heatmap rows | One row per app, colour intensity = load | Recurring patterns (what starts every morning at 9) |
| Event markers | Process starts, crashes, lags as clickable points | Finding out afterwards why it stuttered |
| Mirrored lines | Network: each adapter's download above the zero line, its upload below (sides swappable), in one colour per adapter (light fill to zero), the sum of the physical adapters as a faint area behind (a virtual adapter's traffic, such as WSL's, passes a physical one too or stays on the computer); optionally one chart per adapter | Seeing at a glance which adapter sends or receives, and how much |

Stacked areas show the **top 5 apps per resource** by default, the rest as one grey layer "Other".

**Interaction** – from live to hover, click and the details; freezing on hover stays the core:
1. **Live:** charts run in real time.
2. **Hover freezes:** the chart stops under the pointer; a hint "Paused at 14:32:05" says that one is
   looking at the past.
3. **Click pins:** the moment stays frozen when the pointer moves on; the details open.
4. **Back to live:** one button ends the pause or the pin.

The details list every process at that moment with path, command line, parent, start time and a mini
history around the moment; every path opens its folder; a right click offers **"Highlight in all charts"**.
Instead of many single switches there are **presets** ("Gaming", "Find a memory leak", "Background load").

**Look and feel** – the feeling that "something is missing" mostly comes from missing explanations and
hard transitions:
- **Fixed app colours:** every app has the same colour everywhere, in every chart and list. The colour is taken
  from the app's icon: the colour covering most of it, exactly as it is (grey and transparent pixels don't count,
  shades of one area count together, a very dark or very light tile behind the logo comes last). Only where it lacks 3:1 contrast against the chart surface is it made just
  darker or lighter. If it is too close to an app already on screen, the app takes the icon's next colour by share,
  then a darker/lighter or turned shade. The choice is stored, so it stays across charts and restarts; an app never
  changes colour while shown (an icon read late takes effect on the next start). Apps with a grey or no icon keep
  a palette colour.
- **Contrast through focus:** the chosen app stands out, everything else steps back.
- **Smooth transitions** on hover, zoom and view changes, without jumps (respecting "reduce motion").
- **Details float in place:** a click on a chart opens the busiest processes of that moment as a popover
  that grows out of the clicked point; process details slide in from the side. Both leave the page
  usable, so one can keep exploring without scrolling to find what opened.
- **Automatic explanations** right on the timeline ("Lag at 14:32: Chrome filled the VRAM").
- **A calm, modern UI:** few frames and lines, the data in front.

**Order of work and status**

| # | Step | Status |
|---|---|---|
| 1 | Fixed app colours and focus highlighting | ✅ (colours kept across restarts; highlight from the process menu, the details or the busiest processes of a moment) |
| 2 | Overview as small multiples + focus chart, with density switch | open (the live panel and the per-core charts are first pieces) |
| 3 | Synchronised hover line across all charts; "paused" hint and "back to live" | hint and button ✅, synchronised line open |
| 4 | Stacked areas with top 5 + "Other" | ✅ CPU, memory, disk, GPU (where reported per process) and network (download above, upload below, with the span's totals per app), live and from the history; network per app needs admin rights or the service on Windows and is TCP only on Linux |
| 5 | Details with command line, parent, start time, mini history and clickable paths | ✅ (process details sheet; path → "open folder") |
| 6 | Event markers and automatic explanations | markers ✅, explanations partly (events name their cause) |
| 7 | Treemap, heatmap rows and presets | storage treemap ✅, RAM treemap, heatmap and presets open |
| 8 | Optional: hardware map | open |

What already works well stays: freezing on hover and pinning by click with the details.

**Usability impact** (checked against section 2.5)
- *Helps most:* fixed colours and the stacked areas answer "who?" without reading a list (principle 3);
  the synchronised line and focus make one moment comparable across resources; presets replace settings
  hunting (principle 4).
- *Watch out for:* colour must never be the only signal – names stay next to every swatch, the focused
  line also differs in width (principle 6); small multiples must not shrink below readable size on narrow
  windows (principle 8); hover-to-focus must not swap the big chart while the pointer crosses the grid
  (principle 1: a short delay, a click to keep it); animations stay short and are skipped under load and
  with "reduce motion" (principle 9).

## 3. Platforms – realistic expectations

| Platform | What works | Limitations |
|---|---|---|
| **Windows** | Everything (main target) | Per-process network & file I/O need **ETW** → admin rights; hence a separate background service |
| **Linux** | Almost everything via `/proc`, `/sys`, netlink; optionally **eBPF** for network/disk per process | eBPF needs root/capabilities |
| **Android** | Own memory, battery, system-wide values; app usage via `UsageStatsManager` (the user has to grant the permission manually) | **Since Android 7, other apps' processes are not visible** (`/proc` mounted with `hidepid`), and since Android 8 there is no `/proc/stat`. A full task manager is **not possible** without root. |

**What this means for the overall concept:** Android is primarily a **remote control / remote viewer** for PCs and Linux machines
("What is my gaming PC / my server doing right now?"), plus a reduced view of the device itself.
That makes it a well-rounded product instead of half an Android version.

---

### 3.1 What works without admin rights – and what does the background service add?

The background service (`tm-agent`) is **optional**. The app always makes visible which values are
currently available and what the service would additionally unlock:
- a **"Capabilities"** page with exactly this table, live for the current system (available / missing / why),
- in affected views a subtle hint instead of empty columns, e.g. *"Bandwidth per app: available with the background service – What does that mean?"*,
- installing and uninstalling the service with one click from within the app, explaining which rights it gets and why.

Status: based on research and experience. Every row will be confirmed with a prototype on both platforms in phase 2.

| Feature | Windows without admin | Windows with service | Linux without root | Linux with service |
|---|---|---|---|---|
| CPU, RAM, swap (total, per core) | ✅ | ✅ | ✅ | ✅ |
| Process list with CPU/RAM per process | ✅ | ✅ | ✅ | ✅ |
| Path & command line of **other users'/elevated** processes | ⚠️ partially | ✅ | ✅ mostly | ✅ |
| Disk read/write per process (totals) | ✅ (own + most others) | ✅ all | ⚠️ own processes only | ✅ all |
| **Which file** is being read/written by whom | ❌ | ✅ (ETW) | ❌ | ✅ (eBPF/fanotify) |
| Total network per adapter | ✅ | ✅ | ✅ | ✅ |
| Open connections per process (who talks to whom) | ✅ | ✅ | ⚠️ own processes only | ✅ all |
| **Bandwidth per process** | ❌ (✅ when the app runs as admin) | ✅ (ETW) | ⚠️ own processes, TCP only | ⚠️ all processes, TCP only (eBPF planned for UDP/QUIC) |
| GPU usage & VRAM per process | ✅ (performance counters) | ✅ | ⚠️ vendor-dependent, own processes only | ✅ vendor-dependent |
| Temperatures, fans | ⚠️ graphics card, drives (NVMe), ACPI thermal zones; graphics card fans only¹ | ⚠️ same as without admin¹ | ✅ (hwmon, thermal zones) | ✅ |
| CPU clock per core, battery (charge, power, health) | ✅ | ✅ | ✅ (cpufreq, power_supply) | ✅ |
| End own processes / priority | ✅ | ✅ | ✅ | ✅ |
| End other users'/elevated processes, raise priority | ❌ | ✅ | ❌ | ✅ |
| View services/startup items | ✅ | ✅ | ✅ | ✅ |
| Start/stop services, change startup items | ❌ | ✅ | ⚠️ user services only | ✅ |
| Record history while the app is closed | ❌ | ✅ | ❌ | ✅ |
| Remote access (Android → PC) | ❌ | ✅ | ❌ | ✅ |

¹ Full CPU/motherboard sensors and case fans on Windows need a kernel driver; administrator rights alone
don't help, because Windows has no interface for them at all. Common drivers (e.g. WinRing0) are blocked
as vulnerable by Microsoft Defender, and Store apps can't install drivers. Such a driver is therefore
**not** included for now; the exception would be a safe, signed approach. Without a driver, GlassTask reads
what Windows shares with every program: the graphics card's temperature and fan speed (D3DKMT adapter
performance data, as Task Manager shows it, WDDM 2.4+ drivers), drive temperatures
(`IOCTL_STORAGE_QUERY_PROPERTY`, temperature property; NVMe drives, SATA drives where the driver answers)
and the ACPI thermal zones.

**In short:** Without admin rights the task manager is already much better than the original (history,
app grouping, charts, connections, GPU per app). The service additionally answers the deep "why" questions:
*What is eating my bandwidth? Which file is being written right now?* Plus background recording and remote access.

## 4. Architecture

```
┌──────────────────────── Flutter UI (Dart) ─────────────────────────┐
│ Dashboard · Charts (CustomPainter) · Process tree · Detail views   │
└──────────────▲─────────────────────────────────▲──────────────────┘
               │ flutter_rust_bridge (streams)   │ WebSocket/gRPC (remote, TLS + pairing)
┌──────────────┴─────────────────────────────────┴──────────────────┐
│                       Rust core (crate `tm-core`)                  │
│  Collector scheduler · Data model · Ring buffer · Aggregation      │
│  Analysis (grouping, anomalies, "What's going on?") · History (SQLite)│
├────────────────────── Platform backends (traits) ──────────────────┤
│ Windows: NtQuerySystemInformation, PDH, ETW, D3DKMT/DXGI, WMI       │
│ Linux:   /proc, /sys, netlink, hwmon, optional eBPF (aya)           │
│ Android: limited (own values, UsageStats via JNI)                   │
└────────────────────────────────────────────────────────────────────┘
        ▲
        │ (Windows/Linux) optional privileged service `tm-agent`
        │ – runs as a service/systemd unit, provides ETW/eBPF data,
        │   and doubles as the remote server for Android.
```

### Key design decisions
- **Rust core as a standalone library** – UI-independent, testable, also usable as a CLI/headless agent.
- **Separation of UI ↔ privileged agent**: the UI runs without admin rights; only the agent needs them (safer, no UAC prompt on every start).
- **One data model for local & remote** – the UI doesn't know whether data comes from the local machine or over the network.
- **Delta updates**: only send changes per tick to the UI (the process list can have 300+ entries).
- **History**: full resolution for the last hour, downsampled for 7 days (min/average/max per bucket, so
  spikes survive), stored locally in SQLite and never sent anywhere. Both durations are adjustable in the
  settings, which show how much disk space the chosen setting needs.
- **Keep our own footprint minimal**: target < 1 % CPU, < 100 MB RAM – a task manager that causes load itself isn't credible. Sampling keeps the chosen rate while the window is minimised or hidden – the history is
  recorded from it and must not get coarser then – but nothing is drawn (December 2026: before, it slowed to 1 s).
  - *Measured (Linux, 4 cores, software rendering, December 2026):* background service ~0.6 % of one core, 5 MiB RAM;
    the app with its window minimised ~2 % at 100 ms sampling (Flutter draws nothing then). Drawing is what costs:
    charts redraw only as often as they visibly move (every sample over 1 min, about once a second over 15 min;
    the newest reading's marker and value still follow every sample, repainted on their own), so
    over 15 min the visible app went from ~108 % to ~17 % of one core under software rendering (a GPU makes each frame
    far cheaper). The history is written every minute instead of every second (disk writes about a quarter), with process
    lists kept every 3 s (each process's peak in those 3 s) and the upkeep every 5 min: the service writes about
    9 MiB an hour (2.6 KiB/s). `tools/measure-footprint.ps1` measures the same on Windows, including handles and
    threads over a long run. The About
    dialog shows what GlassTask itself uses. Still open: the app's ~330 MB RAM (mostly the Flutter engine).

### Sampling rates

The Windows Task Manager samples every **1 s** by default ("Normal"); its fastest setting ("High") is **0.5 s**,
"Low" is 4 s. We sample faster, in tiers, because faster is not equally useful for every metric:

| What | Interval | vs. Windows Task Manager default |
|---|---|---|
| CPU total, RAM, later disk/network totals | **100 ms (10 Hz)** | 10× faster |
| CPU per core | 100 ms, displayed lightly smoothed | 10× faster |
| Process list (enumeration is the expensive part) | 500 ms – 1 s | as fast as its fastest setting |
| Temperatures, fans, CPU clock, battery | with the process list (1 s) | – |
| Chart rendering | 60 fps (interpolated) | – |

- **History keeps the full resolution:** 1 h at 100 ms = 36,000 points per series, trivial in RAM. The 7-day
  history is downsampled, keeping min/max/peak per bucket so short spikes don't disappear.
- **User-adjustable:** 100 ms / 250 ms / 500 ms / 1 s, like the Task Manager's setting but finer.
- **Why not faster than 100 ms?** Operating systems account CPU time in clock ticks (Linux: 10 ms, `CLK_TCK = 100`;
  Windows: typically ~15.6 ms). At 100 ms a single core only gets ~6–10 ticks, so per-core values already come in
  coarse steps; below that, charts mostly show quantisation noise. Totals over all cores stay fine-grained.
- **Cost (measured on Linux, phase 0 collector):** ~2 ms per sample including process enumeration (~150 processes),
  i.e. ~2 % of one core at 10 Hz (< 0.3 % of an 8-core machine). To be re-measured on Windows in phase 1.
- **Phase 2 – high-resolution mode** via the background service: ETW CPU sampling (up to 1 kHz) to catch
  millisecond-scale spikes that any regular polling misses.

### Rust building blocks
| Purpose | Crate |
|---|---|
| Basic metrics (CPU, RAM, disk, processes; recently also GPU) | `sysinfo` |
| Windows APIs | `windows` (official Microsoft crate) |
| ETW (network/file I/O per process) | `ferrisetw` |
| Linux eBPF | `aya` |
| Async/scheduling | `tokio` |
| Persistence | `rusqlite` |
| Remote | `tonic` (gRPC) or `axum` + WebSocket, `rustls` |
| Flutter bridge | `flutter_rust_bridge` v2 |

---

## 5. Choice of framework

**Chosen: Flutter + Rust via `flutter_rust_bridge`.**

| Option | Pros | Cons |
|---|---|---|
| **Flutter + Rust** ✅ | One UI for Windows, Linux **and Android**; `CustomPainter` allows very fast custom charts; `flutter_rust_bridge` is mature and supports all target platforms; proven (e.g. RustDesk uses exactly this combination) | Larger binary (~30–80 MB), desktop details (tray, multiple windows) need plugins; debugging across the language boundary is a bit more cumbersome |
| Tauri 2 + Rust | Very small binaries, web chart ecosystem (ECharts, uPlot) | Android support is younger; webview rendering of high-frequency charts with many data points is less predictable |
| Slint / egui (pure Rust) | One language, very lightweight | Less polished UI options, weaker Android support, smaller ecosystem |

**Charts in Flutter:** `fl_chart` for standard charts; for the high-frequency live charts and stacked
areas, **custom `CustomPainter`s** are the better choice (full control, 60 fps even with many series).
Desktop extras: `window_manager`, `tray_manager`, `hotkey_manager`.

---

## 6. Roadmap

| Phase | Scope | Outcome |
|---|---|---|
| **0 – Scaffold** ✅ | Cargo workspace + Flutter project, `flutter_rust_bridge` wired up, CI for Windows/Linux | Live CPU/RAM charts fed by Rust |
| **1 – MVP Windows/Linux** ✅ | Tiered sampling (100 ms), process list (incl. read/write rate per process, frozen order on hover) + tree, app grouping, ring buffer/timeline with per-process history and spike drill-down, swap usage + paging activity + memory-pressure indicator, end process/priority, UI localisation (English + German) | A usable task manager, with a better overview than the original |
| **2 – Deep insights** 🚧 | Optional privileged agent (ETW/eBPF), "Capabilities" page, network/disk/GPU per app, disk active time, per-file I/O, storage analyser (MFT + USN journal) with space history, RAM treemap, event markers, SQLite history | The "why" questions become answerable |
| **3 – Remote & Android** | Agent as a server (TLS, QR-code pairing), Android app as viewer + basic local view | A well-rounded cross-platform product |
| **4 – Intelligence** 🚧 | "What's going on?" summary ✅, anomalies, leak detection, rules/notifications, snapshot comparison | Unique selling point |

✅ done · 🚧 in progress · no mark: not started

### 6.1 Status (2026-12-08)

**Order from here:** first everything that works **without admin rights**, then the parts that need the
background service with elevated rights (ETW/eBPF, MFT/USN, remote access).

Done:
- **Phase 0 and 1** completely: tiered sampling (100 ms), process list/tree/app groups with frozen order on
  hover, timeline with pause (also while the mouse is on a chart), rewind, zoom and spike drill-down, memory pressure with swap, commit charge and
  paging, end process (tree) and priority, English and German.
- **Phase 2, without admin rights:** "What works on this computer" page; network per adapter and
  connections per process; disk active time per drive; GPU per engine and VRAM; event markers (CPU spike,
  busy drive, swapping, swap growth, notable process start/end, antivirus scan, system update, indexing,
  maintenance, crash reporter); SQLite history (1 h full, 7 days downsampled, adjustable); "who is
  locking this file?"; startup items; services; storage analyser (directory walk) with cleanup suggestions and a storage history (each complete
  analysis keeps folder sizes ≥ 16 MB locally; the next one shows what grew, caches marked);
  swap/page file per process; process details (command line, working folder, user, parent, threads,
  handles/open files, publisher and signature checked offline on Windows, resource history) with suspend/
  resume, CPU cores (affinity), open folder, look up online and connections.
  The details also show how many cores a process keeps busy and (Linux) on which logical cores its threads
  ran in the last second; Windows tells that only via ETW (elevated service).
- **Sensors** (without a driver or admin rights): temperatures (each component's hottest sensor), fans,
  CPU clock per core and battery (charge, power, health) in their own overview section, recorded in the
  history; Linux reads hwmon, thermal zones, cpufreq and power_supply, Windows the ACPI thermal zones,
  the processor performance counter and the battery driver. Fans and the CPU's own temperature sensors on
  Windows need a kernel driver or elevated rights (planned for the service); the capabilities page says so.
- **Background service, stage 1:** `tm-agent` installs from the app and records the history while the app is
  closed; the app reads it.
- **Releases:** one workflow builds the Windows zip and MSIX, the Linux tar.gz, the macOS zip and the
  Android APKs; Microsoft Store listing in `store/`; the app is in the Microsoft Store, and each release is submitted there too (`msstore publish`, once the Partner Center access is set up). **macOS** builds and runs its integration test in CI
  (early, unsigned, the platform-specific collectors still missing).
- **AI assistants (MCP), stage 1:** the optional server `tm-mcp` lets an assistant read the system, processes,
  connections, the history and its events, file users, startup programs, services and the stored storage
  analyses (drive fill levels and their trend, the folder tree of the last analysis to open level by level with the
  largest files, what grew between two analyses); reading and each command can be turned off in the settings.
  The storage commands read what the app and the background service stored; they never start an analysis.
- **"What's going on?"** (from phase 4, needs no rights): the overview's first line is a traffic light and one
  sentence naming what slows the computer and the program behind it ("Busy: Chrome uses 62 % CPU, Disk 0 (C:) is
  100 % active"), from CPU, memory pressure, drives, GPU, network and the event markers. Scrolled back, it describes
  the moment picked or the span shown, in the past tense. The rules live in `tm_core::status` (thresholds with
  hysteresis, the named program kept while it is about as busy); the line is decided at most once a second.
- **Stacked areas per app** (section 2.6): CPU, memory, disk and GPU show the five busiest apps of the visible
  span plus a grey "Other", in the fixed app colours, under the total line. The five stay in place while scrolling
  and zooming (a newcomer must have used a quarter more than the app it replaces); pointing at an area or a legend
  entry highlights that app in all charts, and the tooltip lists the stack at that moment. Live data is summed per
  app once per process list and cached; longer spans are summed per app in the Rust core from the SQLite history
  (one pass over the stored processes for all resources). Network per app mirrors the stacks: each app's download
  above the zero line, its upload below, the same apps on both sides; under the chart the bytes each app received
  and sent in the span shown (rate × time). Per-process bytes come from ETW (Microsoft-Windows-Kernel-Network) on
  Windows, in the app when it runs as admin, otherwise from the service, which writes them to `process-network.live`
  in its data folder for the app; on Linux from the TCP socket statistics (`sock_diag`, bytes acked and received per
  socket, sockets mapped to processes through `/proc/*/fd`). UDP and QUIC are not counted on Linux yet.
- **System logs on the timeline** (section 2.2.3, first version): the Windows event log (System, Application)
  and the readable systemd journal of the span shown, beside the charts on wide windows and below them
  otherwise; pointing at an entry marks its moment in every chart, pointing at a chart highlights the entries
  of that moment.
- **Network chart mirrored:** each adapter's download above the zero line and its upload below, one colour
  (and dash) per adapter, live and from the history; the history stores download and upload per adapter
  apart from now on (older history keeps one line per adapter of their sum).
  A button swaps the sides (upload above, download below), a switch shows one chart per adapter; the sum of
  the physical adapters lies behind as a faint area of the same hue, in both views. Both choices are kept.
- **Back to live by itself:** a pause that came from clicking a moment (a chart or an event) ends when its
  details are closed – the popover, and the process details opened from it, closed means nothing is looked at
  any more. A pause from the button, the slider or a zoom stays. While paused, "Back to live" is in the accent
  colour and pulses a few times (again when a moment closes and the pause stays); with reduced motion a ring
  just stays.
- **The moment's popover can be moved:** dragged with the mouse by its grip on top (or anywhere on it), e.g.
  to see the chart beneath; it stays inside the window, and the next moment opens at its click again.
- **One status line for holding still, everywhere:** the overview, the comparison and the process list say
  "Live", or since when the view holds still and why ("Holding still at 14:10:00 while the mouse is on the
  chart – still recording"), with the same icons in the same place, so nothing moves when it changes.
- **The tiles follow the moment the charts show:** pointing at a chart, a clicked moment or a paused view
  shows that moment's values in the tiles at the top; one label on their edge says "Values at 14:06:00", and
  the sparklines mark it. Back to now when the mouse leaves or the view goes live. (Older moments than the
  memory keeps leave the tiles live.)
- **The process list stays put under its menu:** a right-click menu or the details opened from the list keep
  its order frozen, though the mouse has left the list.
- **A click pins the tooltip:** clicking a chart with the mouse keeps its hover tooltip exactly where it was,
  with the same lines at the same places, and unfolds the other resources (CPU, memory, disk, not in RAM)
  beside and beneath it in the same style, away from its corner, so the eye doesn't have to search again. Its
  rows open a process's details, pointing at one shows a button in place of its colour that highlights it in
  all charts, and ended processes are marked. Clicks without a tooltip (touch, keyboard) open the details
  card as before; it is moved by dragging anywhere on it. The tooltip stays on screen in the frame of the click:
  the popover takes over without a gap.
- **The disk flow holds still under the mouse,** at the moment it showed (its title then names the time), so
  its bands and boxes don't move away while one is read or clicked; the charts hold still with it, the status
  line says why, and every chart marks its moment. Leaving it goes back to now.
- **One moment in every chart:** pointing at a chart draws a thin line at the same moment in all the others.
- **Missing sensors lead to their explanation:** "Why? What works on this computer" under the sensors opens
  that page.
- **Compare processes over time:** process rows dragged into "Compare" at the bottom of the live panel (or
  "Compare over time" in a process's menu, for keyboard and narrow windows) are followed side by side, one
  line per app (its processes added up, in the app's colour and its own dash), a small chart per resource
  (CPU, memory, disk, GPU) over the last minute. A click opens them large (1, 5 or 15 minutes, values of all
  apps in the tooltip); every chart holds still while the mouse is on it. Up to six apps, remembered.
- **Per-core charts zoom** like the others: drag across a core's chart (the span shows in all of them) or
  Ctrl + mouse wheel; the mouse wheel alone moves them along time.
- **OS-specific notes** name the system they run on (Windows, macOS, Linux) instead of always Windows.
- **Comfort:** dark/light toggle (or follow the system), explorable charts (zoom, event hover), live panel, program icons, settings
  that survive a restart, layouts from phone to wide screen.
- **Export, search, columns:** the process list and the history (system totals and per-process values over a
  chosen range) export as CSV or JSON, always free, with every column documented (`docs/EXPORT.md`); the process
  search is fuzzy (name, path, command line, publisher, PID; typos and word starts; matches highlighted, Escape
  clears, the order stays put while typing); the process list's columns can be shown, hidden, reordered and reset,
  and are remembered.
- **One table for the lists:** `SortableTable` (columns with width, sort order and cell; a header that sorts
  by the column clicked, again the other way round; fixed row height; fewer columns where narrow; rows that
  sort equal keep a stable order) and `TableToolbar` (search and filters). The connections list uses it
  and keeps its sort; the services list and then the process list are to follow.

Open, **without admin rights** (next):
- Services list, then process list on `SortableTable` (the process list keeping its tree, app groups and
  frozen order).
- RAM breakdown (treemap: apps, cache, compressed, standby) and memory compression.
- CPU breakdown: user vs. kernel time per process, system-wide DPC/ISR time.
- Automatic storage analysis (e.g. once a day at low priority), so the storage history fills without a click;
  a chart of a folder's size over the analyses.
- Scheduled tasks as event markers.
- System logs on the timeline (section 2.2.3), next steps: search and source filter, errors as event
  markers (also in the history), a row on the Capabilities page.
- Mini overlay / tray widget.
- MCP stage 2: commands that change something (end, suspend, priority), off by default and confirmed in the app;
  the storage history as a command.
- Phase 4: anomalies, leak detection, rules/notifications, snapshot comparison.

Open, **needs the background service with elevated rights** (later):
- Which logical cores a process runs on, on Windows (ETW context switches).
- Per-file I/O (ETW / eBPF); exact hard faults per process; UDP/QUIC bandwidth per process on Linux (eBPF).
- Fast storage analyser and continuous space history (NTFS MFT + USN journal), instead of comparing analyses.
- End/raise other users' processes, start/stop services, change system startup items from the app.
- High-resolution mode (ETW CPU sampling).
- Phase 3: remote access (agent as server, pairing) and the Android viewer.

### 6.2 Business model (planned)

Nothing costs money yet. This is the line we draw **before** any paid feature exists, so that nothing
that is free today ever becomes paid.

**The rule:** free is everything one person needs to *solve their problem* ("why was my computer slow,
and who was it?"). **Pro** is what saves them work, time or trips to the computer.

| Free | Pro |
|---|---|
| Live view, processes and all actions | Android remote view: see the PC from the phone |
| History and rewind, e.g. the last 7 days | Unlimited history; comparisons ("today vs. last week") |
| Events with their cause ("mostly compiler") | Rules and notifications; profiles that enforce priority/affinity by themselves |
| Storage analysis, file locks, startup programs, services | Several computers in one view |
| Export of one's own data, always | Reports (e.g. a weekly summary as PDF) |

Why this line: nobody is left alone with their problem, so the free version earns recommendations;
Pro becomes interesting once someone likes the app and wants more of it; and the Pro features are the
ones that cost ongoing effort (pairing, notifications, several devices).

**Principles**
- **The data belongs to the user.** Export in open formats (SQLite, CSV) is always free. Without Pro,
  or after its update period, everything recorded stays readable.
- **No account, no telemetry** – Pro included. The licence key is checked locally.
- **Open source stays.** The Pro features' code may be open too; people pay for the finished, maintained
  build and to support the developer. Whoever builds it themselves may use everything.
- **Nothing nags.** No pop-ups, no countdowns. A Pro feature shows only where it would help, with one line
  ("Available in Pro").

**Price and licence:** a **one-time purchase, no subscription**. It covers all of one person's
computers, is usable forever and includes updates for 1–2 years. After that, the version one has keeps
working, and a cheaper upgrade adds the newer features (like Sublime Text or Sketch). Around **€12–19**,
with an introductory price (e.g. €9) at launch. Sold through a merchant of record that handles EU VAT and
sends licence keys (e.g. Lemon Squeezy or Paddle), and as an in-app purchase in the Microsoft Store.

---

## 7. Decisions

| Date | Topic | Decision |
|---|---|---|
| 2026-12-07 | License | Open source, dual-licensed under MIT OR Apache-2.0 |
| 2026-12-07 | Git workflow | Documentation goes directly to `main`; features and code only via pull requests |
| 2026-12-07 | Language | **English first.** The UI is localisable (Flutter `gen-l10n`/ARB), English is the default, German is an optional second language. Code, commits, comments and documentation are in English. |
| 2026-12-07 | Platforms | Windows, Linux, Android. No macOS for now (possible later if someone contributes it). |
| 2026-12-07 | Background service | **Optional.** The app works fully without admin rights, with everything that is possible without them. The app shows transparently what the service adds (see section 3.1). |
| 2026-12-07 | Disk & storage | Per-process I/O rates and spike drill-down without admin (phase 1); exact per-file I/O and the storage analyser (MFT + USN change journal, event-driven, no rescanning) in the optional service (phase 2). See section 2.2.1. |
| 2026-12-08 | History | **1 h at full resolution, 7 days downsampled, local only.** Downsampled buckets keep min/average/max, so short spikes stay visible. Both durations are adjustable; the settings show the expected disk space for the chosen values. |
| 2026-12-08 | Usability under load | **The task manager stays usable under full load** (usability principle 9 in section 2.5): bounded work per tick, skip instead of queue, input before rendering. |
| 2026-12-08 | Swap per process | Linux shows the exact swap per process. Windows has no per-process page file figure, so it shows "Not in RAM" (private memory outside the working set) and says that this is an upper bound. The page file in use comes from `\Paging File(_Total)\% Usage`, not from commit charge beyond RAM. |
| 2026-12-08 | macOS | **Early macOS build, made and tested in CI only** (GitHub's macOS runners; nobody on the team has a Mac). Not sandboxed, unsigned zip in each release plus build instructions; signing and notarisation once there are macOS users. macOS-specific collectors (GPU, connections, cores, launch agents, file locks) follow one by one. Updates the platform decision of 2026-12-07. |
| 2026-12-08 | MCP server | **Optional, read-only first.** A separate program `tm-mcp` (stdio, started by the assistant) reads live through `tm-core` and from the local history. The app's settings have one access level – **Off** (the default) / **Read** / **Read & write** (writing always includes reading, so no pointless combination can be set) – and each command one by one (collapsed); the server checks them on every call. Commands that change something (end, suspend, priority…) come later, off by default, each confirmed in the app; system processes and the app itself stay off-limits. In the MSIX as the command `tm-mcp`: an execution alias of the app itself that starts `tm-mcp.exe` (like `wt` in Windows Terminal) – the Store refuses hidden second applications; no admin rights needed. |
| 2026-12-08 | Live file changes | **Two layers.** The app watches the usual folders itself, without admin rights, while it runs (ReadDirectoryChangesW / FSEvents / inotify). The optional background service reads whole drives: the NTFS change journal (USN) on Windows – keeping its read position, so after a reboot it catches up on what changed meanwhile – and fanotify on Linux. Both feed the same rules (big new files, fast-growing caches, new files ≥ 1 MB); the app shows the service's findings next to its own, each once. Folder sizes are not yet kept up to date from the journal (a later step). |
| 2026-12-08 | Order of work | Everything that works without admin rights first; the features that need the elevated background service afterwards. |
| 2026-12-07 | Sampling rate | **Tiered, faster than the Windows Task Manager:** system totals every 100 ms (10 Hz), process list every 0.5–1 s, adjustable by the user; high-resolution mode via the service in phase 2 (see "Sampling rates" in section 4). |
| 2026-12-09 | Business model | **Free core, one-time Pro purchase, no subscription** (section 6.2). Free solves the problem; Pro adds comfort and reach (remote view, unlimited history, rules, several computers). The user's data stays theirs and exportable; no account, no telemetry; the code stays open source. |
| 2026-12-09 | Name | **Afterlag** (was the working title "a-better-taskmanager"; "Better Task Manager" is another product). It says when you open the app – after the lag – and what sets it apart: looking back. In the Store, the short description carries the question "why was my PC slow?". Only names change: the Store package identity, the Android application ID, the Dart package name, the background service's name and the folders where data is kept stay as they were, so updates and existing histories keep working. Website: `afterlag.nicolas-iot.eu`, the old `taskmanager.` subdomain redirects there. |
| 2026-12-09 | Visualisation | **Visualisation concept adopted** (section 2.6): small multiples with a focus chart, one shared timeline, fixed app colours, stacked areas (top 5 + "Other"), focus highlighting across charts. Built step by step, starting with app colours and focus. |
| 2026-12-17 | Name | **GlassTask** replaces Afterlag. Like glass, it makes the computer transparent: you see through to the task behind every load, now and a minute ago. As with the first rename, only names change: the Store package identity, the Android application ID, the Dart package name, the background service's name and the folders where data is kept stay as they were. The program file (`glasstask.exe` / `glasstask`), release files, export files (format tag `glasstask-export`) and the MCP server key follow the new name. Website: `glasstask.nicolas-iot.eu`; `afterlag.` and `taskmanager.` redirect there. |

## 8. Open questions

**Before phase 3 (remote & Android)**
- **Remote access on the LAN only, or also over the internet?** Recommendation: LAN first with QR-code pairing; internet via existing solutions (e.g. Tailscale), no relay server of our own.
- **Android distribution:** Play Store, F-Droid, or APK only?

**Before the public release**
- **Code signing on Windows** (certificate vs. distribution via winget/Microsoft Store).
- **Telemetry:** recommendation: none.

## 9. Sources: what users miss in the Task Manager

Collected 2026-12-07; complaints that recur across forums and reviews:
- Flat list instead of a process tree, graphs limited to 60 s, no command line, minimal service details,
  no way to find which process locks a file, "End task" that doesn't end:
  [XDA – Process Explorer](https://www.xda-developers.com/windows-task-manager-is-fine-but-i-prefer-process-explorer/),
  [XDA – System Informer](https://www.xda-developers.com/system-informer-task-manager-alternative/),
  [MakeUseOf](https://www.makeuseof.com/swapped-task-manager-for-17-year-old-free-app-that-runs-circles-around-it/)
- Kernel vs. user time and DPC/ISR hidden: [XDA – System Informer](https://www.xda-developers.com/system-informer-task-manager-alternative/)
- No per-process history ("what was using my CPU earlier?"):
  [Microsoft Q&A](https://learn.microsoft.com/en-us/answers/questions/3884075/how-do-i-identify-the-specific-program-causing-a-c),
  [guide](https://protagonistlabs.app/guides/see-past-cpu-usage-windows/)
- Periodic spikes from scheduled tasks, Defender, Windows Update: [Kleaner](https://kleaner.pro/en/blog/why-cpu-spikes-randomly)
- Confusing memory figures (in use, cached, committed): [How-To Geek](https://www.howtogeek.com/how-ram-usage-really-works-in-windows/),
  [HelpDeskGeek](https://helpdeskgeek.com/task-manager-ram-meaning-explained/)
- "Disk at 100 %" without a visible culprit: [Tom's Guide](https://forums.tomsguide.com/threads/windows-10-disk-100.420711),
  [Microsoft Q&A](https://learn.microsoft.com/en-us/answers/questions/2765161/task-manager-always-shows-100-disk-usage-how-to-ge)
- No full image path: [AnandTech forums](https://forums.anandtech.com/threads/windows-7-task-manager-is-horribly-gimped.2032307)
