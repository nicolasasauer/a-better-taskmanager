# a-better-taskmanager

Ein plattformübergreifender Taskmanager (Windows, Linux, Android), der nicht nur Zahlen zeigt, sondern erklärt, was auf dem Rechner passiert.

Rust-Core + Flutter-UI. Details: [docs/CONCEPT.md](docs/CONCEPT.md)

> Status: Phase 0 – Grundgerüst mit Live-CPU- und RAM-Graphen.

## Aufbau

| Pfad | Inhalt |
|---|---|
| `crates/tm-core/` | Rust-Kern: Messwerte sammeln, Verlauf, Datenmodell – UI-unabhängig |
| `app/` | Flutter-App (Windows, Linux, Android) |
| `app/rust/` | Brücken-Crate: stellt `tm-core` über `flutter_rust_bridge` für Dart bereit |
| `app/lib/src/rust/` | Generierte Dart-Bindings (nicht von Hand bearbeiten) |

## Entwickeln

Voraussetzungen: [Rust](https://rustup.rs) (stable), [Flutter](https://docs.flutter.dev/get-started/install) (stable)
und für Linux-Builds `clang cmake ninja-build pkg-config libgtk-3-dev`.

```sh
# App starten (baut die Rust-Bibliothek automatisch mit)
cd app && flutter run -d linux        # bzw. -d windows

# Tests
cargo test --workspace
cd app && flutter test
cd app && flutter test integration_test -d linux   # echte Rust-Anbindung

# Nach Änderungen an app/rust/src/api/: Bindings neu erzeugen
cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked
cd app && flutter_rust_bridge_codegen generate
```

## Lizenz

Lizenziert unter einer der folgenden Lizenzen, nach Wahl:

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE))
- MIT License ([LICENSE-MIT](LICENSE-MIT))

Sofern nicht ausdrücklich anders angegeben, wird jeder Beitrag, der zur Aufnahme in dieses Projekt eingereicht wird, wie oben doppelt lizenziert, ohne zusätzliche Bedingungen.
