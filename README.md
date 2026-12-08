# a-better-taskmanager

A cross-platform task manager (Windows, Linux, Android) that doesn't just show numbers but explains what your computer is actually doing.

Rust core + Flutter UI. Concept, roadmap and decisions: [docs/CONCEPT.md](docs/CONCEPT.md)

> Status: phase 0 done – scaffold with live CPU and RAM charts.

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
which the app reads. Release builds from CI include it next to the app.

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
