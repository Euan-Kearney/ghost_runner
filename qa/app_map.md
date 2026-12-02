# Ghost Runner: screen & flow map (QA pass 2026-12-02)

## Runtime dependencies
- Backend: `back-end/server.js` on :3000, `POST /api/runs/upload` (GPX + pace). Needed for any upload / non-PB race.
- `API_URL` dart-define (default `http://localhost:3000`).
- Storage: SQLite (wasm on web, IndexedDB). No auth, no feature flags.
- State: plain `StatefulWidget` + `setState`; no state-management package.
- GPS: `geolocator` (real runs only; dummy runs fake it). Audio: `flutter_soloud`. Map tiles: Esri (network).

## Screens
| # | Screen | File | Reached from |
|---|--------|------|--------------|
| S1 | HomePage | `lib/main.dart` | app start |
| S2 | UploadPage (new) | `lib/main.dart` | Home → Upload run |
| S3 | UploadPage (saved route) | `lib/main.dart` | RoutePage → Race the ghost |
| S4 | UploadPage (replay attempt) | `lib/main.dart` | ResultsPage (saved) → Race |
| S5 | RunPage: preview | `lib/run_page.dart` | S2/S3/S4 → Start |
| S6 | RunPage: start check / countdown / running / paused / stopped / error | `lib/run_page.dart` | S5 → Next |
| S7 | ResultsPage (just finished) | `lib/run_page.dart` | S6 on finish |
| S8 | PreviousRunsPage | `lib/previous_runs.dart` | Home → Previous runs |
| S9 | RoutePage (+ rename dialog) | `lib/previous_runs.dart` | S8 → route |
| S10 | ResultsPage (saved attempt / original run) | `lib/run_page.dart` | S9 → attempt |
| S11 | RunPage previewOnly | `lib/run_page.dart` | S9 → Preview route |

## Flows (tick when tested)
- [x] F1 Home → both cards, back navigation
- [x] F2 Upload: no file → Start disabled; pick GPX (with timestamps) → summary; pace blank/valid/invalid/00:00; name blank/long/emoji
- [x] F3 Upload: GPX without timestamps → pace required; elevation toggle locked when no ele
- [x] F4 Upload: invalid / non-GPX file, server down
- [x] F5 Toggles: dummy, walk-to-start (disabled unless dummy), adjust for elevation (needs pace)
- [x] F6 Run preview → Back / Next
- [x] F7 Dummy run: countdown, running panel, pause/go, stop confirm (keep going / stop), Done
- [x] F8 Dummy run → Skip → Results → Gap/Pace toggle → Finish (home) — run saved
- [x] F9 Real-GPS run (fake geolocation): start check far away / at start, permission denied
- [x] F10 Previous runs: empty state, list, search (match / no match), PB column
- [x] F11 RoutePage: rename (save, cancel, blank, long), sort Time/Date, attempt → results, original run results
- [x] F12 RoutePage → Race the ghost (pace / Race PB) → result saved, list refreshed?
- [x] F13 Saved attempt → Race (replay) flow
- [x] F14 Preview route (previewOnly)
- [~] F15 Window sizes done (320×568, 915×412 landscape, 800×1280, 1440×900); browser reload mid-flow and large text not tested (see REPORT.md)
