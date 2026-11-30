# ghost_runner
Interactive running app where you can race against yourself and friends

## Running locally in Chrome

### 1. Install the prerequisites
- [Node.js](https://nodejs.org) (includes npm), for the backend server.
- [Flutter](https://docs.flutter.dev/get-started/install), for the app. Check that it can see Chrome with `flutter devices`.
- [Google Chrome](https://www.google.com/chrome/).
- On Windows: [Git Bash](https://git-scm.com/downloads) (comes with Git), to run the scripts below.

### 2. Install the project's dependencies (once)
From the repo root:

```
bash scripts/install_dependencies.sh
```

This checks that Node.js and Flutter are installed, then installs the backend's npm packages and the app's Flutter packages. If it reports something missing, install it and run it again.

### 3. Start the app
```
bash scripts/dev.sh -d chrome
```

This starts the backend on `http://localhost:3000`, then builds the app and opens it in a new Chrome window (the first build takes a minute or two). The app talks to `http://localhost:3000` by default, so no other setup is needed. Closing the app (or pressing `q` in the terminal) also stops the backend.

### 4. Try a run
1. Upload a GPX file (there are examples in `back-end/example-routes/`).
2. Enter a pace (`mm:ss` per km), or leave it at the original run's pace if the GPX has timestamps.
3. Turn on the dummy toggle to test at your desk: it fakes a runner, so you don't need GPS or to move.
4. Press Start. Use headphones to hear the ghost's position.

Notes for Chrome:
- Chrome asks for location access on a real (non-dummy) run; allow it.
- Chrome only plays sound after you've clicked in the page.
- The behind-you muffling doesn't work in browsers, so front and back sound the same. Use a phone for the full effect.

## Other devices
Extra arguments to `scripts/dev.sh` go to `flutter run`:

```
bash scripts/dev.sh                     # pick a device from a list
bash scripts/dev.sh -d emulator-5554 --dart-define=API_URL=http://10.0.2.2:3000   # Android emulator
```

On a real phone, set `API_URL` to your computer's LAN IP, e.g. `--dart-define=API_URL=http://192.168.1.20:3000`.
