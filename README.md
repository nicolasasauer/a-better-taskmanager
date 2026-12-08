# a-better-taskmanager

A cross-platform task manager (Windows, Linux, Android) that doesn't just show numbers but explains what your computer is actually doing.

Rust core + Flutter UI. Concept, roadmap and decisions: [docs/CONCEPT.md](docs/CONCEPT.md)

> Status: phases 0 and 1 done, phase 2 in progress – details in [docs/CONCEPT.md, section 6.1](docs/CONCEPT.md#61-status-2026-12-08).

What it does today (Windows and Linux, no admin rights needed):

- Live charts sampled every 100 ms – CPU, memory, disk, network, GPU, paging and swap – with hover values,
  zoom (drag or Ctrl + wheel), pause and a timeline that scrolls back through the stored history.
- Click any moment to see which processes were busiest then; events mark CPU spikes, busy drives,
  swapping, swap growth, crashes and typical background work (antivirus, updates, indexing).
- Process list, tree and per-app groups with icons, a frozen order while you point at it, end process
  (tree) and priority.
- Details of a process (double-click or Enter): command line, owner, parent, threads, who published and
  signed the program (Windows), its recent CPU and memory, how many cores it keeps busy (and on Linux which);
  suspend/resume, choose CPU cores, look it up online.
- Memory pressure in plain words, commit charge, and how much of each process is out of RAM.
- Network connections per process, disk active time per drive, GPU per engine and video memory.
- Who is locking a file, startup programs, services, a storage analyser with cleanup suggestions.
- A page that says what works on this computer and what the optional background service adds.
- Light and dark theme, English and German, layouts from phone to wide screen.

## Screenshots

The overview during a build, an antivirus scan and a backup: event markers show where each began.

![Overview, dark](docs/screenshots/overview-dark.png)

| Process details | Phone (German, dark) |
|---|---|
| ![Process list with the details of a browser process](docs/screenshots/process-details.png) | ![Overview on a phone, in German](docs/screenshots/phone-de-dark.png) |

<details><summary>Overview, light</summary>

![Overview, light](docs/screenshots/overview-light.png)

</details>

The pictures come from a scripted demo (`app/tool/readme_screenshots_test.dart`), not from a real computer;
`cd app && flutter test tool/readme_screenshots_test.dart --update-goldens` renders them again.

## Layout

| Path | Contents |
|---|---|
| `crates/tm-core/` | Rust core: metric collection, history, data model – UI-independent |
| `crates/tm-agent/` | Optional background service: records the history while the app is closed |
| `app/` | Flutter app (Windows, Linux, Android) |
| `app/rust/` | Bridge crate `tm_bridge`: exposes `tm-core` to Dart via `flutter_rust_bridge` |
| `app/lib/src/rust/` | Generated Dart bindings (do not edit by hand) |
| `tools/make_icon.py` | Draws the app icon in every size the platforms need (needs Pillow) |

## Development

Requirements: [Rust](https://rustup.rs) (stable), [Flutter](https://docs.flutter.dev/get-started/install) (stable),
and for Linux builds `clang cmake ninja-build pkg-config libgtk-3-dev`.

```sh
# Run the app (builds the Rust library automatically)
cd app && flutter run -d linux        # or -d windows

# Tests
cargo test --workspace
cd app && flutter test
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

## Releases

Downloads are on the [releases page](https://github.com/nicolasasauer/a-better-taskmanager/releases):
a zip and an MSIX package for Windows, a tar.gz for Linux, and APKs for Android. The version is shown in the app
when you click its icon or title.

To publish one, start the **Release** workflow in the Actions tab and choose *patch*, *minor* or *major*; it
counts up from the last `v*` tag, builds every package on Windows, Linux and Android, tags the commit and publishes
the release. *Dry run* builds everything without publishing. Signing is optional and comes from repository
secrets (see the top of `.github/workflows/release.yml`): without them the APKs carry a debug key and the MSIX
is unsigned, ready for uploading to the Microsoft Store.

## Contributing

Documentation changes may go directly to `main`; features and code changes go through pull requests.
CI (formatting, lints, tests, builds) runs on Linux and Windows for every pull request.

## License

Licensed under either of

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE))
- MIT License ([LICENSE-MIT](LICENSE-MIT))

at your option.

Unless you explicitly state otherwise, any contribution intentionally submitted for inclusion in this project
shall be dual licensed as above, without any additional terms or conditions.
