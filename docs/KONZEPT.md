# a-better-taskmanager – Konzept

> Ziel: Ein Taskmanager, der nicht nur Zahlen zeigt, sondern **erklärt, was gerade auf dem Rechner passiert** –
> mit besseren Graphen, Verlauf statt Momentaufnahme und klaren Antworten auf Fragen wie
> *„Warum ist mein PC gerade langsam?"* oder *„Wer frisst seit 10 Minuten meine Bandbreite?"*

---

## 1. Was ist am Windows-Taskmanager schlecht?

| Problem | Folge | Unsere Antwort |
|---|---|---|
| Nur Momentaufnahme, Liste springt ständig | Spitzen sind weg, bevor man sie sieht | **Zeitleiste mit Verlauf** (zurückspulen, pausieren) |
| Prozesse statt Anwendungen | 40× `chrome.exe`, 30× `svchost.exe` | **Gruppierung nach App / Dienst / Container** |
| Zahlen ohne Kontext | „87 % RAM" – ist das schlimm? | **Bewertung + Erklärung** („Speicherdruck hoch, Auslagerung aktiv") |
| Netzwerk & GPU pro Prozess kaum sichtbar | Bandbreitenfresser unauffindbar | **Alle Ressourcen pro App**, inkl. Verbindungen |
| Keine Ursachenanalyse | Nutzer rät | **„Was ist los?"-Ansicht** mit Top-Verursachern |

---

## 2. Funktionsumfang

### 2.1 Kern (MVP)
1. **„Was ist los?"-Dashboard** – eine Startseite, die in einem Satz + Ampel zusammenfasst:
   *„Hohe CPU-Last durch `Visual Studio Code` (3 Prozesse, 62 %) seit 2 min."*
2. **Live-Graphen** für CPU (gesamt + pro Kern), RAM, Disk, Netzwerk, GPU – flüssig (≥ 10 fps), mit Hover-Werten.
3. **Gestapelte Flächendiagramme pro App**: Nicht nur „CPU 70 %", sondern *wer* die 70 % ausmacht – über die Zeit.
4. **Prozessbaum mit App-Gruppierung** (Eltern/Kind, Dienste unter `svchost` aufgelöst, Browser-Tabs wenn möglich).
5. **Verlauf / Zeitreise**: Ringpuffer der letzten 1–24 h, Zeitleiste zum Zurückscrollen, „Pause".
6. **Prozess-Details**: Pfad, Signatur/Herausgeber, Kommandozeile, Startzeit, Threads, Handles, geöffnete Dateien, Netzwerkverbindungen, Ressourcenverlauf.
7. **Aktionen**: Beenden, Prozessbaum beenden, Priorität/Affinität, Suspend/Resume, Ordner öffnen, online nachschlagen.

### 2.2 Bessere Einblicke (Phase 2)
- **RAM-Treemap / Sankey**: Wie teilt sich der Speicher auf? (Apps, Cache, Kernel, Komprimiert, Standby, Auslagerung)
- **Disk-Aktivität**: Welche Datei wird gerade von wem gelesen/geschrieben (Live-Liste + Heatmap).
- **Netzwerk-Ansicht**: Verbindungen pro App, Ziel-Host/Land, Bandbreite pro App, optional Karte.
- **GPU**: Auslastung pro Engine (3D, Video-Decode, Compute) und VRAM pro Prozess.
- **Temperaturen, Taktraten, Lüfter, Akku/Energie** (Energieverbrauch-Schätzung pro App).
- **Autostart & Dienste** mit „Einfluss auf Bootzeit".
- **Ereignis-Markierungen** in der Zeitleiste: Prozess gestartet/beendet, Spitze, Windows-Update, Absturz.

### 2.3 Intelligenz (Phase 3)
- **Anomalie-Erkennung**: „`SearchIndexer` braucht 5× mehr Disk als üblich".
- **Speicherleck-Erkennung**: stetig wachsender Private-Bytes-Verlauf → Warnung.
- **Snapshots vergleichen**: Zustand jetzt vs. vor einer Stunde / gestern.
- **Benachrichtigungen & Regeln**: „Wenn App X > 2 GB RAM → Hinweis".
- **„Ist dieser Prozess vertrauenswürdig?"** – Signaturprüfung, ungewöhnlicher Pfad, ohne Fenster, etc.
- Optional: lokale Erklärtexte zu bekannten Prozessen (Wissensdatenbank).

### 2.4 Komfort
- **Mini-Overlay / Tray-Widget** (immer im Vordergrund, kompakte Sparklines).
- Tastatur-first, Suche/Filter überall (Fuzzy-Suche), Spalten frei konfigurierbar.
- Dark/Light, Farbschema konsistent: jede App behält über alle Graphen hinweg ihre Farbe.
- Export (CSV/JSON) und Teilen eines Snapshots.

---

## 3. Plattformen – realistische Erwartungen

| Plattform | Was geht | Einschränkungen |
|---|---|---|
| **Windows** | Alles (Hauptziel) | Per-Prozess-Netzwerk & Datei-I/O brauchen **ETW** → Adminrechte; daher eigener Hintergrunddienst |
| **Linux** | Fast alles über `/proc`, `/sys`, netlink; optional **eBPF** für Netzwerk/Disk pro Prozess | eBPF braucht root/Capabilities |
| **Android** | Eigener Speicher, Akku, systemweite Werte; App-Nutzung via `UsageStatsManager` (Nutzer muss Berechtigung manuell erteilen) | **Seit Android 7 keine fremden Prozesse sichtbar** (`/proc` mit `hidepid`), seit Android 8 kein `/proc/stat` mehr. Ein vollwertiger Taskmanager ist ohne Root **nicht möglich**. |

**Daraus folgt das Gesamtkonzept:** Android ist vor allem **Fernbedienung / Remote-Viewer** für PC und Linux-Rechner
(„Was macht mein Gaming-PC / mein Server gerade?"), plus eine abgespeckte Ansicht fürs eigene Gerät.
Damit ergibt das Ganze ein rundes Produkt statt einer halben Android-Version.

---

### 3.1 Was geht ohne Adminrechte – und was bringt der Hintergrunddienst?

Der Hintergrunddienst (`tm-agent`) ist **optional**. Die App soll jederzeit sichtbar machen, welche Werte
gerade verfügbar sind und was der Dienst zusätzlich freischalten würde:
- eine Seite **„Fähigkeiten“** mit genau dieser Tabelle, live für das aktuelle System (verfügbar / fehlt / warum),
- an betroffenen Ansichten ein dezenter Hinweis statt leerer Spalten, z. B. *„Bandbreite pro App: mit Hintergrunddienst verfügbar – Was bedeutet das?“*,
- Installation und Deinstallation des Dienstes mit einem Klick aus der App, mit Erklärung, welche Rechte er bekommt und warum.

Stand: Recherche und Erfahrungswerte. Jede Zeile wird in Phase 2 per Prototyp auf beiden Plattformen bestätigt.

| Funktion | Windows ohne Admin | Windows mit Dienst | Linux ohne root | Linux mit Dienst |
|---|---|---|---|---|
| CPU, RAM, Auslagerung (gesamt, pro Kern) | ✅ | ✅ | ✅ | ✅ |
| Prozessliste mit CPU/RAM pro Prozess | ✅ | ✅ | ✅ | ✅ |
| Pfad & Kommandozeile **fremder/erhöhter** Prozesse | ⚠️ teilweise | ✅ | ✅ meist | ✅ |
| Disk-Lesen/Schreiben pro Prozess (Summe) | ✅ (eigene + die meisten anderen) | ✅ alle | ⚠️ nur eigene Prozesse | ✅ alle |
| **Welche Datei** wird von wem gelesen/geschrieben | ❌ | ✅ (ETW) | ❌ | ✅ (eBPF/fanotify) |
| Netzwerk gesamt pro Adapter | ✅ | ✅ | ✅ | ✅ |
| Offene Verbindungen pro Prozess (wer spricht mit wem) | ✅ | ✅ | ⚠️ nur eigene Prozesse | ✅ alle |
| **Bandbreite pro Prozess** | ❌ | ✅ (ETW) | ❌ | ✅ (eBPF) |
| GPU-Auslastung & VRAM pro Prozess | ✅ (Leistungsindikatoren) | ✅ | ⚠️ herstellerabhängig, nur eigene Prozesse | ✅ herstellerabhängig |
| Temperaturen, Lüfter | ⚠️ nur wenige Sensoren | ⚠️ mehr Sensoren¹ | ✅ (hwmon) | ✅ |
| Eigene Prozesse beenden / Priorität | ✅ | ✅ | ✅ | ✅ |
| Fremde/erhöhte Prozesse beenden, Priorität erhöhen | ❌ | ✅ | ❌ | ✅ |
| Dienste/Autostart ansehen | ✅ | ✅ | ✅ | ✅ |
| Dienste starten/stoppen, Autostart ändern | ❌ | ✅ | ⚠️ nur Benutzer-Dienste | ✅ |
| Verlauf auch bei geschlossener App aufzeichnen | ❌ | ✅ | ❌ | ✅ |
| Fernzugriff (Android → PC) | ❌ | ✅ | ❌ | ✅ |

¹ Volle CPU-/Mainboard-Sensoren brauchen unter Windows einen Kernel-Treiber. Verbreitete Treiber (z. B. WinRing0)
werden von Virenscannern als unsicher markiert. Deshalb kommt so ein Treiber vorerst **nicht** mit; Ausnahme wäre ein sicherer, signierter Weg.

**Kurz gesagt:** Ohne Adminrechte ist der Taskmanager bereits deutlich besser als das Original (Verlauf,
App-Gruppierung, Graphen, Verbindungen, GPU pro App). Der Dienst beantwortet zusätzlich die tiefen „Warum“-Fragen:
*Wer frisst meine Bandbreite? Welche Datei wird gerade beschrieben?* Dazu kommen Aufzeichnung im Hintergrund und Fernzugriff.

## 4. Architektur

```
┌──────────────────────── Flutter UI (Dart) ─────────────────────────┐
│ Dashboard · Graphen (CustomPainter) · Prozessbaum · Detailansichten│
└──────────────▲─────────────────────────────────▲──────────────────┘
               │ flutter_rust_bridge (Streams)   │ WebSocket/gRPC (Remote, TLS + Pairing)
┌──────────────┴─────────────────────────────────┴──────────────────┐
│                       Rust Core (Crate `tm-core`)                  │
│  Collector-Scheduler · Datenmodell · Ringpuffer · Aggregation      │
│  Analyse (Gruppierung, Anomalien, „Was ist los?") · Historie (SQLite)│
├────────────────────── Plattform-Backends (Traits) ─────────────────┤
│ Windows: NtQuerySystemInformation, PDH, ETW, D3DKMT/DXGI, WMI       │
│ Linux:   /proc, /sys, netlink, hwmon, optional eBPF (aya)           │
│ Android: eingeschränkt (eigene Werte, UsageStats über JNI)          │
└────────────────────────────────────────────────────────────────────┘
        ▲
        │ (Windows/Linux) optionaler privilegierter Dienst `tm-agent`
        │ – läuft als Service/systemd-Unit, liefert ETW/eBPF-Daten,
        │   und ist gleichzeitig der Remote-Server für Android.
```

### Wichtige Designentscheidungen
- **Rust-Core als eigenständige Bibliothek** – UI-unabhängig, testbar, auch als CLI/Headless-Agent nutzbar.
- **Trennung UI ↔ privilegierter Agent**: UI läuft ohne Adminrechte; nur der Agent braucht Rechte (sicherer, kein UAC-Prompt bei jedem Start).
- **Ein Datenmodell für lokal & remote** – die UI weiß nicht, ob die Daten lokal oder vom Netzwerk kommen.
- **Delta-Übertragung**: Nur Änderungen pro Tick an die UI schicken (Prozessliste kann 300+ Einträge haben).
- **Historie**: Hochauflösend im RAM (z. B. 1 s für 1 h), heruntergerechnet in SQLite (z. B. 1 min für 7 Tage).
- **Eigene Kosten minimal halten**: Ziel < 1 % CPU, < 100 MB RAM – ein Taskmanager, der selbst Last erzeugt, ist unglaubwürdig. Sampling-Rate adaptiv (Fenster minimiert → seltener).

### Rust-Bausteine
| Zweck | Crate |
|---|---|
| Basis-Metriken (CPU, RAM, Disk, Prozesse; neuerdings auch GPU) | `sysinfo` |
| Windows-APIs | `windows` (offizielles Microsoft-Crate) |
| ETW (Netzwerk/Datei-I/O pro Prozess) | `ferrisetw` |
| Linux eBPF | `aya` |
| Async/Scheduling | `tokio` |
| Persistenz | `rusqlite` |
| Remote | `tonic` (gRPC) oder `axum` + WebSocket, `rustls` |
| Flutter-Anbindung | `flutter_rust_bridge` v2 |

---

## 5. Framework-Entscheidung

**Empfehlung: Flutter + Rust über `flutter_rust_bridge`** – deine Idee passt gut.

| Option | Pro | Contra |
|---|---|---|
| **Flutter + Rust** ✅ | Eine UI für Windows, Linux **und Android**; `CustomPainter` erlaubt sehr schnelle, eigene Graphen; `flutter_rust_bridge` ist ausgereift und unterstützt alle Zielplattformen; bewährt (z. B. RustDesk nutzt genau diese Kombi) | Größere Binärdatei (~30–80 MB), Desktop-Feinheiten (Tray, Mehrfenster) brauchen Plugins; Debugging über die Sprachgrenze etwas umständlicher |
| Tauri 2 + Rust | Sehr kleine Binaries, Web-Chart-Ökosystem (ECharts, uPlot) | Android-Support jünger; Webview-Rendering für hochfrequente Graphen mit vielen Datenpunkten weniger vorhersehbar |
| Slint / egui (reines Rust) | Eine Sprache, sehr leichtgewichtig | Weniger polierte UI-Möglichkeiten, Android-Unterstützung schwächer, kleineres Ökosystem |

**Graphen in Flutter:** Für Standard-Charts `fl_chart`, für die hochfrequenten Live-Graphen und gestapelten
Flächen besser **eigene `CustomPainter`** (volle Kontrolle, 60 fps auch mit vielen Serien).
Desktop-Extras: `window_manager`, `tray_manager`, `hotkey_manager`.

---

## 6. Roadmap

| Phase | Inhalt | Ergebnis |
|---|---|---|
| **0 – Grundgerüst** | Cargo-Workspace + Flutter-Projekt, `flutter_rust_bridge` verdrahtet, CI für Windows/Linux | „Hello World" mit Live-CPU-Wert |
| **1 – MVP Windows/Linux** | Collector via `sysinfo`, Prozessliste + Baum, Live-Graphen, App-Gruppierung, Ringpuffer/Zeitleiste, Beenden/Priorität | Benutzbarer Taskmanager, besser als das Original in der Übersicht |
| **2 – Tiefe Einblicke** | Privilegierter Agent (ETW/eBPF), Netzwerk/Disk/GPU pro App, RAM-Treemap, Ereignismarker, SQLite-Historie | Die „Warum"-Fragen werden beantwortbar |
| **3 – Remote & Android** | Agent als Server (TLS, QR-Code-Pairing), Android-App als Viewer + lokale Basisansicht | Rundes plattformübergreifendes Produkt |
| **4 – Intelligenz** | „Was ist los?"-Zusammenfassung, Anomalien, Leck-Erkennung, Regeln/Benachrichtigungen, Snapshot-Vergleich | Alleinstellungsmerkmal |

---

## 7. Entscheidungen

| Datum | Thema | Entscheidung |
|---|---|---|
| 2026-12-07 | Lizenz | Open Source, doppelt lizenziert unter MIT OR Apache-2.0 |
| 2026-12-07 | Git-Workflow | Dokumentation direkt auf `main`, Features und Code nur per Pull-Request |
| 2026-12-07 | Sprache | **Englisch zuerst.** Oberfläche ist übersetzbar (Flutter `gen-l10n`/ARB), Englisch ist Standard, Deutsch optional als zweite Sprache. Code, Commits und Kommentare auf Englisch. |
| 2026-12-07 | Plattformen | Windows, Linux, Android. macOS vorerst nicht (später möglich, wenn jemand beiträgt). |
| 2026-12-07 | Hintergrunddienst | **Optional.** Die App funktioniert ohne Adminrechte vollständig mit dem, was ohne Rechte geht. Die App zeigt transparent, was der Dienst zusätzlich bringt (siehe Abschnitt 3.1). |

## 8. Offene Fragen

**Vor Phase 2 (tiefe Einblicke)**
- **Wie lange wird der Verlauf gespeichert?** Vorschlag: 1 h in voller Auflösung, 7 Tage verdichtet, nur lokal.

**Vor Phase 3 (Remote & Android)**
- **Remote nur im LAN oder auch über das Internet?** Empfehlung: zuerst LAN mit QR-Code-Pairing; Internet über bestehende Lösungen (z. B. Tailscale), kein eigener Relay-Server.
- **Android-Vertrieb:** Play Store, F-Droid oder nur APK?

**Vor dem öffentlichen Release**
- **Name und Branding** (aktuell Arbeitstitel).
- **Code-Signierung unter Windows** (Zertifikat vs. Vertrieb über winget/Microsoft Store).
- **Telemetrie:** Empfehlung: keine.
- **Sprache der Dokumentation:** README und Konzept auf Englisch umstellen, passend zu „Englisch zuerst“?
