# Ghost Runner

A running app where you race a "ghost": looping footstep audio placed in 3D space where the ghost would be right now. The ghost follows a route from an uploaded GPX file, either at a target pace the user sets (mm:ss per km) or at the original run's pace (racing a previous run). You hear the ghost ahead of you, behind you, or to the side, louder as it gets closer.

## Layout

- `back-end/`: Node + Express server (CommonJS). Turns a GPX file into the ghost's positions.
  - `server.js`: one endpoint, `POST /api/runs/upload` (multipart: `gpxFile`, `pace`, optional `elevation=true`). Port 3000.
  - `process_route.js`: reads GPX points with `@xmldom/xmldom` (first track, else first route, else waypoints in order), then builds the route. Uploads are validated: well-formed XML, single `<gpx>` root, no DOCTYPE/entities (XXE, entity bombs), lat/lon in range, and the ghost's run capped at 24h (`MAX_SECONDS`, bounds the response size). `RouteError` = bad user input → 400.
  - Tests: `*.test.js` (Jest).
- `front-end/ghost_runner/`: Flutter app (Android/iOS/desktop/web scaffolding is stock).
  - `lib/main.dart`: theme (black + neon green `neon`), shared `NeonButton`/`neonText`, `HomePage` (two options: Upload run, and Previous runs), `UploadPage` (GPX upload, optional run name, pace, dummy and elevation toggles, Start; given a saved `routeId` it races that route instead: no upload or name, plus Race PB, where the ghost replays the PB's trace via `ghostFromTrace` without the server, the pace locked blank, saved with pace `PB`; with `replay:` an attempt, the ghost copies that attempt instead and only the dummy/walk toggles show (no pace, so no elevation adjustment), saved with pace `"20:51 run"`), `postRoute` (the upload request, also used to fetch a new route's original-pace run when saving).
  - `lib/runs_db.dart`: saved routes and attempts in SQLite (`sqflite`; on web `sqflite_common_ffi_web`, wasm SQLite in IndexedDB, set in `main()`, needs `web/sqlite3.wasm` + `web/sqflite_sw.js` from `dart run sqflite_common_ffi_web:setup`). `routes` keeps the GPX text (lat/lon/ele/times), the 5m waypoints for the map, distance and elevation gain; `attempts` keeps what `ResultsPage` shows (times, overtakes, the 200m `splits`, since rebuilding them needs the server) plus the runner's ~1Hz trace `[seconds, metres along, lat, lon]`. `saveRun` finds the route by identical GPX text, adds it on first race (named as typed at upload, else the file name; a name typed when re-racing renames it; `renameRoute` from `RoutePage`), and then (GPX with timestamps) also the GPX's own run (`originalAttempt`, dated by `gpxStartTime`). Tested in `test/runs_db_test.dart` with `sqflite_common_ffi`.
  - `lib/previous_runs.dart`: `PreviousRunsPage` (search, routes newest first with distance and PB = fastest attempt, original included) and `RoutePage` (✏️ next to the name renames the route; attempts sorted by time or date, each opening `ResultsPage` with a Race button (`onRace`) to race that attempt; Race the ghost opens `UploadPage(routeId:)`; Preview route opens `RunPage(previewOnly: true)` on the saved waypoints). `routeGpx` and `pbTrace` (the fastest attempt's trace) or `attemptTrace` feed the race.
  - `lib/run_page.dart`: `RunPage`, the run loop: a route preview, then loads sounds/GPS, 5s countdown, then the ghost's audio plus a `flutter_map` map (Esri Dark Gray Canvas tiles + street-name layer; camera follows the runner, smoothed per tick by `Glide`, at street zoom (17) from GO, whatever the start check fitted, then whatever the user pinches) with the route (gray where the runner has been, green still to go, split by `splitAt` at the last waypoint passed; the layer is only rebuilt then, since a new one re-projects the whole route), ghost (👻) and runner (👟) (small 24px markers, so they only overlap within ~16m) placed by progress along the waypoints (`pointAt`), the 🏁 start and 🏆 finish (44px), and the gap in metres (green while the runner leads, red while the ghost does). `ResultsPage` (after the finish) is in the same file. Big buttons use short mixed-case labels (≤ 6 letters: Start, Ready, Pause, Go, Stop, Finish, Done, Back, Next) so none shrink; Stop asks for confirmation.
  - `lib/run_math.dart`: pure geometry/audio/progress helpers (`displacement`, `getVolume`, `lowPassCutoff`, `bearing`, `isValidPace`, `pacePerKm`, `toPoints`, `distanceAlong`, `waypoints`, `pointAt`, `splitAt`, `ghostFromTrace`, `WaypointTracker`, `Glide`, `ghostOffset`, `easeGap`, `newSide`, `OvertakeDetector`, `ghostSecondsAt`, `splits`, `dummyRunnerTick`). Tested in `test/run_math_test.dart`.
  - `assets/audio/`: `Footsteps.mp3` and `breathing.wav` (used; breathing is CC0 "Breathing Tired" from OpenGameArt, mono; both boosted and limited to peak at -6dB, the headroom for `behindGain`'s 2×), `heartbeat.wav` (CC0 "Heart beat" #0218 by Joseph Sardin from BigSoundBank, cut to a two-beat 1.78s / ~67bpm loop, mono, -6dB peak), `ghost_overtake.mp3` / `runner_overtake.mp3` (played on overtakes; ghost_overtake is CC0 "Air Woosh Move" by Almitory from OpenGameArt, trimmed to 1.1s; both boosted +16/+20dB through a limiter to -1dB peak, ~-13dB mean, so they stand out over the ghost), `countdown_tick.wav` (synthesized 80ms clock tick, played on each countdown number 5 to 1), `status/` (281 status reports, "Ghost is 120 metres ahead", rendered by `tool/status_clips.py`).
  - `tool/overtake.dart`: renders an overtake to mp3 using the app's audio and overtake logic (`dart run tool/overtake.dart --speed=4`; `--from=100 --to=-100` for the runner overtaking; options in the file header). Needs ffmpeg.
  - `tool/dummy_run.dart`: renders a whole dummy run for a GPX route/pace to mp3 without the app or server (`dart run tool/dummy_run.dart --gpx=FILE --pace=05:30 --seconds=300`). Builds the route via node + `process_route.js`. Needs ffmpeg.
  - `tool/status_clips.py`: renders `assets/audio/status/` with Piper (free offline TTS, en_GB "cori" voice: British female, public-domain LibriVox data). Must match `statusClip`. Needs `pip install piper-tts` and ffmpeg; ~10 min on CPU.
  - `tool/ghost_audio.dart`: the mixer both tools share (SoLoud pan, low-pass, overtake sounds).
- `scripts/dev.sh`: starts the backend, then `flutter run` with any extra args.

## How a run works

1. App uploads the GPX plus pace (`"00:00"` = original pace) to the server.
2. Server returns `route`: `[lon, lat]` ghost positions, **one per 50ms tick**, (rounded to 7 decimals, ~1cm; 6 would add 4-10% zigzag to the length) plus `elevationGain` (metres climbed, from elevation smoothed ±50m like the hills) or `noElevation`, and `noTimestamps` whenever the GPX lacks them (any point missing counts). The app then locks "Adjust for elevation" off ("Elevation unavailable") and, without timestamps, requires a pace (`route` is `null` at the original pace; Start shows the error in the pace field).
   - Original pace: interpolate by GPX timestamps, then smooth the pace over 50m segments (total time unchanged, points spread along the path so bends aren't cut). Needs timestamps.
   - Set pace: walk the track at constant speed. With "Adjust for elevation" (`elevation=true`), each segment's speed follows `gradeFactor` (moderate, Strava-like; grade from elevation averaged ±50m, capped at ±30%), scaled so the total time is unchanged. No `<ele>` in the GPX → runs flat. Dummy runs follow the ghost's route, so they inherit this; `dummy_run.dart --elevation` too.
3. Preview: the run page opens on the whole route (camera fitted) with its distance, elevation gain, and the ghost's time and average pace; Back goes home, Next goes on to the start check.
   Start check: after "Loading…" (sounds, location permission; Stop works throughout), the map shows the runner's GPS fix and a 🏁 at the route's first point (camera fitted to both on the first fix). Ready enables within `startRadius` (20m, `atStart`) and starts the 5s countdown. Dummy runs skip the check.
4. App ticks every 50ms, indexing the route by **elapsed run time** (a `Stopwatch`, not tick count) so timer jitter doesn't make the ghost lag. Pause stops the stopwatch and the ghost's audio; ticks are skipped while paused, so GPS fixes don't move the runner either.
5. Progress, not position: the ghost's route is split into waypoints every 5m. `WaypointTracker` advances the runner to the closest waypoint within 15m, searching only from the last one reached up to 10 missed waypoints ahead (GPS dropouts OK, shortcuts and later laps ignored), and stopping once the distance rises past the closest stretch (so an out-and-back doesn't skip to the way back). Gap = ghost's metres along the route − runner's, eased over ~1s.
6. Each tick the ghost is played at `ghostOffset(gap, side)` = `[side × 1.5, gap]` metres `[right, forward]`: straight ahead/behind, swinging round one ear (random side, re-rolled when >20m away) as it passes. That drives `flutter_soloud` 3D position (listener faces -z, so forward = -z), volume (footsteps: 1 within 2m, 0 at 120m `footstepsRange`; breathing: 0 at 50m `breathingRange`; up to 2× louder (`behindGain`) when behind, to offset the muffling) and a per-sound low-pass filter (`lowPassCutoff`: clear ahead, muffled behind, since stereo panning alone can't tell front from back). Per-sound filters don't work on web, so no muffling there.
7. Dummy run (desk testing, no GPS): `dummyRunnerTick` fakes a 1Hz GPS runner on the ghost's own route, trailing it by a lag swinging ±20s so they swap places every 75s (peak gap ~60m at 5:30/km: past the 50m breathing range, so footsteps alone are heard). Skip (by the clock, dummy runs only) races the rest instantly and silently through the same tick code, straight to the results.
   Dummy runs and Skip are development tools, not features. Their attempts are saved and count like any other: they can be a route's PB and what Race PB replays. That's intended; don't filter them out of PBs (or flag it as a bug).
8. Neck and neck: a looping heartbeat (`heartbeatVolume`), unpositioned and unmuffled, full when level with the ghost and fading out at 20m apart.
9. `OvertakeDetector` plays `ghost_overtake`/`runner_overtake` when the gap changes sign, at most once per 5s (a pass that still holds after the cooldown is announced then). At the finish, `finish` counts the finishing order (who won) as a last pass if it differs from the last one counted, since the eased gap and the cooldown can miss a pass in the final seconds.
9a. Status reports: every minute of run time (`reportInterval`) a clip reads out the gap (`statusClip`: 10m steps, 100m from 1km, capped at 5km, "level" within 5m). The ghost's footsteps, breathing and heartbeat fade to `duckFloor` over 0.5s first, stay down while it speaks, then fade back (`duckGain`). A report due while an overtake sound plays waits for it to finish. Clips load one at a time when due (all of them decoded would be ~100MB).
10. Finish: the run ends when the runner reaches the last waypoint (`WaypointTracker.finished`). If the ghost gets there first it waits at the finish, silent, and the panel shows metres to the finish. The run page then replaces itself with `ResultsPage`: the margin, both times and average paces (the ghost's time is `tick × route.length`), distance, overtakes each way, a 🏆 if the runner was faster, and a scrollable table of 200m splits (`splits`, from the runner's metres along sampled once a second) toggled between the lead in seconds at the end of each split and a bar chart of both paces over it (green bars yours, red the ghost's, longer = faster, scaled to the fastest of either; the GPX's own run uses the same chart, green only). Green where the runner did better, red where the ghost did. Finish goes home (the only button; the buttons float over the scrolling splits). The run is saved (`saveRun`) as the results page opens, so leaving by the system back button keeps it too; stopped runs aren't saved. A saved attempt reopens the same page with only Back; the GPX's own run shows just its time, pace, distance and a bar chart of its 200m split paces.
## Invariants to keep in sync

- Tick length: `TICK_SECONDS` in `process_route.js` and `tick` in `run_math.dart` must match (50ms).
- Pace format: `parseSpeed` (JS) and `isValidPace` (Dart) must accept the same strings.
- Points are always `[longitude, latitude]` (GeoJSON order), not lat/lon.
- Distances use a flat-earth approximation; fine at running scale.

- iOS: `ios/Runner/Info.plist` has the location strings and `UIBackgroundModes` audio + location; `runLocationSettings` uses `AppleSettings` (background updates, fitness) and `AppDelegate.swift` sets the `.playback` audio session (flutter_soloud doesn't, and the default is silenced by the mute switch and screen lock) to match. Removing either half breaks the other; `test/ios_config_test.dart` checks both.

## Commands

```bash
bash scripts/dev.sh                 # backend + app (on Windows use Git Bash)
bash scripts/dev.sh -d chrome
bash scripts/dev.sh -d emulator-5554 --dart-define=API_URL=http://10.0.2.2:3000   # Android emulator
cd back-end && npm test             # Jest
cd back-end && npx eslint .
cd front-end/ghost_runner && flutter test
cd front-end/ghost_runner && flutter analyze
```

The app reads the server URL from `--dart-define=API_URL=...` (default `http://localhost:3000`). On a real phone use the computer's LAN IP.

## Driving the app as an agent (QA / UI checks)

No `adb` on this machine: drive the web build in Chrome with Playwright. Measured on this machine:

1. Launch with the Bash tool's `run_in_background` (not a trailing `&`, which auto mode blocks):
   `bash scripts/dev.sh -d chrome --debug --web-port=8080 > qa/flutter_run.log 2>&1`.
   Ready after ~70-90s, when the log prints `Starting application from main method`. With `-d chrome` the browser console (debugPrint, Flutter errors, overflows) lands in that log too.
   Don't use `-d web-server`: in debug it only boots `main()` for the first tab; every later page load stays blank white.
2. Find the DevTools port of the Chrome Flutter opened (PowerShell):
   `Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" | ? { $_.CommandLine -match 'remote-debugging-port' -and $_.CommandLine -notmatch '--type=' } | % { [regex]::Match($_.CommandLine,'remote-debugging-port=\d+').Value }`
3. Playwright lives outside the repo: `npm i playwright@1.49.1` in a scratch dir (no browser download; it attaches to Flutter's Chrome over CDP).
4. Each flow is a file `qa/flows/NN_name.js` exporting `async (t) => {...}`, run with
   `NODE_PATH=<scratch>/node_modules CDP=http://127.0.0.1:<port> node qa/driver.js qa/flows/NN_name.js`
   (~15-60s each). It attaches, enables Flutter semantics, runs the flow, saves `t.shot(name)` to `qa/screens/`, prints console logs, then detaches; Chrome and the app keep running, so app state and the SQLite/IndexedDB data carry over to the next flow. Start each flow with `t.home()` (browser back to Home); don't reload the page. Don't build an HTTP "eval" server to drive the page instead: auto mode blocks it.
   Viewport defaults to a 412×915 phone; set `VW`/`VH` for other sizes.
5. Finding things: after semantics are on, buttons are `getByRole('button', {name})` (`t.tap('Start')`), toggles are `role: 'switch'` (`t.tap('Dummy run', {role: 'switch'})`), list cards by text (`t.tapText('Upload run')`), text fields are `<input aria-label="Ghost pace (min/km)">` (`page.getByRole('textbox').nth(i)`), the GPX picker via `t.pickFile(path)` (the `filechooser` event). `t.labels()` dumps the semantics tree with bounds. The Upload page's Start sits below the fold at phone size: `page.mouse.wheel(0, 600)` first.
6. Expected timings: GPX upload/processing ~1-2s (`straight_line.gpx`: 0.16 km, ghost 01:20 at original pace, the quickest route to test with; `Afternoon_Run.gpx`: 3.66 km, 20:37); preview → Next loads the sounds in ~2-4s (once >10s right after changing the location permission: wait for the Ready button, not a fixed delay); dummy runs enable Ready at once; countdown 5s; dummy **Skip** reaches the results in <1s even on the long route, and saves the run. Real (non-dummy) runs: `context.setGeolocation(...)` near the route's first point enables Ready (20m); then step the geolocation through the GPX's points every ~2s and the run finishes. Chrome logs `GPS: Something went wrong…` between fixes: expected. Deny location with a browser CDP session: `Browser.setPermission {permission:{name:'geolocation'}, setting:'denied', origin}`. Simulate the server down with `page.route('**/api/runs/upload', r => r.abort())`.
   Gotchas: use `{exact: true}` for `Pace`, `Back`, `Race`, `Stop` (other labels contain them); the Stop dialog's confirm is `getByRole('button', {name: 'Stop'}).last()`; the whole map is one semantics "button", so use the labelled buttons. Clicks land on Flutter's semantics nodes and fire tap *actions*, which skip the Navigator's pointer absorbing during a push (like a screen reader), so a double-click can trigger a handler twice where a touch double-tap can't; widget-test that path with `tester.ensureSemantics()` + `tester.semantics.tap(...)`.
   While `flutter run` is active, `flutter test` / `flutter analyze` fail from Git Bash (`'C:\Users\...\Pubnav\Flutter' is not recognized`, the SDK path has a space); run them from PowerShell.
7. Fixtures for bad input are in `qa/fixtures/` (no timestamps, no elevation, broken XML, empty, one point, `.txt`, long emoji file name).

## Conventions

- Keep it small: pure logic goes in `run_math.dart` / `process_route.js` with a test; widgets live in `main.dart` (home) and `run_page.dart` (run).
- Known shortcuts are marked with `shortcut:` comments.
- Write tests before writing code.
- Open the app to inspect UI changes if necessary.
