# CLAUDE.md

## Projekt
a-better-taskmanager – plattformübergreifender Taskmanager (Windows, Linux, Android als Remote-Viewer)
mit Rust-Core und Flutter-UI. Konzept: `docs/KONZEPT.md`.
Das Projekt soll perspektivisch Open Source werden – keine privaten Daten, Secrets oder internen Pfade einchecken.

## Git-Workflow
- **Dokumentation** (`docs/`, `README.md`, `CLAUDE.md`, andere reine Doku-Dateien) darf direkt auf `main` committet und gepusht werden.
- **Features und Codeänderungen** kommen ausschließlich über Pull-Requests auf `main` – auf einem eigenen Branch entwickeln, dann PR öffnen.
- Commit-Nachrichten auf Englisch.

## Kommunikation
- Antworten an den Nutzer auf Deutsch.
- Aufwandsschätzungen in Token und in % des wöchentlichen Claude-Pro-Nutzungslimits angeben.
