# GlassTask

*Formerly "Afterlag", originally "a-better-taskmanager".* A task manager for Windows and Linux (Android to follow) that doesn't just show numbers but **explains what your
computer is doing – and what it was doing a minute ago**.

![The overview during a build, an antivirus scan and a backup](docs/screenshots/overview-dark.png)

## Why GlassTask?

Most task managers show a snapshot of *now*: a list that keeps jumping and numbers without context. By the time you
look, the spike that froze your PC is gone. This one is built around the questions you actually have:

- **"What just happened?"** – It keeps a history: 100 ms live, then hours and days on disk, and with the optional
  background service even while the app is closed. Scroll back, click any moment and see which processes were busy
  then.
- **"Why?"** – Markers on the charts name the usual hidden causes: an antivirus scan, Windows Update, the search
  indexer, a crash, swapping, a drive at its limit. Memory is described in plain words (*relaxed*, *tight*,
  *swapping*) instead of a bare "87 %".
- **"Which program is it?"** – Processes are grouped by app (one *Firefox* instead of twelve `firefox.exe`) or shown
  as a tree, with program icons. While you point at the list, its order stays put, so you hit the row you aimed for.
  The search forgives typos and also looks at command lines and publishers; the columns are yours to choose.
- **"Who is using my network, GPU, disk?"** – Every resource per process: connections, GPU engines and video memory,
  disk rates, memory that is out of RAM, how many cores a process keeps busy.
- **"Can I trust this process?"** – Details show the command line, owner, parent and, on Windows, who published and
  signed the program – checked offline.
- **Everyday chores in one place** – who is locking a file, what starts with the computer, which services run, what
  fills the disk (with cleanup suggestions).
- **No admin rights needed** – everything above works as a normal user; a page says what works on this computer and
  what the optional background service would add.
- **Yours** – open source (MIT or Apache 2.0), no account, no telemetry. It only goes online when you ask it to
  (*Search the web*). Export the process list or the history as CSV or JSON at any time
  ([column reference](docs/EXPORT.md)).

| Process details | On a phone (German, dark) |
|---|---|
| ![Process list with the details of a browser process](docs/screenshots/process-details.png) | ![Overview on a phone, in German](docs/screenshots/phone-de-dark.png) |

<details><summary>Overview, light</summary>

![Overview, light](docs/screenshots/overview-light.png)

</details>

The pictures come from a scripted demo (`app/tool/readme_screenshots_test.dart`), not from a real computer;
`cd app && flutter test tool/readme_screenshots_test.dart --update-goldens` renders them again.

## What it does today

> Status: phases 0 and 1 done, phase 2 in progress – details in [docs/CONCEPT.md, section 6.1](docs/CONCEPT.md#61-status-2026-12-08).
> Concept, roadmap and decisions: [docs/CONCEPT.md](docs/CONCEPT.md). Rust core + Flutter UI.

Windows and Linux, no admin rights needed:

- Live charts sampled every 100 ms – CPU, memory, disk, network, GPU, paging and swap – with hover values,
  zoom (drag or Ctrl + wheel), pause (the charts also hold still while the mouse is on one) and a timeline that scrolls back through the stored history.
- Click any moment to see which processes were busiest then; events mark CPU spikes, busy drives,
  swapping, swap growth, crashes and typical background work (antivirus, updates, indexing).
- Process list, tree and per-app groups with icons, a frozen order while you point at it, end process
  (tree) and priority.
- Details of a process (double-click or Enter): command line, owner, parent, threads, who published and
  signed the program (Windows), its recent CPU and memory, how many cores it keeps busy (and on Linux which);
  suspend/resume, choose CPU cores, look it up online.
- Memory pressure in plain words, commit charge, and how much of each process is out of RAM.
- Network connections per process, disk active time per drive, GPU per engine and video memory.
- Who is locking a file, startup programs, services, a storage analyser with cleanup suggestions that
  remembers earlier analyses and shows which folders grew since (caches marked).
- A page that says what works on this computer and what the optional background service adds.
- An optional MCP server, so an AI assistant can read what the computer is doing (see [below](#ai-assistants-mcp)).
- Optionally starts with Windows (or at sign-in on Linux), minimised to the taskbar.
- Light and dark theme (following Windows or chosen), English and German, layouts from phone to wide screen.

## Layout

| Path | Contents |
|---|---|
| `crates/tm-core/` | Rust core: metric collection, history, data model – UI-independent |
| `crates/tm-agent/` | Optional background service: records the history while the app is closed |
| `crates/tm-mcp/` | Optional MCP server: lets an AI assistant read what the computer is doing |
| `app/` | Flutter app (Windows, Linux, macOS, Android) |
| `app/rust/` | Bridge crate `tm_bridge`: exposes `tm-core` to Dart via `flutter_rust_bridge` |
| `app/lib/src/rust/` | Generated Dart bindings (do not edit by hand) |
| `tools/make_icon.py` | Draws the app icon in every size the platforms need (needs Pillow) |
| `tools/measure-footprint.ps1` | Measures GlassTask's own CPU, memory, handles, threads and disk writes on Windows over a while (leak check) |

## Development

Requirements: [Rust](https://rustup.rs) (stable), [Flutter](https://docs.flutter.dev/get-started/install) (stable),
for Linux builds `clang cmake ninja-build pkg-config libgtk-3-dev`, for macOS builds Xcode (see [macOS](#macos)).

```sh
# Run the app (builds the Rust library automatically)
cd app && flutter run -d linux        # or -d windows

# Tests
cargo test --workspace
cargo build -p tm_bridge && cd app && flutter test   # the widget tests load the Rust core
cd app && flutter test integration_test -d linux   # real Rust backend

# After changing app/rust/src/api/: regenerate the bindings
cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked
cd app && flutter_rust_bridge_codegen generate
```

## Background service

`tm-agent` is optional. The app installs and removes it from the page *What works on this computer*
(it asks for administrator / root rights once); by hand:

```sh
cargo build --release -p tm-agent
sudo target/release/tm-agent install     # Windows: in an administrator prompt, without sudo
sudo target/release/tm-agent uninstall   # also deletes the history it recorded
target/release/tm-agent run --data /tmp/agent --for 10   # try it in the foreground
```

Installing copies the program to a folder only administrators can write to (`/usr/local/lib/a-better-taskmanager`,
`%ProgramFiles%\a-better-taskmanager`) and registers it as a systemd unit / Windows service. It samples once a
second at low priority and writes to `/var/lib/a-better-taskmanager` (`%ProgramData%\a-better-taskmanager`),
which the app reads. The Windows zip and the Linux archive of each release include it next to the app.

## AI assistants (MCP)

An AI assistant on the same computer – Claude Desktop, Claude Code or any other
[MCP](https://modelcontextprotocol.io) client – can ask the task manager what is going on: "Why was my PC slow ten
minutes ago?", "What is using the network?", "Which program keeps this file open?", "What fills my drive?". The optional server `tm-mcp`
ships next to the app in the Windows zip, the Linux archive and the macOS app; the Windows app package (MSIX) has it
as the command `tm-mcp`. It needs no administrator rights and **only reads** – system overview, processes and their details, connections, the history with its events, file
users, startup programs, services and the storage analyses (how full each drive is, the folder tree of the last
analysis level by level, and what grew between analyses) – and changes nothing.

It is **off until you allow it**: in the app, *Settings → AI assistants (MCP)* sets what assistants may do – *Off*,
*Read* or later *Read & write* (changing commands, each confirmed in the app) –, turns single commands off, and has
the configuration to copy, for example:

```json
{ "mcpServers": { "glasstask": { "command": "C:\\Program Files\\a-better-taskmanager\\tm-mcp.exe" } } }
```

or for Claude Code: `claude mcp add glasstask -- /path/to/tm-mcp`. What a command reads goes to the AI
service the assistant uses; turn off what it shouldn't see. The history is read from where the app keeps it, so it
is there once the app has run. With the Store app, give `tm-mcp` itself as the command – no `cmd /c` around it.
Several assistants may run it at the same time: it only reads.

## macOS

macOS support is early: the app builds and its tests run on GitHub's macOS runners, but nobody on the
team has a Mac yet, so it has not been tried by hand – reports are welcome. CPU, memory, processes (list,
tree, apps, end, priority), drives, history and the storage analyser work; what is built on Windows or Linux
interfaces (GPU, connections per process, cores per process, services, startup programs, file locks,
the background service) says "not supported" for now.

**Release zip:** unpack it and move *GlassTask* to Applications. The app is not signed or
notarised (that needs a paid Apple developer account), so the first start needs a right-click on the app →
*Open* → *Open*; after that it starts normally.

**Build it yourself** (Xcode from the App Store, then once `xcode-select --install`):

```sh
rustup target add aarch64-apple-darwin x86_64-apple-darwin
cd app
flutter build macos --release
open build/macos/Build/Products/Release/a_better_taskmanager.app
```

A self-built app runs without the warning. `flutter run -d macos` starts it in debug mode.

## Releases

Downloads are on the [releases page](https://github.com/nicolasasauer/glasstask/releases):
a zip and an MSIX package for Windows, a tar.gz for Linux, a zip for macOS (early, unsigned) and APKs for Android. The version is shown in the app
when you click its icon or title.

To publish one, start the **Release** workflow in the Actions tab and choose *patch*, *minor* or *major*; it
counts up from the last `v*` tag, builds every package on Windows, Linux, macOS and Android, tags the commit and publishes
the release. *Dry run* builds everything without publishing. Signing is optional and comes from repository
secrets (see the top of `.github/workflows/release.yml`): without them the APKs carry a debug key and the MSIX
is unsigned, ready for uploading to the Microsoft Store.

## Contributing

Documentation changes may go directly to `main`; features and code changes go through pull requests.
CI (formatting, lints, tests, builds) runs on Linux, Windows and macOS for every pull request.

## License

Licensed under either of

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE))
- MIT License ([LICENSE-MIT](LICENSE-MIT))

at your option.

Unless you explicitly state otherwise, any contribution intentionally submitted for inclusion in this project
shall be dual licensed as above, without any additional terms or conditions.

The app bundles the fonts [Inter](https://github.com/rsms/inter) and
[JetBrains Mono](https://github.com/JetBrains/JetBrainsMono), both under the SIL Open Font License 1.1
(`app/assets/fonts/*-OFL.txt`); the About dialog lists their licences.
