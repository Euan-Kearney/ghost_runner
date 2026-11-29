import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'main.dart';
import 'run_math.dart';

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
    this.elevationGain,
    this.walkToStart = false,
    this.preview = true,
  });

  final List<List<double>> route; // ghost positions, one per 50ms tick
  final bool dummy;
  final bool walkToStart;
  final num?
  elevationGain; // metres climbed, null when the GPX has no elevation
  final bool preview; // start on the route preview (Retry skips it)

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
      _countdownTick;
  SoundHandle? _ghostHandle, _breathHandle, _heartHandle;
  double? _runnerLat, _runnerLon;
  double? _gap; // metres the ghost is ahead along the route (smoothed)
  late int _side = _random.nextBool()
      ? 1
      : -1; // ear the ghost passes: 1 right, -1 left
  late bool _previewing =
      widget.preview; // showing the whole route, before the start check
  bool _waiting =
      false; // loaded, waiting for the runner to reach the start and press Ready
  int? _countdown; // seconds left before the start, null once running
  final _runTime = Stopwatch(); // run time, stopped while paused
  Duration _elapsed = Duration.zero;
  Duration? _runnerTime; // set when the runner reaches the finish
  late final _ghostTime = tick * widget.route.length;
  int _tickIndex = 0;
  String? _error, _finished;

  @override
  void initState() {
    super.initState();
    if (!_previewing) _prepare();
  }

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
      _footsteps = await _loadWithFilter('assets/audio/Footsteps.mp3');
      _breathing = await _loadWithFilter('assets/audio/breathing.wav');
      _heartbeat = await SoLoud.instance.loadAsset(
        'assets/audio/heartbeat.wav',
      );
      _ghostOvertakes = await SoLoud.instance.loadAsset(
        'assets/audio/ghost_overtake.mp3',
      );
      _runnerOvertakes = await SoLoud.instance.loadAsset(
        'assets/audio/runner_overtake.mp3',
      );
      _countdownTick = await SoLoud.instance.loadAsset(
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
      padding: const EdgeInsets.fromLTRB(
        48,
        90,
        48,
        350,
      ), // clear of clock, panel and buttons
      maxZoom: 17,
    ),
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
      throw 'Location services are disabled.';
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw 'Location permission is needed to hear the ghost.';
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
    for (final handle in [_ghostHandle, _breathHandle, _heartHandle]) {
      if (handle != null) SoLoud.instance.setPause(handle, pause);
    }
    setState(() {});
  }

  void _onTick(Duration elapsed) {
    final route = widget.route;
    // The ghost waits at the finish, silent, until the runner gets there too.
    final ghostDone = elapsed >= _ghostTime;
    final i = min(
      elapsed.inMilliseconds ~/ tick.inMilliseconds,
      route.length - 1,
    );
    if (ghostDone) _stopGhostAudio();
    if (widget.dummy) _simulateRunner(elapsed);

    final lat = _runnerLat, lon = _runnerLon;
    if (lat != null && lon != null) {
      _tracker.update(lat, lon);
      if (_tracker.finished) return _finish(elapsed);
      _runnerShown = _runnerGlide.update(_tracker.metres, elapsed);
      if (_tracker.reached >= 0) _follow();
    }
    if (lat != null && lon != null && !ghostDone) {
      final raw = _ghostAlong[i] - _tracker.metres;
      final prev = _gap;
      // Ease towards the new gap (~1s) so 1Hz GPS fixes don't make the sound jump.
      final gap = prev == null ? raw : prev + (raw - prev) * 0.05;
      // Pick the side of the next overtake while the ghost is too far off for the switch to be heard.
      if (gap.abs() >= 20 && (prev ?? 0).abs() < 20) {
        _side = _random.nextBool() ? 1 : -1;
      }
      _gap = gap;
      switch (_overtakes.update(gap, elapsed)) {
        case true:
          SoLoud.instance.play(_ghostOvertakes!);
        case false:
          SoLoud.instance.play(_runnerOvertakes!);
        case null:
      }
      final offset = ghostOffset(gap, _side);
      final cutoff = lowPassCutoff(offset), gain = behindGain(offset);
      SoLoud.instance.setVolume(_heartHandle!, heartbeatVolume(gap));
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
      _finished = 'RUN STOPPED';
      _countdown = null; // stopped mid-countdown: drop the frozen number
    });
  }

  /// The runner reached the finish: show both times.
  void _finish(Duration elapsed) {
    _teardown();
    setState(() {
      _elapsed = _runnerTime = elapsed;
      _finished = elapsed < _ghostTime
          ? 'YOU BEAT THE GHOST'
          : 'THE GHOST WINS';
    });
  }

  /// Back to the start check with the same route, so the run restarts once the runner is at the 🏁.
  void _restart() => Navigator.pushReplacement(
    context,
    MaterialPageRoute(
      builder: (_) => RunPage(
        route: widget.route,
        dummy: widget.dummy,
        elevationGain: widget.elevationGain,
        walkToStart: widget.walkToStart,
        preview: false,
      ),
    ),
  );

  void _teardown() {
    _timer?.cancel();
    _timer = null;
    _gps?.cancel();
    _gps = null;
    _walkTimer?.cancel();
    _stopGhostAudio();
  }

  void _stopGhostAudio() {
    for (final handle in [_ghostHandle, _breathHandle, _heartHandle]) {
      if (handle != null) SoLoud.instance.stop(handle);
    }
    _ghostHandle = _breathHandle = _heartHandle = null;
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
          Positioned.fill(child: _map()),
          // Under the controls so Pause/Stop stay visible during the countdown.
          if (countdown != null ||
              (_elapsed.inSeconds < 1 && !over && !_waiting && !_previewing))
            Positioned.fill(child: _countdownOverlay(countdown)),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!_previewing) Center(child: _clock()),
                  const Spacer(),
                  _runnerTime != null
                      ? _results(_runnerTime!)
                      : _previewing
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
                            if (_runnerTime != null)
                              NeonButton(label: 'Retry', onPressed: _restart),
                            NeonButton(
                              label: _runnerTime != null
                                  ? 'Finish'
                                  : over
                                  ? 'Done'
                                  : 'Stop',
                              danger: !over,
                              onPressed: over
                                  ? () => Navigator.pop(context)
                                  : started || _waiting || countdown != null
                                  ? _confirmStop
                                  : null,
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
        ],
      ),
    );
  }

  Widget _map() {
    final line = [for (final p in _waypoints) _latLng(p)];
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
          coordinates: line,
          padding: const EdgeInsets.fromLTRB(
            32,
            40,
            32,
            400,
          ), // clear of the panel and buttons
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
        PolylineLayer(
          polylines: [
            Polyline(
              points: line,
              strokeWidth: 4,
              color: neon,
              borderStrokeWidth: 6,
              borderColor: neon.withValues(alpha: 0.25),
            ),
          ],
        ),
        MarkerLayer(
          markers: [
            _marker(widget.route.last, '🏆', 'Finish', size: 44),
            // Over the finish, which shares its spot on a loop; 🏁 reads as finish too.
            _marker(widget.route.first, '🏁', 'Start', size: 44),
            if (!_waiting && !_previewing)
              _marker(ghost, '👻', 'Ghost'), // it'd sit on the flag
            if (runner != null) _marker(runner, '👟', 'You'),
            // Before the run the runner isn't on the route yet: show the raw GPS fix.
            if (runner == null && _runnerLat != null)
              _marker([_runnerLon!, _runnerLat!], '👟', 'You'),
          ],
        ),
      ],
    );
  }

  /// Small by default (24px ≈ 16m at zoom 17) so the ghost and runner don't hide each other until very close.
  Marker _marker(
    List<double> p,
    String emoji,
    String label, {
    double size = 24,
  }) => Marker(
    point: _latLng(p),
    width: size,
    height: size,
    child: Semantics(
      label: label,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black,
          shape: BoxShape.circle,
          border: Border.all(color: neon, width: size > 30 ? 2 : 1.5),
        ),
        alignment: Alignment.center,
        child: Text(emoji, style: TextStyle(fontSize: size / 2)),
      ),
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
    final String big, small;
    if (_error != null) {
      big = '!';
      small = _error!;
    } else if (_waiting && (!widget.dummy || widget.walkToStart)) {
      final lat = _runnerLat, lon = _runnerLon;
      if (lat == null || lon == null) {
        big = '--';
        small = 'Waiting for GPS…';
      } else {
        big = '${metresToStart(lat, lon, widget.route).round()} m';
        small = _atStart ? 'AT THE START' : 'GO TO THE 🏁 START';
      }
    } else if (_elapsed >= _ghostTime) {
      big = '${(_ghostAlong.last - _tracker.metres).round()} m';
      small = !_runTime.isRunning && _finished == null
          ? 'PAUSED'
          : 'TO THE FINISH';
    } else if (gap == null) {
      // Blank (same height) until there's a gap to show, except a real run with no fix yet.
      final noFix = !_waiting && !widget.dummy;
      big = noFix ? '--' : '';
      small = _waiting ? 'Press Ready' : (noFix ? 'Waiting for GPS…' : '');
    } else {
      big = '${gap.abs().round()} m';
      small = !_runTime.isRunning && _finished == null
          ? 'PAUSED'
          : (gap >= 0 ? 'GHOST AHEAD' : 'GHOST BEHIND');
    }
    // Green while the runner leads, red while the ghost does.
    final color = (gap ?? 0) > 0 ? Theme.of(context).colorScheme.error : neon;
    return _card(
      color: color,
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_finished != null) Text(_finished!, style: _titleStyle),
          Text(
            big,
            style: neonText(44).copyWith(
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            small,
            textAlign: TextAlign.center,
            style: textTheme.titleSmall?.copyWith(
              letterSpacing: 3,
              color: _error != null
                  ? Theme.of(context).colorScheme.error
                  : Colors.white70,
            ),
          ),
        ],
      ),
    );
  }

  /// Route preview: distance, climb and the ghost's time and pace, before heading to the start.
  Widget _preview() {
    final metres = _ghostAlong.last;
    final gain = widget.elevationGain;
    final pace = pacePerKm(_ghostTime, metres);
    final stats = [
      ('DISTANCE', '${(metres / 1000).toStringAsFixed(2)} km'),
      ('ELEVATION GAIN', gain == null ? '--' : '${gain.round()} m'),
      ('GHOST TIME', formatDuration(_ghostTime)),
      ('GHOST PACE', pace == null ? '--' : '${formatDuration(pace)} /km'),
    ];
    final labelStyle = Theme.of(
      context,
    ).textTheme.labelMedium?.copyWith(letterSpacing: 2, color: Colors.white70);
    return _card(
      Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          Text('ROUTE PREVIEW', style: _titleStyle),
          for (final row in [stats.sublist(0, 2), stats.sublist(2)])
            Row(
              children: [
                for (final (label, value) in row)
                  Expanded(
                    child: Column(
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            value,
                            style: neonText(22).copyWith(
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Text(label, style: labelStyle),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Results: both finish times (the ghost's is fixed by the route), with a trophy if the runner won.
  Widget _results(Duration runner) {
    final textTheme = Theme.of(context).textTheme;
    return _card(
      Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          if (runner < _ghostTime)
            const Text('🏆', style: TextStyle(fontSize: 64)),
          Text(_finished!, style: _titleStyle),
          for (final (who, time) in [('YOU', runner), ('GHOST 👻', _ghostTime)])
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  who,
                  style: textTheme.titleSmall?.copyWith(letterSpacing: 3),
                ),
                Text(
                  formatDuration(time),
                  style: neonText(36).copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  TextStyle? get _titleStyle =>
      Theme.of(context).textTheme.titleMedium?.copyWith(letterSpacing: 3);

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
            : Text(countdown?.toString() ?? 'GO!', style: neonText(140)),
      ),
    ),
  );
}
