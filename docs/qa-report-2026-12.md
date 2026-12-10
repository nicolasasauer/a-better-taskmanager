# QA report – December 2026

Systematic QA of Afterlag on 2026-12-10, on `main` after PRs #64–#67 (sensors, export, fuzzy search,
columns, status sentence, stacked areas). The sensors (#64) merged last and got a shorter, code-reading check.

**In short:** 30 bugs were found. 27 are fixed, each with a test that failed before the fix. 3 are
left open, with the reason given below. Everything that only a real Windows or macOS machine can
show is listed as a checklist at the end.

## 1. How it was tested

| Method | What | Where |
|---|---|---|
| Rust unit and integration tests | collector, history store, storage history, actions, agent, MCP server, export | `cargo test --workspace` (Linux) |
| Flutter widget tests | every page, fed with fixtures (`test/helpers.dart`); the whole app via `TaskManagerApp` | `flutter test` (headless) |
| Edge-case suite (new) | the whole app with 3000 processes with awkward names, extreme values, 1 and 128 cores, no swap/GPU, three window sizes, EN/DE, light/dark, clock jumps, every process ending at once, a failing and slow file-activity check | `app/test/qa_edge_cases_test.dart` |
| Real-program tests (new) | `tm-agent` stopped by SIGTERM; per-process CPU from the real collector while a thread spins; priority and affinity on a multi-threaded child | `crates/tm-agent/tests/record.rs`, `crates/tm-core/tests/process_cpu.rs`, `actions/tests.rs` |
| Exploratory runs of the real app | debug build on Linux under Xvfb, driven with `xdotool`: overview, processes, connections, file locks, startup/services, storage, a keyboard-only end-process flow | screenshots in this session; findings below |
| Code reading | two independent read-only audits (Rust core/agent/MCP; Dart model/UI logic), with every finding checked against the code and then reproduced with a test or rejected | – |
| Security basics | MCP server (JSON-RPC robustness, path arguments), CSV export (formula injection), agent IPC files | tests in `tm-mcp`, `export.rs` |

**Final state:** `cargo test --workspace`, `cargo clippy -D warnings`, `cargo fmt --check`,
`flutter analyze`, `dart format --set-exit-if-changed` and `flutter test` all pass (Rust: 226 tests, Flutter: 410).

Note for local runs: since #65 the Flutter tests load the Rust core, so run `cargo build -p tm_bridge`
before `flutter test`. CI does this already.

## 2. Test plan per feature

Results: ✅ passed · 🔧 bug found and fixed · ⚠️ bug found, not fixed · 🪟 can only be checked on Windows/macOS (see section 5).

| Feature | Cases | Result |
|---|---|---|
| Live charts | 0/100 %, TB values, 1 and 128 cores, no swap/GPU/paging data, empty and single-point series, NaN/∞ ceilings, the clock set back or jumping ahead | 🔧 the charts froze after the clock was set back; 🔧 NaN/∞ crashed the axis ceiling |
| Stacked areas per app | sum against the total; afterlag on the real app | 🔧 on Linux every process read about 10× too high (the stack reached 100 % at a 42 % total) |
| Timeline, rewind, zoom, spike drill-down | stored history across downsampling, empty history, clock changes | 🔧 history store (see below); ✅ the rest |
| Process list, tree, groups | 3000 processes, long/RTL/emoji/empty names, processes ending while selected or hovered, all ending at once, frozen order while an app gains/loses a process | 🔧 a frozen row jumped when its app changed between one and two processes; ✅ the rest |
| Process details and actions | end, end tree, suspend, priority, affinity, a PID reused, a process gone, slow readings under load, keyboard only | 🔧 Linux priority/affinity only reached the main thread; 🔧 every action failed with "changed" after an NTP clock step; 🔧 core readings piled up under load; 🔧 rows could not be selected by keyboard |
| Connections | real list, empty filter | ✅ |
| Storage analyser and history | drive matching, a clock ahead, recent files across DST | 🔧 `/home2` was filed under `/home`; 🔧 a future-dated row forced a write on every check; 🔧 "Yesterday" never matched after a DST change; 🔧 the app's 5-second throttle stalled after the clock went back |
| Who locks this file | real lookup on the real app (found Xvfb holding its log); MCP variant with network paths | ✅ app; 🔧 MCP accepted UNC paths |
| Startup items, services | real page (empty in the container) | ✅ (Linux only) 🪟 |
| History store, retention, downsampling | clock jumping ahead and back, re-downsampling, damaged file, missing folder, disk full (write errors) | 🔧 downsampling stopped after a clock jump; 🔧 re-downsampled minutes stored processes/devices twice; 🔧 a damaged file disabled history for good |
| Background service tm-agent | SIGTERM, status heartbeat, tick cadence, old version | 🔧 systemd stop/reboot lost up to a minute; 🔧 a process list only every other second; 🔧 a future heartbeat counted as running; ⚠️ old version not detected |
| Settings persistence | unknown values, garbage, damaged `shared_preferences.json`, read-only folder | 🔧 a damaged settings file stopped the app from starting |
| MCP server tm-mcp | malformed JSON, non-UTF-8, empty batch, non-object, CRLF config, access off/read, path arguments | 🔧 three JSON-RPC deviations; 🔧 UNC paths (Windows NTLM leak); ✅ CRLF (reported by the audit, but disproved by a test) |
| Export (CSV/JSON) | quoting, control characters, formula injection | 🔧 formulas were still evaluated by spreadsheets |
| Fuzzy search | very long pasted queries, 3000 processes | 🔧 ~0.7 s per pass for a 300-letter word |
| Localisation EN/DE | key sets of both ARB files, placeholders, hard-coded strings, every page in DE at three sizes | 🔧 two hard-coded strings; ✅ identical key sets |
| Sensors (#64): temperatures, fans, clock, battery | no battery (desktop), no sensors (VM), a battery with `charge_full = 0`, placeholder temperatures (0, −273, 255 °C), unconnected fans at 0 RPM | ✅ by code and the PR's fixture trees (`tests/fixtures/sensors/{vm,desktop,laptop,laptop-charge}`); 🪟 Windows counters |
| Light/dark, window sizes | 360×640, 800×600, 1920×1080, both themes, with extreme data | ✅ no overflow or exception |
| Units and numbers | byte units at boundaries, percent of the machine, totals against parts | 🔧 `1,048,575 B` showed "1,024.0 KB"; 🔧 see per-process CPU |
| App minimised for hours | bounded buffers, timers | ✅ the windows are time-bounded; ⚠️ the app-name table grows (see section 4) |
| Rapid toggling, double clicks | theme toggle, slow async calls | 🔧 overlapping polls (core readings, file activity) |
| Keyboard only | search → list → end → confirm | 🔧 no way to select a row by keyboard; ✅ Enter in the confirmation cancels (safe default) |
| Denied permissions | other users' processes (EPERM → "access denied"), unreadable `/proc` entries | ✅ |

## 3. Bugs fixed

Each has a regression test. **Bold** marks the severe ones.

**History and clocks**
1. **History store:** after the clock jumped ahead and was corrected, `downsampled_until` stayed in the future, so nothing was downsampled until the clock caught up and the long history stayed empty. → It now restarts from the oldest full-resolution minute. Test: `keeps_downsampling_after_the_clock_jumped_ahead_and_back`.
2. History store: downsampling a minute again (after the clock went back) stored processes and devices twice. → `downsample` replaces its buckets. Test: `downsamples_minutes_again_without_duplicates_after_the_clock_went_back`.
3. **History store:** a damaged `history.sqlite3` (not a database, or corrupt) made the app run without history for good and stopped `tm-agent` from starting at all. → It is renamed to `history.sqlite3.damaged-<time>` and a new one is started. Test: `sets_a_damaged_database_aside_and_starts_anew`.
4. **Live charts:** every buffer ignored samples older than the newest one, so after the clock was set back (manually, or by NTP) the charts froze until the clock caught up, while the process list kept updating. → The windows start afresh when a sample is more than 1 s older than the one before. Tests: `keeps charting after the clock is set back`, `a small step back (jitter) keeps the history`.
5. **Actions after a clock step (Linux):** listed start times came from a long-lived sysinfo `System`, which keeps the boot time from when it was created. Actions check with a fresh one. After an NTP step, end, suspend, priority, affinity and details all failed with "changed". → Start times follow the current boot time. Test: `start_times_follow_a_clock_step`.
6. Agent status: a heartbeat far in the future counted as running. Test: `a_heartbeat_far_in_the_future_is_not_fresh`.
7. Storage history: one row written while the clock was ahead made every later check (every 5 s) write a row. Test: `a_row_from_the_future_does_not_force_writes`.
8. App: the 5-second drive-space throttle stalled after the clock went back. Test: `space_checks_resume_after_the_clock_went_back`.
9. Recent files: "Yesterday" was "24 h before midnight", which is 23:00 or 01:00 across a DST change, so it never matched. Test: `the day before a daylight-saving change…` (only meaningful under a DST time zone, e.g. `TZ=Europe/Berlin`).

**Correct numbers**

10. **Per-process CPU on Linux was about 10× too high.** sysinfo divides a process's CPU time since the last *process* refresh (1 s) by the machine's CPU time since the last *CPU* refresh (100 ms). Seen on the real app: afterlag at 100 % with a 42 % total, and the stacked areas, the status sentence and the history inherit it. → The collector computes it from the CPU time over the real elapsed time. Tests: `process_cpu_is_a_share_of_the_whole_machine_at_the_usual_rates` (real collector; 100 % before, ≈ 25 % now on 4 cores), `own_cpu_percent_is_a_share_of_the_machine`.
11. GPU per process read 0 % instead of "unknown" when the GPU reports no engine figures (NVIDIA, nouveau, radeon on Linux) and on machines without a GPU (seen on the real app in the container). Test: `gpu_per_process_only_where_the_gpu_reports_engines`.
12. `formatBytes` chose the unit before rounding: `1,048,575 B` showed "1,024.0 KB". Test in `format_test.dart`.
13. Chart ceilings threw on NaN/∞. Test: `ceilings cope with values that are not numbers`.

**Background service**

14. **`tm-agent` on Linux had no signal handler.** systemd's stop, restart and every shutdown killed it with up to a minute of buffered samples unwritten (often the minute before a reboot) and the heartbeat left behind. → It stops cleanly on SIGTERM, SIGINT and SIGHUP. Test: `a_termination_signal_writes_the_buffer_and_removes_the_status` (real program).
15. With 1-second ticks and a 1-second process interval, the process list (with drives, network, GPU and paging) was recorded only every other second, because the refresh itself takes time. Test: `a_list_on_every_tick_when_ticks_match_the_process_interval`.

**Actions and interaction**

16. Linux: nice values and CPU masks are per thread, so priority and affinity changed only the main thread. "Low priority" on a browser or game did almost nothing. Test: `priority_and_affinity_reach_every_thread`.
17. The Apps view while hovered (frozen order): a row jumped to the end when its app went from one process to two or back, because the row key changed. Tests in `process_arrangement_test.dart`.
18. The details sheet's per-core reading had no in-flight guard. Under load the calls overlapped (3 at once in the test) and used wrong intervals. Test: `a slow core reading is not asked for again meanwhile`.
19. The 3-second file-activity check overlapped when slow and threw an uncaught error every 3 s when it failed. Test in `qa_edge_cases_test.dart`.
20. Keyboard only: a row could not be selected without the mouse. → Down in the search moves to the list, Up/Down move the selection, Delete/Enter act. Enter in the confirmation still cancels. Test: `selects with the keyboard alone…`.
21. Fuzzy search: typo and word-start matching of long pasted words cost ~0.7 s per pass over 3000 processes (debug build). → Words over 32 letters match as substrings only. Test in `fuzzy_match_test.dart`.

**Robustness and security**

22. **A cut-short `shared_preferences.json`** (its write is not atomic) made `json.decode` throw before `runApp`, so **the app did not open at all**. → The file is set aside and the app starts, with in-memory settings if needed. Tests: `loading` group in `app_settings_test.dart`.
23. `mount_of` matched string prefixes: `/home2/x` was filed under `/home`. Test: `mount_of_matches_whole_folder_names_only`.
24. **CSV export, formula injection (OWASP):** formulas were only quoted, but quotes are gone after the import, so a process named `=HYPERLINK(…)` or `=cmd|…` was still evaluated. → A leading `'` is added. Test: `csv_keeps_formulas_from_being_evaluated` (the old test asserted the unsafe output).
25. **MCP `file_users` accepted network paths.** On Windows, looking at `\\host\share` authenticates to that host and hands it the user's NTLM hash, and an assistant can be steered by what it reads. → Network and device paths are refused. Test: `file_users_refuses_network_and_device_paths`.
26. MCP JSON-RPC: an empty batch and non-object messages got no answer, and a non-UTF-8 line ended the server. Test: `answers_invalid_requests`, plus a manual check with a binary line.
27. Two hard-coded UI strings (the sampling-interval button and the disk rate in the details) now go through localisation.

## 4. Found, not fixed

| # | What | Why not fixed |
|---|---|---|
| 28 | **An old `tm-agent` is not detected.** The app shows the service's version but never compares it with its own, so after an app update the old service binary keeps recording until it is reinstalled. | Needs a product decision and UI ("update the service?"). The data stays compatible: the app reads older databases. |
| 29 | **The live app-name table grows** (`LiveAppStacks._ids/_names` are never pruned). With short-lived, uniquely named processes (`kworker/…`, build tools) it keeps growing while the app runs, and `stack()` allocates per known name. It is cleared on a clock change. | Low impact. Pruning needs care with the cached stacks; left for a focused change. |
| 30 | **A PID reused while a "who locks this file" result is shown.** The page looks the holder up by PID only, so after reuse "End" targets the new process (the confirmation names it). | Rare. Matching the name as well is not safe: on Windows the holder's name comes from the Restart Manager ("Microsoft Word", not `WINWORD.EXE`), so End would always report "gone". A proper fix carries the start time from `tm_core::file_users`, an API change for its own PR. |

These were also observed and are not bugs: in the container, Xvfb without a window manager gives keyboard
focus to the window under the pointer (a test-setup artefact); the confirmation dialog focuses "Cancel"
on purpose.

## 5. Manual checklist for Windows and macOS (owner)

These code paths cannot run on Linux. Please check them on a real machine.

**Windows**
- [ ] Per-process CPU in the process list matches Task Manager's "Details" tab within a few percent, with the default 100 ms sampling (the Linux fix does not touch Windows).
- [ ] Protected processes (e.g. `MsMpEng.exe`, `csrss.exe`): End, priority and details report "access denied", not "changed". The audit suspects `nt_process` start times differ from sysinfo's for them.
- [ ] Change the clock by a minute (Settings → Time, or `w32tm /resync` after a manual change): the charts keep moving, and End still works on a process started before the change.
- [ ] Service: `tm-agent install`, then reboot. History has no gap at the shutdown (the Windows service handles Stop and Shutdown; please confirm).
- [ ] Install an older build's service, then update the app: what does the app show? (see #28)
- [ ] Damaged settings: with the app closed, cut `%APPDATA%\…\shared_preferences.json` in half. The app must open; the file is renamed `…json.damaged-<time>`.
- [ ] Damaged history: put garbage into `history.sqlite3`. The app and the service start, and the file is set aside.
- [ ] GPU per process on NVIDIA, AMD and Intel: values match Task Manager's GPU column. No GPU (VM): the column shows "–".
- [ ] File locks: a Word document open in Word → Word is listed; End works. In the MCP tool, `\\server\share\file` is refused.
- [ ] CSV export opened in Excel: a process named `=1+1` shows as text `'=1+1`, not `2`.
- [ ] MSIX: the `tm-mcp` alias starts; a Claude Desktop config with it answers `tools/list`.
- [ ] High DPI (150 %, 200 %) and a 4K monitor: no blurry icons, nothing cut off. A narrow window snapped to a third of the screen.
- [ ] Keyboard only: Ctrl+F, Down, Up, Delete, Tab, Enter on the processes page; Narrator reads the row and the dialog.
- [ ] Startup items and services: disable/enable a startup entry and a service (with and without admin); the UAC prompt appears where needed.
- [ ] Sleep and resume for an hour with the app open: charts resume, there are no gaps in the service's history apart from the sleep itself, and no burst of samples.
- [ ] Sensors without admin: temperatures, fans and battery match HWiNFO or the BIOS; a desktop without a battery shows no battery tile; unplugging a laptop switches the state at once.
- [ ] 128+ logical processors (or a VM with many vCPUs): the per-core chart layout and affinity dialog work (processor groups above 64!).

**macOS** (CI-only platform so far)
- [ ] The app starts from the zip. The CPU, memory, network and process list values match Activity Monitor.
- [ ] Per-process CPU: sysinfo on macOS has its own computation; compare with Activity Monitor under load (one busy core of N should read about 100/N %).
- [ ] Priority change: the error message without rights; affinity is shown as unsupported.
- [ ] Light/dark follows the system; the window works at the smallest size.
