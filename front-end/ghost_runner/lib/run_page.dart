import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'main.dart';
import 'run_math.dart';
import 'runs_db.dart';

/// iOS needs to be told to keep GPS running with the screen locked
/// (pairs with UIBackgroundModes `location` in ios/Runner/Info.plist).
LocationSettings runLocationSettings() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS
    ? AppleSettings(
        accuracy: LocationAccuracy.best,
        activityType: ActivityType.fitness,
        pauseLocationUpdatesAutomatically: false,
        allowBackgroundLocationUpdates: true,
        showBackgroundLocationIndicator: true,
      )
    : const LocationSettings(accuracy: LocationAccuracy.best);

/// The run itself: a route preview, a start check (walk to the 🏁, press Ready), a 5s countdown, then the ghost's sound and both runners on a map.
class RunPage extends StatefulWidget {
  const RunPage({
    super.key,
    required this.route,
    required this.dummy,
    this.source,
    this.elevationGain,
    this.walkToStart = false,
    this.previewOnly = false,
    this.metres,
  });

  final List<List<double>> route; // ghost positions, one per 50ms tick
  final RunSource?
  source; // the GPX it came from, to save the result (null: not saved)
  final bool dummy;
  final bool walkToStart;
  final num?
  elevationGain; // metres climbed, null when the GPX has no elevation
  // Just the preview of a saved route: no ghost, so [route] is any points along it.
  final bool previewOnly;
  // The route's length when [route] falls short of it (saved waypoints stop at the last whole 5m).
  final double? metres;

  /// How long the ghost takes to run the route.
  Duration get ghostTime => tick * route.length;

  @override
  State<RunPage> createState() => _RunPageState();
}

class _RunPageState extends State<RunPage> {
  late final List<double> _ghostAlong = distanceAlong(widget.route);
  late final List<List<double>> _waypoints = waypoints(
    widget.route,
    _ghostAlong,
  );
  late final _tracker = WaypointTracker(_waypoints);
  final _overtakes = OvertakeDetector();
  final _random = Random();
  final _mapController = MapController();
  final _runnerGlide = Glide();
  double _runnerShown =
      0; // runner's metres along the route as drawn, moving every tick

  Timer? _timer;
  Timer? _walkTimer;
  StreamSubscription<Position>? _gps;
  AudioSource? _footsteps,
      _breathing,
      _heartbeat,
      _ghostOvertakes,
      _runnerOvertakes,
      _countdownTick,
      _speech; // the status report being read out
  SoundHandle? _ghostHandle, _breathHandle, _heartHandle, _speechHandle;
  Duration _nextReport = reportInterval, _overtakeEnds = Duration.zero;
  // Run time the current report began (null: none), and when its speech ends, since then.
  Duration? _reportAt, _speechEnds;
  double? _runnerLat, _runnerLon;
  double? _gap; // metres the ghost is ahead along the route (smoothed)
  late int _side = _random.nextBool()
      ? 1
      : -1; // ear the ghost passes: 1 right, -1 left
  bool _previewing = true; // showing the whole route, before the start check
  bool _waiting =
      false; // loaded, waiting for the runner to reach the start and press Ready
  int? _countdown; // seconds left before the start, null once running
  final _runTime = Stopwatch(); // run time, stopped while paused
  Duration _elapsed = Duration.zero;
  // (seconds, metres along, lat, lon) about once a second, for the results.
  final _trace = <(double, double, double, double)>[];
  int _ghostPasses = 0, _runnerPasses = 0;
  late final _ghostTime = widget.ghostTime;
  int _tickIndex = 0;
  String? _error, _finished;

  @override
  void dispose() {
    _teardown();
    _mapController.dispose();
    for (final source in [
      _footsteps,
      _breathing,
      _heartbeat,
      _ghostOvertakes,
      _runnerOvertakes,
      _countdownTick,
      _speech,
    ]) {
      if (source != null) SoLoud.instance.disposeSource(source);
    }
    super.dispose();
  }

  /// Loads sounds and starts GPS before the countdown, so the fix is warm at GO.
  Future<void> _prepare() async {
    try {
      if (!widget.dummy) {
        await _ensureLocationPermission();
        if (!mounted || _finished != null) return; // stopped while asking
        _gps =
            Geolocator.getPositionStream(
              locationSettings: runLocationSettings(),
            ).listen((p) {
              final first = _runnerLat == null;
              _runnerLat = p.latitude;
              _runnerLon = p.longitude;
              if (!_waiting) return;
              if (first) _fitStart(); // show both the runner and the start
              setState(() {});
              // Dropouts (e.g. Chrome's fake GPS errors before every fix) just skip a fix; the tracker copes.
            }, onError: (Object e) => debugPrint('GPS: $e'));
      }
      // ??=: Retry after an error keeps what already loaded.
      _footsteps ??= await _loadWithFilter('assets/audio/Footsteps.mp3');
      _breathing ??= await _loadWithFilter('assets/audio/breathing.wav');
      _heartbeat ??= await SoLoud.instance.loadAsset(
        'assets/audio/heartbeat.wav',
      );
      _ghostOvertakes ??= await SoLoud.instance.loadAsset(
        'assets/audio/ghost_overtake.mp3',
      );
      _runnerOvertakes ??= await SoLoud.instance.loadAsset(
        'assets/audio/runner_overtake.mp3',
      );
      _countdownTick ??= await SoLoud.instance.loadAsset(
        'assets/audio/countdown_tick.wav',
      );
    } catch (e) {
      _teardown();
      if (mounted) setState(() => _error = '$e');
      return;
    }
    if (!mounted || _finished != null) return; // left or stopped while loading
    setState(() => _waiting = true);
    if (widget.walkToStart) await _walkToStart();
    if (_runnerLat != null) {
      _fitStart();
    } else {
      // Off the whole-route view, onto the start (a GPS fix refits to both).
      _mapController.move(_latLng(widget.route.first), 17);
    }
  }

  /// Preview accepted: on to the start check.
  void _next() {
    setState(() => _previewing = false);
    _prepare();
  }

  /// After an error (e.g. location turned off, then on): load and ask again.
  void _retry() {
    setState(() => _error = null);
    _prepare();
  }

  /// Fakes a 1Hz GPS runner walking straight from the device's location to the start.
  Future<void> _walkToStart() async {
    try {
      await _ensureLocationPermission();
      final here = await Geolocator.getCurrentPosition();
      final from = [here.longitude, here.latitude];
      var seconds = 0;
      void step() {
        final p = walkToStartPoint(
          from,
          widget.route.first,
          (seconds++).toDouble(),
        );
        _runnerLon = p[0];
        _runnerLat = p[1];
      }

      step();
      _walkTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        step();
        setState(() {});
      });
    } catch (e) {
      _teardown();
      if (mounted) setState(() => _error = '$e');
    }
  }

  /// Dummy runs skip the start check: they run at a desk, nowhere near the route.
  bool get _atStart =>
      (widget.dummy && !widget.walkToStart) ||
      (_runnerLat != null && atStart(_runnerLat!, _runnerLon!, widget.route));

  void _fitStart() => _mapController.fitCamera(
    CameraFit.coordinates(
      coordinates: [
        _latLng(widget.route.first),
        LatLng(_runnerLat!, _runnerLon!),
      ],
      padding: _fitPadding(48, 90, 350), // clear of clock, panel and buttons
      maxZoom: 17,
    ),
  );

  /// Camera fit padding: [bottom] clears the panel and buttons, shrunk on short screens
  /// (small phones, landscape) so what's fitted isn't squeezed out of sight.
  EdgeInsets _fitPadding(double side, double top, double bottom) =>
      EdgeInsets.fromLTRB(
        side,
        top,
        side,
        fitBottom(MediaQuery.sizeOf(context).height, top: top, bottom: bottom),
      );

  void _ready() {
    _walkTimer?.cancel();
    setState(() {
      _waiting = false;
      _countdown = 5;
    });
    SoLoud.instance.play(_countdownTick!); // one tick per number shown, 5 to 1
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_countdown! > 1) {
        SoLoud.instance.play(_countdownTick!);
        return setState(() => _countdown = _countdown! - 1);
      }
      t.cancel();
      _start();
    });
  }

  // Adapted from https://pub.dev/packages/geolocator
  Future<void> _ensureLocationPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw 'Location is turned off. Turn it on, then Retry.';
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw 'Location permission is needed to hear the ghost. '
          'Allow it in settings, then Retry.';
    }
  }

  /// Loads a looping ghost sound with a low-pass filter, used to muffle it when the ghost is behind.
  Future<AudioSource> _loadWithFilter(String asset) async {
    final source = await SoLoud.instance.loadAsset(asset);
    // shortcut: per-sound filters aren't supported on web, so no front/back muffling there.
    if (!kIsWeb) source.filters.biquadFilter.activate();
    return source;
  }

  void _start() {
    _ghostHandle = SoLoud.instance.play3d(
      _footsteps!,
      0,
      0,
      0,
      looping: true,
      volume: 0,
    );
    _breathHandle = SoLoud.instance.play3d(
      _breathing!,
      0,
      0,
      0,
      looping: true,
      volume: 0,
    );
    // The runner's own heartbeat: unpositioned, faded in by the gap each tick.
    _heartHandle = SoLoud.instance.play(_heartbeat!, looping: true, volume: 0);
    if (!kIsWeb) {
      // Default resonance (0.1) dulls everything; 0.707 is a flat low-pass.
      _footsteps!.filters.biquadFilter
              .resonance(soundHandle: _ghostHandle)
              .value =
          0.707;
      _breathing!.filters.biquadFilter
              .resonance(soundHandle: _breathHandle)
              .value =
          0.707;
    }
    _runTime.start();
    // Street level at GO: the start check may have fitted a far-off fix (city scale), and
    // _follow keeps whatever zoom it finds.
    _mapController.move(_latLng(widget.route.first), 17);
    setState(() => _countdown = null);
    // Index by elapsed time rather than counting ticks, so timer delays don't make the ghost lag.
    // While paused nothing moves: GPS fixes are ignored so the runner doesn't advance either.
    _timer = Timer.periodic(tick, (_) {
      if (_runTime.isRunning) _onTick(_runTime.elapsed);
    });
  }

  /// Freezes the clock (and so the ghost, the runner's progress and the gap) and silences the ghost.
  void _togglePause() {
    final pause = _runTime.isRunning;
    pause ? _runTime.stop() : _runTime.start();
    for (final handle in _handles) {
      SoLoud.instance.setPause(handle, pause);
    }
    setState(() {});
  }

  /// The looping ghost sounds and any report playing.
  Iterable<SoundHandle> get _handles sync* {
    for (final h in [
      _ghostHandle,
      _breathHandle,
      _heartHandle,
      _speechHandle,
    ]) {
      if (h != null) yield h;
    }
  }

  /// Dummy runs only: races the rest of the run instantly and silently, then shows the results.
  void _skip() {
    _timer?.cancel();
    _runTime.stop();
    // The dummy runner finishes at most 20s after the ghost; the limit is only a safety net.
    final limit = _ghostTime * 2 + const Duration(minutes: 1);
    for (var e = _runTime.elapsed; !_tracker.finished && e < limit; e += tick) {
      _onTick(e, silent: true);
    }
    if (!_tracker.finished) _stop();
  }

  /// One tick of the run; [silent] (skipping) leaves out the sound and the map.
  void _onTick(Duration elapsed, {bool silent = false}) {
    final route = widget.route;
    // The ghost waits at the finish, silent, until the runner gets there too.
    final ghostDone = elapsed >= _ghostTime;
    final i = min(
      elapsed.inMilliseconds ~/ tick.inMilliseconds,
      route.length - 1,
    );
    if (ghostDone || silent) _stopGhostAudio();
    if (widget.dummy) _simulateRunner(elapsed);

    final lat = _runnerLat, lon = _runnerLon;
    if (lat != null && lon != null) {
      _tracker.update(lat, lon);
      final t = elapsed.inMilliseconds / 1000;
      if (_tracker.reached >= 0 &&
          (_tracker.finished || _trace.isEmpty || t >= _trace.last.$1 + 1)) {
        _trace.add((t, _tracker.metres, lat, lon));
      }
      if (_tracker.finished) return _finish(elapsed);
      _runnerShown = _runnerGlide.update(_tracker.metres, elapsed);
      if (_tracker.reached >= 0 && !silent) _follow();
    }
    if (lat != null && lon != null && !ghostDone) {
      final gap = easeGap(_gap, _ghostAlong[i] - _tracker.metres);
      if (newSide(_gap, gap)) _side = _random.nextBool() ? 1 : -1;
      _gap = gap;
      final ghostPassed = _overtakes.update(gap, elapsed);
      if (ghostPassed != null) {
        ghostPassed ? _ghostPasses++ : _runnerPasses++;
        if (!silent) {
          final sound = ghostPassed ? _ghostOvertakes! : _runnerOvertakes!;
          SoLoud.instance.play(sound);
          _overtakeEnds = elapsed + SoLoud.instance.getLength(sound);
        }
      }
      if (silent) return;
      _report(gap, elapsed);
      final at = _reportAt;
      final duck = at == null ? 1.0 : duckGain(elapsed - at, _speechEnds);
      final offset = ghostOffset(gap, _side);
      final cutoff = lowPassCutoff(offset), gain = behindGain(offset) * duck;
      SoLoud.instance.setVolume(_heartHandle!, heartbeatVolume(gap) * duck);
      // Footsteps carry furthest; breathing only kicks in closer.
      for (final (source, handle, range) in [
        (_footsteps!, _ghostHandle!, footstepsRange),
        (_breathing!, _breathHandle!, breathingRange),
      ]) {
        // SoLoud's listener faces -z, so "forward" is negative z.
        SoLoud.instance.set3dSourcePosition(handle, offset[0], 0, -offset[1]);
        SoLoud.instance.setVolume(
          handle,
          getVolume(offset, range: range) * gain,
        );
        if (!kIsWeb) {
          source.filters.biquadFilter.frequency(soundHandle: handle).value =
              cutoff;
        }
      }
    }
    setState(() {
      _elapsed = elapsed;
      _tickIndex = i;
    });
  }

  /// Every [reportInterval], once any overtake sound has finished: ducks the ghost's
  /// sounds, reads out the gap ("Ghost is 120 metres ahead"), then brings them back.
  void _report(double gap, Duration now) {
    final at = _reportAt;
    if (at == null) {
      if (now < _nextReport || now < _overtakeEnds) return;
      _nextReport += reportInterval;
      _reportAt = now;
      // Loads while the ghost fades down; the clip is picked for the gap now.
      SoLoud.instance
          .loadAsset(statusClip(gap))
          .then(
            (source) => mounted
                ? _speech = source
                : SoLoud.instance.disposeSource(source),
            onError: (Object e) {
              debugPrint('Status report: $e');
              _reportAt = null; // don't hold the ghost down
            },
          );
      return;
    }
    final since = now - at, speech = _speech, ends = _speechEnds;
    if (ends == null && speech != null && since >= duckFade) {
      _speechHandle = SoLoud.instance.play(speech);
      _speechEnds = since + SoLoud.instance.getLength(speech);
    } else if (ends != null && since >= ends + duckFade) {
      SoLoud.instance.disposeSource(speech!);
      _speech = _speechHandle = null;
      _reportAt = _speechEnds = null;
    }
  }

  /// Keeps the runner in view, above the stats panel, at whatever zoom the user pinched to.
  void _follow() => _mapController.move(
    _latLng(pointAt(_waypoints, _runnerShown)),
    _mapController.camera.zoom,
    offset: const Offset(
      0,
      -130,
    ), // centred above the panel and buttons (bottom ~260px)
  );

  /// Dummy run: a fake runner on the ghost's route, swapping places with it every 75s.
  void _simulateRunner(Duration elapsed) {
    final route = widget.route;
    final p = route[dummyRunnerTick(elapsed.inSeconds, tick, route.length)];
    _runnerLon = p[0];
    _runnerLat = p[1];
  }

  /// STOP sits next to PAUSE and can't be undone, so ask first.
  Future<void> _confirmStop() async {
    final error = Theme.of(context).colorScheme.error;
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Stop the run?'),
        content: const Text("You can't resume it afterwards."),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep going'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: error),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    // The run may have finished or failed while the dialog was open.
    if (stop == true && mounted && _finished == null && _error == null) _stop();
  }

  void _stop() {
    _teardown();
    setState(() {
      _finished = 'Run stopped, not saved';
      _countdown = null; // stopped mid-countdown: drop the frozen number
    });
  }

  /// The runner reached the finish: on to the results.
  void _finish(Duration elapsed) {
    _teardown();
    // Ghost ahead at the finish = it won (`Attempt.won`).
    if (_overtakes.finish(ghostAhead: elapsed >= _ghostTime) case final g?) {
      g ? _ghostPasses++ : _runnerPasses++;
    }
    // Replace this page's own route, not whatever's on top (the Stop dialog may be open).
    Navigator.of(context).replace(
      oldRoute: ModalRoute.of(context)!,
      newRoute: MaterialPageRoute(
        builder: (_) => ResultsPage(
          run: widget,
          attempt: Attempt(
            ranAt: DateTime.now(),
            time: elapsed,
            ghostTime: _ghostTime,
            metres: _ghostAlong.last,
            splits: splits(
              [for (final s in _trace) (s.$1, s.$2)],
              _ghostAlong,
              tick,
            ),
            trace: _trace,
            dummy: widget.dummy,
            pace: widget.source?.pace ?? '',
            elevation: widget.source?.elevation ?? false,
            ghostOvertakes: _ghostPasses,
            runnerOvertakes: _runnerPasses,
          ),
        ),
      ),
    );
  }

  void _teardown() {
    _timer?.cancel();
    _timer = null;
    _gps?.cancel();
    _gps = null;
    _walkTimer?.cancel();
    _stopGhostAudio();
  }

  void _stopGhostAudio() {
    for (final handle in _handles) {
      SoLoud.instance.stop(handle);
    }
    _ghostHandle = _breathHandle = _heartHandle = _speechHandle = null;
  }

  LatLng _latLng(List<double> p) => LatLng(p[1], p[0]);

  @override
  Widget build(BuildContext context) {
    final countdown = _countdown;
    final over = _finished != null || _error != null;
    final shown = !over && _timer != null; // counting down or running
    final started =
        shown && countdown == null; // buttons stay disabled until GO
    return Scaffold(
      body: Stack(
        children: [
          // One labelled map for screen readers, not the map's gestures as a "button" of
          // emoji; the panel below reads out the gap.
          Positioned.fill(
            child: Semantics(
              label: 'Map of the route',
              image: true,
              child: ExcludeSemantics(child: _map()),
            ),
          ),
          // Under the controls so Pause/Stop stay visible during the countdown.
          if (countdown != null ||
              (_elapsed.inSeconds < 1 && !over && !_waiting && !_previewing))
            Positioned.fill(child: _countdownOverlay(countdown)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              // Phone-width controls on a wide screen; the map still fills it.
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!_previewing)
                        Stack(
                          alignment: Alignment.center,
                          children: [
                            _clock(),
                            if (widget.dummy && started)
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: _skip,
                                  style: TextButton.styleFrom(
                                    foregroundColor: neon,
                                    backgroundColor: Colors.black.withValues(
                                      alpha: 0.8,
                                    ),
                                    side: BorderSide(
                                      color: neon.withValues(alpha: 0.4),
                                    ),
                                  ),
                                  child: const Text('Skip'),
                                ),
                              ),
                          ],
                        ),
                      const Spacer(),
                      _previewing
                          ? _preview()
                          : countdown != null
                          ? const SizedBox.shrink() // hidden under the countdown
                          : _panel(),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        spacing: 24,
                        children: _previewing
                            ? [
                                NeonButton(
                                  label: 'Back',
                                  onPressed: () => Navigator.pop(context),
                                ),
                                if (!widget.previewOnly)
                                  NeonButton(label: 'Next', onPressed: _next),
                              ]
                            : [
                                if (_waiting && !over)
                                  NeonButton(
                                    label: 'Ready',
                                    onPressed: _atStart ? _ready : null,
                                  ),
                                if (shown)
                                  NeonButton(
                                    label: started && !_runTime.isRunning
                                        ? 'Go'
                                        : 'Pause',
                                    onPressed: started ? _togglePause : null,
                                  ),
                                if (_error != null)
                                  NeonButton(label: 'Retry', onPressed: _retry),
                                NeonButton(
                                  label: over ? 'Done' : 'Stop',
                                  danger: !over,
                                  // Loading included: it can take a while (location permission).
                                  onPressed: over
                                      ? () => Navigator.pop(context)
                                      : _confirmStop,
                                ),
                              ],
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Esri, HERE, Garmin, © OpenStreetMap contributors',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 10, color: Colors.white38),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  late final _line = [for (final p in _waypoints) _latLng(p)];
  (int, PolylineLayer)?
  _routeLines; // the waypoint it's split at, and the layer

  /// The route: gray where the runner has been, green still to go, split at the last
  /// waypoint passed (under the 👟). Reused until the next one: a new layer makes the
  /// map re-project every point of the route, too slow to do every tick on a long run.
  PolylineLayer _routeLayer(bool onRoute) {
    final k = onRoute ? max(0, (_runnerShown / waypointSpacing).floor()) : -1;
    if (_routeLines case (final at, final layer) when at == k) return layer;
    final (covered, toGo) = splitAt(_waypoints, k * waypointSpacing);
    final layer = PolylineLayer(
      polylines: [
        if (onRoute)
          Polyline(
            points: [for (final p in covered) _latLng(p)],
            strokeWidth: 4,
            color: Colors
                .grey
                .shade300, // light enough to stand out from the gray roads
            borderStrokeWidth: 2,
            borderColor: Colors.black54,
          ),
        Polyline(
          points: onRoute ? [for (final p in toGo) _latLng(p)] : _line,
          strokeWidth: 4,
          color: neon,
          borderStrokeWidth: 6,
          borderColor: neon.withValues(alpha: 0.25),
        ),
      ],
    );
    _routeLines = (k, layer);
    return layer;
  }

  Widget _map() {
    final ghost = pointAt(_waypoints, _ghostAlong[_tickIndex]);
    final runner = _tracker.reached < 0
        ? null
        : pointAt(_waypoints, _runnerShown);
    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        backgroundColor: Colors.black,
        // The whole route for the preview; _prepare then moves to the start, and _follow takes over once running.
        initialCameraFit: CameraFit.coordinates(
          coordinates: _line,
          padding: _fitPadding(32, 40, 400), // clear of the panel and buttons
          maxZoom: 17,
        ),
      ),
      children: [
        // Esri Dark Gray Canvas: plain streets, no points of interest, plus a layer of just street names.
        // shortcut: keyless public tiles, fine for dev/field testing; Esri's terms need an ArcGIS account
        // (or another keyed provider) before release.
        for (final layer in ['Base', 'Reference'])
          TileLayer(
            urlTemplate:
                'https://services.arcgisonline.com/arcgis/rest/services/Canvas/World_Dark_Gray_$layer/MapServer/tile/{z}/{y}/{x}',
            userAgentPackageName: 'com.example.ghost_runner',
            maxNativeZoom:
                16, // deeper zooms return "no data" tiles; upscale z16 instead
          ),
        _routeLayer(runner != null),
        MarkerLayer(
          markers: [
            _flag(widget.route.last, '🏆'),
            // Over the finish, which shares its spot on a loop; 🏁 reads as finish too.
            _flag(widget.route.first, '🏁'),
            if (!_waiting && !_previewing) _marker(ghost, '👻'),
            if (runner != null) _marker(runner, '👟'),
            // Before the run the runner isn't on the route yet: show the raw GPS fix.
            if (runner == null && _runnerLat != null)
              _marker([_runnerLon!, _runnerLat!], '👟'),
          ],
        ),
      ],
    );
  }

  /// The 🏁 / 🏆, big (44px) and standing above its point like a pin, so the ghost and
  /// runner on the point stay visible.
  Marker _flag(List<double> p, String emoji) =>
      _marker(p, emoji, size: 44, alignment: Alignment.topCenter);

  /// Small by default (24px ≈ 16m at zoom 17) so the ghost and runner don't hide each other until very close.
  Marker _marker(
    List<double> p,
    String emoji, {
    double size = 24,
    Alignment? alignment,
  }) => Marker(
    point: _latLng(p),
    width: size,
    height: size,
    alignment: alignment,
    child: Container(
      decoration: BoxDecoration(
        color: Colors.black,
        shape: BoxShape.circle,
        border: Border.all(color: neon, width: size > 30 ? 2 : 1.5),
      ),
      alignment: Alignment.center,
      child: Text(emoji, style: TextStyle(fontSize: size / 2)),
    ),
  );

  Widget _clock() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(32),
      border: Border.all(color: neon.withValues(alpha: 0.4)),
    ),
    child: Text(
      formatDuration(_elapsed),
      style: const TextStyle(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        fontFeatures: [FontFeature.tabularFigures()],
      ),
    ),
  );

  Widget _panel() {
    final textTheme = Theme.of(context).textTheme;
    final gap = _gap;
    // Paused keeps saying who's ahead.
    final paused = !_runTime.isRunning && _finished == null ? 'Paused · ' : '';
    final String big, small;
    if (_error != null) {
      big = '!';
      small = _error!;
    } else if (!_waiting && _timer == null && _finished == null) {
      // Sounds and location permission, before the start check.
      big = '';
      small = 'Loading…';
    } else if (_waiting &&
        _finished == null &&
        (!widget.dummy || widget.walkToStart)) {
      final lat = _runnerLat, lon = _runnerLon;
      if (lat == null || lon == null) {
        big = '--';
        small = 'Waiting for GPS…';
      } else {
        big = '${metresToStart(lat, lon, widget.route).round()} m';
        small = _atStart ? 'At the start' : 'Go to the 🏁 start';
      }
    } else if (_elapsed >= _ghostTime) {
      big = '${(_ghostAlong.last - _tracker.metres).round()} m';
      small = '${paused}To the finish';
    } else if (gap == null) {
      // Blank (same height) until there's a gap to show, except a real run with no fix yet.
      final noFix = !_waiting && !widget.dummy && _finished == null;
      big = _waiting && _finished == null ? 'Ready Up' : (noFix ? '--' : '');
      small = noFix ? 'Waiting for GPS…' : '';
    } else {
      big = '${gap.abs().round()} m';
      small = '$paused${gap >= 0 ? 'Ghost ahead' : 'Ghost behind'}';
    }
    // Green while the runner leads, red while the ghost does (or on an error).
    final color = _error != null || (gap ?? 0) > 0
        ? Theme.of(context).colorScheme.error
        : neon;
    final bigStyle = neonText(44).copyWith(
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    // A big line with nothing under it (Ready Up) is centred over the whole panel, which keeps its usual height.
    final lone = small.isEmpty && big.isNotEmpty;
    return _card(
      color: color,
      Stack(
        alignment: Alignment.center,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_finished != null) Text(_finished!, style: _titleStyle),
              Text(lone ? '' : big, style: bigStyle),
              Text(
                small,
                textAlign: TextAlign.center,
                style: textTheme.titleSmall?.copyWith(
                  color: _error != null
                      ? Theme.of(context).colorScheme.error
                      : Colors.white70,
                ),
              ),
            ],
          ),
          if (lone) Text(big, style: bigStyle),
        ],
      ),
    );
  }

  /// Route preview: distance, climb and the ghost's time and pace, before heading to the start.
  Widget _preview() {
    final metres = widget.metres ?? _ghostAlong.last;
    final gain = widget.elevationGain;
    return _card(
      Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Text('Route preview', style: _titleStyle),
          ...statRows(context, [
            ('Distance', formatKm(metres), neon),
            ('Elevation gain', gain == null ? '--' : '${gain.round()} m', neon),
            if (!widget.previewOnly) ...[
              ('Ghost time', formatDuration(_ghostTime), neon),
              ('Ghost pace', formatPace(_ghostTime, metres), neon),
            ],
          ]),
        ],
      ),
    );
  }

  TextStyle? get _titleStyle => Theme.of(context).textTheme.titleMedium;

  Widget _card(Widget child, {Color color = neon}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.85),
      borderRadius: BorderRadius.circular(24),
      border: Border.all(color: color.withValues(alpha: 0.4)),
    ),
    child: child,
  );

  Widget _countdownOverlay(int? countdown) => IgnorePointer(
    ignoring: countdown == null, // let the map through once GO! shows
    child: ColoredBox(
      color: Colors.black.withValues(alpha: 0.7),
      child: Center(
        child: countdown == null && _error == null && _timer == null
            ? const CircularProgressIndicator() // loading sounds / GPS
            : Text(countdown?.toString() ?? 'Go!', style: neonText(140)),
      ),
    ),
  );
}

String formatKm(double metres) => '${(metres / 1000).toStringAsFixed(2)} km';

String formatPace(Duration time, double metres) {
  final pace = pacePerKm(time, metres);
  return pace == null ? '--' : '${formatDuration(pace)} /km';
}

/// Stats two to a row: a big value in its colour over a small label.
List<Widget> statRows(
  BuildContext context,
  List<(String, String, Color)> stats,
) {
  final labelStyle = Theme.of(
    context,
  ).textTheme.labelMedium?.copyWith(color: Colors.white70);
  return [
    for (var i = 0; i < stats.length; i += 2)
      Row(
        children: [
          for (final (label, value, color) in stats.skip(i).take(2))
            Expanded(
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      style: neonText(22).copyWith(
                        color: color,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Text(label, style: labelStyle, textAlign: TextAlign.center),
                ],
              ),
            ),
        ],
      ),
  ];
}

/// After the finish, or a saved attempt: the margin, both times and paces, the distance,
/// overtakes and the splits. Green where the runner did better, red where the ghost did.
/// The GPX file's own run (no ghost) shows its time, pace, distance and a chart of its splits.
class ResultsPage extends StatefulWidget {
  const ResultsPage({super.key, required this.attempt, this.run, this.onRace});

  final Attempt attempt;
  // The run just finished, saved as the page opens. Null for an attempt opened from Previous runs.
  final RunPage? run;
  // A saved attempt: race a ghost copying it.
  final VoidCallback? onRace;

  @override
  State<ResultsPage> createState() => _ResultsPageState();
}

class _ResultsPageState extends State<ResultsPage> {
  bool _showPace = false; // the pace chart, else the lead table

  @override
  void initState() {
    super.initState();
    // Saved on arrival rather than on Finish, so leaving by the system back button doesn't lose the run.
    if (widget.run?.source != null) _save();
  }

  Future<void> _save() async {
    final run = widget.run!, source = run.source!;
    try {
      await saveRun(
        source,
        run.route,
        run.elevationGain,
        widget.attempt,
        () async {
          // The ghost already ran the original.
          if (source.pace.isEmpty) return run.route;
          final response = await postRoute(
            utf8.encode(source.gpx),
            source.fileName,
            '',
          );
          if (response.statusCode != 200) return null;
          final route =
              (jsonDecode(response.body) as Map<String, dynamic>)['route'];
          return route is List ? toPoints(route) : null;
        },
      );
    } catch (e) {
      debugPrint('Save run: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text("Couldn't save this run")));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.attempt;
    return Scaffold(
      // The buttons float over the splits, which scroll on underneath them, so more fit on screen.
      body: SafeArea(
        child: Stack(
          children: [
            // Phone-width on a wide screen, like the other pages.
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  // Bottom: room to scroll the last split up clear of the buttons (120px).
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16 + 120 + 16),
                  children: a.original ? _original(a) : _raced(a),
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 16,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 24,
                children: [
                  if (widget.run != null)
                    NeonButton(
                      label: 'Finish',
                      // Home, not back to the upload page.
                      onPressed: () =>
                          Navigator.popUntil(context, (route) => route.isFirst),
                    )
                  else ...[
                    NeonButton(
                      label: 'Back',
                      onPressed: () => Navigator.pop(context),
                    ),
                    if (widget.onRace != null)
                      NeonButton(label: 'Race', onPressed: widget.onRace),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  TextStyle? get _labelStyle =>
      Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white70);

  /// When it was run, for a saved attempt (the one just run is now).
  List<Widget> _date(Attempt a) => [
    if (widget.run == null || a.original)
      Text(
        formatDate(a.ranAt),
        textAlign: TextAlign.center,
        style: _labelStyle,
      ),
    const SizedBox(height: 16),
  ];

  static String _splitLabel(int i, int count, double metres) =>
      i == count - 1 ? 'Finish' : '${(metres / 1000).toStringAsFixed(1)} km';

  /// "Pace per 200m": for each split, a bar per pace (longer = faster, the fastest
  /// of all full width) with the pace beside it, and [legend] under the title.
  List<Widget> _paceChart(
    List<(String, List<(Duration, Color)>)> rows, {
    Widget? legend,
  }) {
    final paces = [
      for (final (_, bars) in rows)
        for (final (pace, _) in bars)
          if (pace > Duration.zero) pace.inMilliseconds,
    ];
    final fastest = paces.isEmpty ? 1 : paces.reduce(min);
    const valueStyle = TextStyle(
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return [
      Text(
        'Pace per 200m',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      ?legend,
      const SizedBox(height: 8),
      for (final (label, bars) in rows)
        Padding(
          // Pairs of bars get more room between them, so each split reads as one group.
          padding: EdgeInsets.symmetric(vertical: bars.length > 1 ? 6 : 3),
          child: Row(
            spacing: 8,
            children: [
              SizedBox(width: 56, child: Text(label, style: _labelStyle)),
              Expanded(
                child: Column(
                  spacing: 3,
                  children: [
                    for (final (pace, color) in bars)
                      Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                // A zero-length split (no time) gets no bar rather than an overlong one.
                                widthFactor: pace > Duration.zero
                                    ? min(1.0, fastest / pace.inMilliseconds)
                                    : 0,
                                child: Container(
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: color,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 52,
                            child: Text(
                              formatDuration(pace),
                              textAlign: TextAlign.right,
                              style: valueStyle,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ];
  }

  /// The GPX file's own run: no ghost to race, so its time, pace and a chart of its splits.
  List<Widget> _original(Attempt a) {
    final splits = a.splits;
    return [
      Text(
        'Original run',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(color: neon),
      ),
      ..._date(a),
      ...statRows(context, [
        ('Time', formatDuration(a.time), neon),
        ('Pace', formatPace(a.time, a.metres), neon),
        ('Distance', formatKm(a.metres), Colors.white),
      ]),
      const SizedBox(height: 24),
      ..._paceChart([
        for (final (i, (metres, _, pace, _)) in splits.indexed)
          (_splitLabel(i, splits.length, metres), [(pace, neon)]),
      ]),
    ];
  }

  /// A race against the ghost.
  List<Widget> _raced(Attempt a) {
    final metres = a.metres, ghostTime = a.ghostTime, time = a.time;
    final won = a.won;
    final red = Theme.of(context).colorScheme.error;
    final yours = won ? neon : red;
    final passes = a.runnerOvertakes - a.ghostOvertakes;
    final splits = a.splits;
    final labelStyle = _labelStyle;
    Widget cell(String text, TextStyle? style, {bool right = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        style: style,
        textAlign: right ? TextAlign.right : TextAlign.left,
      ),
    );
    const valueStyle = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w700,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    // Green where the runner was ahead, red where the ghost was, white where
    // they're level as shown (whole seconds).
    Widget leadCell(double lead) {
      final r = lead.round();
      return cell(
        r > 0 ? '+$r' : '$r',
        valueStyle.copyWith(
          color: r > 0
              ? neon
              : r < 0
              ? red
              : Colors.white,
        ),
        right: true,
      );
    }

    Widget legendKey(Color color, String label) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        Icon(Icons.square_rounded, size: 14, color: color),
        Text(label, style: labelStyle),
      ],
    );

    return [
      if (won) const Center(child: Text('🏆', style: TextStyle(fontSize: 64))),
      Text(
        // Rounded like the splits' lead (formatDuration alone truncates: 13.9s → 00:13 vs -14).
        '${won ? 'You beat the ghost' : 'The ghost won'} by ${formatDuration(Duration(seconds: ((time - ghostTime).abs().inMilliseconds / 1000).round()))}',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(color: yours),
      ),
      ..._date(a),
      ...statRows(context, [
        ('Your time', formatDuration(time), yours),
        ('Ghost time', formatDuration(ghostTime), Colors.white),
        ('Your pace', formatPace(time, metres), yours),
        ('Ghost pace', formatPace(ghostTime, metres), Colors.white),
        ('Distance', formatKm(metres), Colors.white),
        (
          'Overtakes you / ghost',
          '${a.runnerOvertakes} / ${a.ghostOvertakes}',
          passes > 0
              ? neon
              : passes < 0
              ? red
              : Colors.white,
        ),
      ]),
      const SizedBox(height: 24),
      Center(
        child: SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Gap')),
            ButtonSegment(value: true, label: Text('Pace')),
          ],
          selected: {_showPace},
          onSelectionChanged: (s) => setState(() => _showPace = s.single),
          showSelectedIcon: false,
          style: neonSegments,
        ),
      ),
      const SizedBox(height: 8),
      // Splits by distance: both paces over each, or the lead at the end of each.
      if (_showPace)
        ..._paceChart(
          [
            for (final (i, (metres, _, yours, ghost)) in splits.indexed)
              (
                _splitLabel(i, splits.length, metres),
                [(yours, neon), (ghost, red)],
              ),
          ],
          legend: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 16,
              children: [legendKey(neon, 'You'), legendKey(red, 'Ghost')],
            ),
          ),
        )
      else
        Table(
          border: const TableBorder(
            horizontalInside: BorderSide(color: Colors.white12),
          ),
          children: [
            TableRow(
              children: [
                cell('Split', labelStyle),
                cell('Lead (s)', labelStyle, right: true),
              ],
            ),
            for (final (i, (metres, lead, _, _)) in splits.indexed)
              TableRow(
                children: [
                  cell(_splitLabel(i, splits.length, metres), valueStyle),
                  leadCell(lead),
                ],
              ),
          ],
        ),
    ];
  }
}
