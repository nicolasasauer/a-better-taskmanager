# CLAUDE.md

## Project
GlassTask (formerly Afterlag, originally the working title a-better-taskmanager) – a cross-platform task manager (Windows, Linux, Android as a remote viewer)
with a Rust core and a Flutter UI. Concept and decisions: `docs/CONCEPT.md`.
Open source, licensed under MIT OR Apache-2.0. The repository is meant to be public – never commit
private data, secrets or local paths.

## Language
- English first: code, comments, commits, documentation and the default UI language are English.
- UI strings go through localisation (English default, German optional) – no hard-coded user-facing text.
- Reply to people in the language they write in.

## Usability
- Usability ("Bedienbarkeit") is a first-class requirement. Follow the usability principles in
  `docs/CONCEPT.md` (section 2.5) for every UI change, and check new UI with a rendered screenshot
  (nothing jumps, state is visible, works in English and German, light and dark, narrow and wide).

## Git workflow
- **Documentation** (`docs/`, `README.md`, `CLAUDE.md`, other documentation-only files) may be committed and pushed directly to `main`.
- **Features and code changes** go to `main` only via pull requests – develop on a separate branch, then open a PR.
- Do not rewrite the history of `main`: it auto-closes open pull requests.
