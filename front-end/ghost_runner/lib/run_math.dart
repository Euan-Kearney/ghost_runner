import 'dart:math';

/// One step of the ghost's route. Must match TICK_SECONDS in back-end/process_route.js.
const tick = Duration(milliseconds: 50);

const double _earthRadius = 6371000;
double _rad(double deg) => deg * pi / 180;

/// Offset from the runner to the ghost in metres, relative to the way the
/// runner is facing: `[right, forward]`.
/// [heading] is degrees clockwise from north (as given by GPS).
List<double> displacement({
  required double originLat,
  required double originLon,
  required double targetLat,
  required double targetLon,
  required double heading,
}) {
  final meanLat = _rad((originLat + targetLat) / 2);
  final east = _rad(targetLon - originLon) * cos(meanLat) * _earthRadius;
  final north = _rad(targetLat - originLat) * _earthRadius;

  final h = _rad(heading);
  return [east * cos(h) - north * sin(h), east * sin(h) + north * cos(h)];
}

/// Volume: 1 within 2m of the ghost, fading to 0 at [range] metres.
double getVolume(List<double> offset, {double range = 100}) {
  final distance = sqrt(offset[0] * offset[0] + offset[1] * offset[1]);
  return 1 - (distance.clamp(2.0, range) - 2.0) / (range - 2.0);
}

/// Metres at which the ghost's footsteps and breathing fade out.
const footstepsRange = 120.0, breathingRange = 50.0;

/// The runner's heartbeat: full when level with the ghost, silent from 20m
/// apart (ahead or behind). It's the runner's own, so not placed or muffled.
double heartbeatVolume(double gap) => getVolume([0, gap], range: 20);

/// Low-pass cutoff in Hz: 16kHz (clear) when the ghost is dead ahead, down to
/// 2kHz (muffled) dead behind. Stereo panning alone can't tell front from back;
/// ears dull sounds from behind, so muffling is the cue. Not lower: the steps'
/// 1-5kHz crunch is what cuts through wind and traffic outdoors.
double lowPassCutoff(List<double> offset) =>
    16000 * pow(2000 / 16000, _behind(offset)).toDouble();

/// Volume multiplier: 1 when the ghost is ahead, up to 2 dead behind, so a
/// ghost on your heels sounds close despite the muffling.
/// Above 1 is fine: SoLoud doesn't clamp volume, and the sounds peak at -6dB.
double behindGain(List<double> offset) => 1 + _behind(offset);

/// 0 when [offset] is dead ahead (or on top of the runner) .. 1 dead behind.
double _behind(List<double> offset) {
  final distance = sqrt(offset[0] * offset[0] + offset[1] * offset[1]);
  return distance == 0 ? 0 : (1 - offset[1] / distance) / 2;
}

/// Compass bearing in degrees (0 = north, 90 = east) from point 1 to point 2.
double bearing(double lat1, double lon1, double lat2, double lon2) {
  final east = _rad(lon2 - lon1) * cos(_rad((lat1 + lat2) / 2));
  final north = _rad(lat2 - lat1);
  return (atan2(east, north) * 180 / pi + 360) % 360;
}

/// Empty means "use the original run's pace"; otherwise m:ss or mm:ss per km,
/// not zero. Must match parseSpeed in back-end/process_route.js.
bool isValidPace(String pace) =>
    RegExp(r'^((?!0?0:00$)\d{1,2}:[0-5]\d)?$').hasMatch(pace.trim());

/// Average time per kilometre to cover [metres] in [time]; null if [metres] is 0.
Duration? pacePerKm(Duration time, double metres) => metres > 0
    ? Duration(milliseconds: (time.inMilliseconds * 1000 / metres).round())
    : null;

/// Converts a JSON route (`[[lon, lat], ...]`) to doubles.
List<List<double>> toPoints(List<dynamic> raw) => [
  for (final point in raw)
    [for (final n in point as List) (n as num).toDouble()],
];

/// The ghost's route, a point per [tick], from the server's response. It sends every `step`-th
/// tick plus the last of `ticks` (a 20th of the JSON); the ticks between are filled in on
/// straight lines. Null when there's no route (original pace without timestamps).
List<List<double>>? routeFromJson(Map<String, dynamic> body) {
  if (body case {
    'route': final List raw,
    'step': final int step,
    'ticks': final int ticks,
  }) {
    final samples = toPoints(raw);
    final route = <List<double>>[];
    for (var k = 0; k < ticks; k++) {
      final i =
          k ~/
          step; // samples[i] is tick i * step; the last sample is the last tick
      if (i + 1 >= samples.length) {
        route.add(samples.last);
        continue;
      }
      final a = samples[i], b = samples[i + 1];
      final t = (k - i * step) / (min((i + 1) * step, ticks - 1) - i * step);
      route.add([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]);
    }
    return route;
  }
  return null;
}

/// Metres between the runner at ([lat], [lon]) and a `[lon, lat]` point.
double metresTo(double lat, double lon, List<double> p) {
  final d = displacement(
    originLat: lat,
    originLon: lon,
    targetLat: p[1],
    targetLon: p[0],
    heading: 0,
  );
  return sqrt(d[0] * d[0] + d[1] * d[1]);
}

/// How close (metres) the runner must be to the route's first point to start.
const startRadius = 20.0;

/// Whether the runner at ([lat], [lon]) is close enough to the start of [route] to begin.
bool atStart(double lat, double lon, List<List<double>> route) =>
    metresTo(lat, lon, route.first) <= startRadius;

/// Metres from ([lat], [lon]) to the edge of the start circle; 0 inside it.
double metresToStart(double lat, double lon, List<List<double>> route) =>
    max(0, metresTo(lat, lon, route.first) - startRadius);

/// The map's bottom padding when fitting the camera: [bottom] (room for the panel and
/// buttons) on a tall screen, less on a short one so the route keeps 40% of [height].
double fitBottom(
  double height, {
  required double top,
  required double bottom,
}) => min(bottom, max(0, height * 0.6 - top));

/// Metres from the start of [route] to each of its points.
List<double> distanceAlong(List<List<double>> route) {
  final along = <double>[0];
  for (var i = 1; i < route.length; i++) {
    along.add(
      along.last + metresTo(route[i - 1][1], route[i - 1][0], route[i]),
    );
  }
  return along;
}

/// Distance between waypoints in metres.
const waypointSpacing = 5.0;

/// Points every [spacing] metres along [route] (with [along] from [distanceAlong]),
/// so waypoint k is k * [spacing] metres from the start.
List<List<double>> waypoints(
  List<List<double>> route,
  List<double> along, {
  double spacing = waypointSpacing,
}) {
  final points = <List<double>>[];
  for (var i = 0; i < route.length; i++) {
    while (points.length * spacing <= along[i]) {
      final a = route[max(i - 1, 0)], b = route[i];
      final t = i == 0
          ? 0.0
          : (points.length * spacing - along[i - 1]) /
                (along[i] - along[i - 1]);
      points.add([a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]);
    }
  }
  return points;
}

/// The `[lon, lat]` point [metres] along the route, from its [waypoints]
/// (k * [spacing] metres from the start), clamped to the start and finish.
List<double> pointAt(
  List<List<double>> waypoints,
  double metres, {
  double spacing = waypointSpacing,
}) {
  final k = (metres / spacing).clamp(0.0, waypoints.length - 1.0);
  final i = k.floor();
  if (i + 1 >= waypoints.length) return waypoints[i];
  final a = waypoints[i], b = waypoints[i + 1], t = k - i;
  return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
}

/// The ghost's route (a `[lon, lat]` per [tick]) replaying a saved run: its [trace] of
/// (seconds, metres along) placed on the route's [waypoints]. Metres are scaled so the
/// last sample lands on the finish, in case the trace and waypoints differ slightly in length.
List<List<double>> ghostFromTrace(
  List<(double, double)> trace,
  List<List<double>> waypoints, {
  double spacing = waypointSpacing,
}) {
  final samples = [if (trace.first.$1 > 0) (0.0, 0.0), ...trace];
  final end = samples.last.$1;
  final scale = (waypoints.length - 1) * spacing / samples.last.$2;
  final ticks = max(2, (end * 1000 / tick.inMilliseconds).round());
  final ghost = <List<double>>[];
  var j = 0;
  for (var i = 0; i < ticks; i++) {
    // Spread the ticks over the whole run so the last one is at the finish.
    final t = end * i / (ticks - 1);
    while (j < samples.length - 2 && samples[j + 1].$1 <= t) {
      j++;
    }
    final (t0, m0) = samples[j];
    final (t1, m1) = samples[j + 1];
    final m = t1 > t0 ? m0 + (m1 - m0) * (t - t0) / (t1 - t0) : m1;
    ghost.add(pointAt(waypoints, m * scale, spacing: spacing));
  }
  return ghost;
}

/// [waypoints] split [metres] along into the stretch covered and the stretch
/// to go, both including the point at [metres] so the two lines meet.
(List<List<double>>, List<List<double>>) splitAt(
  List<List<double>> waypoints,
  double metres, {
  double spacing = waypointSpacing,
}) {
  final at = pointAt(waypoints, metres, spacing: spacing);
  final i = (metres / spacing).clamp(0.0, waypoints.length - 1.0).floor() + 1;
  return ([...waypoints.take(i), at], [at, ...waypoints.skip(i)]);
}

/// Tracks how far along the route the runner is. A waypoint only counts once the
/// one before it has, except up to [maxMissed] in a row may be skipped for GPS
/// dropouts, so shortcuts and later laps over the same path don't count.
// shortcut: losing GPS for more than maxMissed waypoints leaves the runner stuck
// until they return to the route there; upgrade to a window that grows with time since the last fix.
class WaypointTracker {
  WaypointTracker(
    this.waypoints, {
    this.spacing = waypointSpacing,
    this.radius = 15,
    this.maxMissed = 10,
  });

  final List<List<double>> waypoints;
  final double spacing, radius;
  final int maxMissed;

  /// Index of the last waypoint reached, -1 before the first.
  int reached = -1;

  /// Metres along the route.
  double metres = 0;

  /// At the last waypoint, within [spacing] of the finish.
  bool get finished => reached == waypoints.length - 1;

  void update(double lat, double lon) {
    // The closest waypoint within reach, counting the current one so standing still doesn't advance.
    var bestDistance = radius;
    var best = -1;
    final end = min(reached + maxMissed + 2, waypoints.length);
    for (var k = max(reached, 0); k < end; k++) {
      final d = metresTo(lat, lon, waypoints[k]);
      if (d < bestDistance) {
        bestDistance = d;
        best = k;
      } else if (best >= 0 && d > bestDistance + spacing / 2) {
        // Past the closest stretch: don't jump to where the route doubles back past the runner.
        break;
      }
    }
    if (best >= 0) reached = best;
    if (reached < 0) return;
    metres = reached * spacing;
    if (reached + 1 < waypoints.length) {
      // Add how far past the waypoint the runner is, so progress is smooth rather than 5m steps.
      final p = waypoints[reached], q = waypoints[reached + 1];
      final ahead = displacement(
        originLat: p[1],
        originLon: p[0],
        targetLat: lat,
        targetLon: lon,
        heading: bearing(p[1], p[0], q[1], q[0]),
      )[1];
      metres += ahead.clamp(-spacing, spacing);
    }
  }
}

/// Smooths a reading that only changes on each GPS fix (~1Hz) into one that
/// moves every tick: each new reading is reached over the time the previous
/// one took to arrive, so the runner glides at their pace about one fix behind.
class Glide {
  double? _from, _to;
  Duration _start = Duration.zero, _length = Duration.zero;

  double update(double reading, Duration now) {
    if (reading != _to) {
      _from = _to == null ? reading : _at(now);
      _length = now - _start;
      _start = now;
      _to = reading;
    }
    return _at(now);
  }

  double _at(Duration now) {
    final t = _length <= Duration.zero
        ? 1.0
        : ((now - _start).inMicroseconds / _length.inMicroseconds).clamp(
            0.0,
            1.0,
          );
    return _from! + (_to! - _from!) * t;
  }
}

/// Eases the gap (metres the ghost is ahead) towards a new [raw] reading over
/// ~1s of ticks, so 1Hz GPS fixes don't make the sound jump.
double easeGap(double? prev, double raw) =>
    prev == null ? raw : prev + (raw - prev) * 0.05;

/// Whether to re-pick the ear the ghost passes: it has just moved 20m away,
/// too far off for the switch to be heard.
bool newSide(double? prev, double gap) =>
    gap.abs() >= 20 && (prev ?? 0).abs() < 20;

/// How far to the side of the runner the ghost's sound passes, in metres.
const passingSide = 1.5;

/// Where to play the ghost, as `[right, forward]` metres: [gap] metres straight
/// ahead (behind if negative), [passingSide] to one [side] (1 right, -1 left),
/// so the sound sweeps round that ear as it overtakes.
List<double> ghostOffset(double gap, int side) => [side * passingSide, gap];

/// Spots overtakes from the gap (metres the ghost is ahead along the route).
class OvertakeDetector {
  static const cooldown = Duration(seconds: 5);

  bool? _announced; // was the ghost ahead at the last overtake (or the start)
  Duration? _last;

  /// True when the ghost has just overtaken the runner, false when the runner
  /// has just overtaken the ghost, otherwise null. At most one per [cooldown], so
  /// running neck and neck doesn't spam sounds; a pass during the cooldown is
  /// announced once it ends, if it still holds.
  bool? update(double gap, Duration now) {
    if (gap == 0) return null;
    final ahead = gap > 0;
    if (_announced == null) {
      _announced = ahead; // the starting order isn't an overtake
      return null;
    }
    if (ahead == _announced) return null;
    if (_last != null && now - _last! < cooldown) return null;
    _last = now;
    return _announced = ahead;
  }

  /// The finishing order ([ghostAhead]: the ghost won), as [update] reports a pass. The
  /// smoothed gap lags and the cooldown may hold one back, so a pass in the last moments
  /// would otherwise go uncounted.
  bool? finish({required bool ghostAhead}) {
    if (_announced == null || ghostAhead == _announced) return null;
    return _announced = ghostAhead;
  }
}

/// Run time between status reports ("Ghost is X metres ahead").
const reportInterval = Duration(minutes: 1);

/// The pre-rendered status report for [gap] (metres the ghost is ahead):
/// rounded to 10m, or 100m from a kilometre, "level" within 5m. Clips are made
/// by tool/status_clips.py.
// shortcut: gaps past 5km are read as 5000 metres; render more clips if runs get that lopsided.
String statusClip(double gap) {
  final m = gap.abs();
  final rounded = m < 995
      ? (m / 10).round() * 10
      : min((m / 100).round() * 100, 5000);
  final name = rounded == 0
      ? 'level'
      : '${rounded}_${gap > 0 ? 'ahead' : 'behind'}';
  return 'assets/audio/status/$name.mp3';
}

/// How long the ghost's sounds take to fade down before a report, and back up after.
const duckFade = Duration(milliseconds: 500);

/// The ghost's volume while ducked under a report.
const duckFloor = 0.25;

/// Ghost volume multiplier [since] a report began: down to [duckFloor] over
/// [duckFade], held while the speech plays, back up over [duckFade] once it
/// [ends] (also since the report began; null until the speech has started).
double duckGain(Duration since, Duration? ends) {
  double fades(Duration d) => d.inMicroseconds / duckFade.inMicroseconds;
  final down = min(
    fades(since),
    ends == null ? 1.0 : fades(ends + duckFade - since),
  );
  return 1 - (1 - duckFloor) * down.clamp(0.0, 1.0);
}

/// Seconds into the ghost's run when it first reached [metres] along the route
/// ([ghostAlong] from [distanceAlong], one point per [tick]); its finish time past the end.
double ghostSecondsAt(List<double> ghostAlong, double metres, Duration tick) {
  var lo = 0,
      hi = ghostAlong.length; // binary search: first point at or past metres
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    ghostAlong[mid] < metres ? lo = mid + 1 : hi = mid;
  }
  return lo * tick.inMilliseconds / 1000;
}

/// The race split every [spacing] metres to the end of the route, from the runner's
/// `(seconds, metres along)` [samples] (the last at the finish). For each split,
/// `(metres, lead, yourPace, ghostPace)`: how many seconds ahead of the ghost the
/// runner was at its end (negative = behind), and each one's time per km over it.
List<(double, double, Duration, Duration)> splits(
  List<(double, double)> samples,
  List<double> ghostAlong,
  Duration tick, {
  double spacing = 200,
}) {
  if (samples.isEmpty) return [];
  final rows = <(double, double, Duration, Duration)>[];
  Duration perKm(double seconds, double metres) =>
      Duration(milliseconds: (seconds / metres * 1e6).round());
  var i = 0;
  var from = 0.0, fromT = 0.0, fromGhost = 0.0; // the start, together
  while (from < ghostAlong.last) {
    final to = min(from + spacing, ghostAlong.last);
    while (i < samples.length && samples[i].$2 < to) {
      i++;
    }
    // When the runner reached `to`, between the samples either side of it; past the
    // last sample (the finish, up to a waypoint short of the end) counts as there.
    final double t;
    if (i == samples.length) {
      t = samples.last.$1;
    } else {
      final (t0, m0) = i > 0 ? samples[i - 1] : (0.0, 0.0);
      final (t1, m1) = samples[i];
      t = m1 <= m0 ? t1 : t0 + (to - m0) / (m1 - m0) * (t1 - t0);
    }
    final ghost = ghostSecondsAt(ghostAlong, to, tick);
    rows.add((
      to,
      ghost - t,
      perKm(t - fromT, to - from),
      perKm(ghost - fromGhost, to - from),
    ));
    from = to;
    fromT = t;
    fromGhost = ghost;
  }
  return rows;
}

/// Dummy run (desk testing): the tick of the ghost's route the simulated runner is
/// at after [seconds] (whole seconds, like a 1Hz GPS fix). It trails the ghost by a
/// lag swinging between ±[maxLag] seconds, so they swap places every [cycle] seconds,
/// ghost ahead first. maxLag < cycle / π keeps the runner moving forwards.
int dummyRunnerTick(
  int seconds,
  Duration tick,
  int routeLength, {
  double cycle = 75,
  double maxLag = 20,
}) {
  final t = seconds - maxLag * sin(pi * seconds / cycle);
  return (t * 1000 / tick.inMilliseconds).round().clamp(0, routeLength - 1);
}

/// Speed (m/s) of the simulated walk to the start: brisker than walking, so
/// desk tests don't wait long.
const walkToStartSpeed = 5;

/// Where a dummy runner walking in a straight line from [from] to [start]
/// (both `[lon, lat]`) is after [seconds], stopping at the start.
List<double> walkToStartPoint(
  List<double> from,
  List<double> start,
  double seconds,
) {
  final distance = metresTo(from[1], from[0], start);
  final f = distance == 0
      ? 1.0
      : min(1.0, walkToStartSpeed * seconds / distance);
  return [
    from[0] + (start[0] - from[0]) * f,
    from[1] + (start[1] - from[1]) * f,
  ];
}
