import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

import 'run_math.dart';

/// The GPX file and settings a ghost was built from, so its runs can be saved under the route.
class RunSource {
  const RunSource({
    required this.fileName,
    this.name = '',
    required this.gpx,
    required this.hasTimestamps,
    required this.pace,
    required this.elevation,
  });

  final String fileName;
  final String
  name; // typed at upload, '' = keep the route's name (the file name for a new one)
  final String gpx; // the file's text
  final bool hasTimestamps;
  final String pace; // the ghost's mm:ss per km, '' for the original run's pace
  final bool elevation; // "Adjust for elevation" was on
}

/// One run of a route: everything the results page shows, plus the runner's track.
class Attempt {
  const Attempt({
    this.id,
    required this.ranAt,
    required this.time,
    required this.ghostTime,
    required this.metres,
    required this.splits,
    this.trace = const [],
    this.original = false,
    this.dummy = false,
    this.pace = '',
    this.elevation = false,
    this.ghostOvertakes = 0,
    this.runnerOvertakes = 0,
  });

  final int? id;
  final DateTime ranAt;
  final Duration time, ghostTime;
  final double metres; // the route's length
  final List<(double, double, Duration, Duration)> splits; // from `splits`
  // (seconds, metres along, lat, lon) about once a second. Not loaded back (nothing shows it yet).
  final List<(double, double, double, double)> trace;
  final bool original; // the GPX file's own run, not one raced in the app
  final bool dummy;
  final String pace;
  final bool elevation;
  final int ghostOvertakes, runnerOvertakes;

  bool get won => time < ghostTime;
}

/// A saved route as listed: its personal best is its fastest attempt (the original run included).
typedef SavedRoute = ({
  int id,
  String name,
  double metres,
  num? elevationGain,
  Duration? pb,
});

/// Overridden by tests (`inMemoryDatabasePath`). A bare name lives in the platform's database folder
/// (IndexedDB on web).
String runsDbPath = 'ghost_runner.db';
Future<Database>? _db;

/// The database, created on first use.
Future<Database> runsDb() => _db ??= openDatabase(
  runsDbPath,
  version: 1,
  onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
  onCreate: (db, _) async {
    await db.execute('''
      CREATE TABLE routes(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        gpx TEXT NOT NULL,              -- the uploaded file: lat, lon, elevation, times
        points TEXT NOT NULL,           -- [[lon, lat]] every 5m, for the map
        distance_m REAL NOT NULL,
        elevation_gain_m REAL,          -- null when the GPX has no elevation
        has_timestamps INTEGER NOT NULL,
        created_at INTEGER NOT NULL     -- ms since epoch
      )''');
    await db.execute('''
      CREATE TABLE attempts(
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        route_id INTEGER NOT NULL REFERENCES routes(id) ON DELETE CASCADE,
        ran_at INTEGER NOT NULL,        -- ms since epoch
        original INTEGER NOT NULL,      -- 1: the GPX file's own run
        dummy INTEGER NOT NULL,
        pace TEXT NOT NULL,             -- the ghost's, '' = original pace
        elevation INTEGER NOT NULL,
        time_ms INTEGER NOT NULL,
        ghost_ms INTEGER NOT NULL,
        distance_m REAL NOT NULL,
        ghost_overtakes INTEGER NOT NULL,
        runner_overtakes INTEGER NOT NULL,
        splits TEXT NOT NULL,           -- [[metres, lead s, your ms/km, ghost ms/km]]
        trace TEXT NOT NULL             -- [[seconds, metres along, lat, lon]] ~1Hz
      )''');
    await db.execute('CREATE INDEX attempts_route ON attempts(route_id)');
  },
);

@visibleForTesting
Future<void> closeRunsDb() async {
  final db = _db;
  _db = null;
  await (await db)?.close();
}

/// Saves a finished run under its route, adding the route the first time its GPX is raced.
/// A new route with timestamps also gets the GPX's own run as an attempt, from
/// [originalRoute] (the ghost's route at the original pace).
Future<void> saveRun(
  RunSource source,
  List<List<double>> route,
  num? elevationGain,
  Attempt attempt,
  Future<List<List<double>>?> Function() originalRoute,
) async {
  final db = await runsDb();
  final (routeId, isNew) = await db.transaction((txn) async {
    final found = await txn.query(
      'routes',
      columns: ['id'],
      where: 'gpx = ?',
      whereArgs: [source.gpx],
      limit: 1,
    );
    final name = source.name.trim();
    final int id;
    if (found.isNotEmpty) {
      id = found.first['id'] as int;
      if (name.isNotEmpty) {
        await txn.update(
          'routes',
          {'name': name},
          where: 'id = ?',
          whereArgs: [id],
        );
      }
    } else {
      final along = distanceAlong(route);
      id = await txn.insert('routes', {
        'name': name.isNotEmpty ? name : defaultRouteName(source.fileName),
        'gpx': source.gpx,
        'points': jsonEncode([
          for (final p in waypoints(route, along))
            [_round(p[0], 7), _round(p[1], 7)],
        ]),
        'distance_m': along.last,
        'elevation_gain_m': elevationGain,
        'has_timestamps': source.hasTimestamps ? 1 : 0,
        'created_at': DateTime.now().millisecondsSinceEpoch,
      });
    }
    await txn.insert('attempts', _row(attempt, id));
    return (id, found.isEmpty);
  });
  if (!isNew || !source.hasTimestamps) return;
  try {
    final original = await originalRoute();
    if (original == null) return;
    final ranAt = gpxStartTime(source.gpx) ?? DateTime.now();
    await db.insert(
      'attempts',
      _row(originalAttempt(original, ranAt), routeId),
    );
  } catch (e) {
    // shortcut: the route stays without its original run if the server can't be reached;
    // fetch it when the route page opens if that turns out to matter.
    debugPrint('Original run not saved: $e');
  }
}

/// Longest name that can be typed for a route (two lines of its title on a phone).
const maxRouteName = 40;

/// A route's name when none is typed: the GPX file name without `.gpx`.
String defaultRouteName(String fileName) =>
    fileName.replaceFirst(RegExp(r'\.gpx$', caseSensitive: false), '');

/// Renames a saved route; a blank [name] changes nothing.
Future<void> renameRoute(int id, String name) async {
  if (name.trim().isEmpty) return;
  await (await runsDb()).update(
    'routes',
    {'name': name.trim()},
    where: 'id = ?',
    whereArgs: [id],
  );
}

/// All saved routes, newest first.
Future<List<SavedRoute>> savedRoutes() async {
  final rows = await (await runsDb()).rawQuery('''
    SELECT r.id, r.name, r.distance_m, r.elevation_gain_m, MIN(a.time_ms) AS pb
    FROM routes r LEFT JOIN attempts a ON a.route_id = r.id
    GROUP BY r.id
    ORDER BY r.created_at DESC, r.id DESC''');
  return [
    for (final r in rows)
      (
        id: r['id'] as int,
        name: r['name'] as String,
        metres: r['distance_m'] as double,
        elevationGain: r['elevation_gain_m'] as num?,
        pb: switch (r['pb']) {
          final int ms => Duration(milliseconds: ms),
          _ => null,
        },
      ),
  ];
}

/// A route's attempts (without their traces), in no particular order.
Future<List<Attempt>> attemptsOf(int routeId) async {
  final rows = await (await runsDb()).query(
    'attempts',
    columns: [
      'id',
      'ran_at',
      'original',
      'dummy',
      'pace',
      'elevation',
      'time_ms',
      'ghost_ms', //
      'distance_m', 'ghost_overtakes', 'runner_overtakes', 'splits',
    ],
    where: 'route_id = ?',
    whereArgs: [routeId],
  );
  return [
    for (final r in rows)
      Attempt(
        id: r['id'] as int,
        ranAt: DateTime.fromMillisecondsSinceEpoch(r['ran_at'] as int),
        original: r['original'] == 1,
        dummy: r['dummy'] == 1,
        pace: r['pace'] as String,
        elevation: r['elevation'] == 1,
        time: Duration(milliseconds: r['time_ms'] as int),
        ghostTime: Duration(milliseconds: r['ghost_ms'] as int),
        metres: r['distance_m'] as double,
        ghostOvertakes: r['ghost_overtakes'] as int,
        runnerOvertakes: r['runner_overtakes'] as int,
        splits: [
          for (final [num m, num lead, num yours, num ghost]
              in jsonDecode(r['splits'] as String) as List)
            (
              m.toDouble(),
              lead.toDouble(),
              Duration(milliseconds: yours.toInt()),
              Duration(milliseconds: ghost.toInt()),
            ),
        ],
      ),
  ];
}

/// The route's `[lon, lat]` every 5m, for the map.
Future<List<List<double>>> routePoints(int routeId) async {
  final [row] = await (await runsDb()).query(
    'routes',
    columns: ['points'],
    where: 'id = ?',
    whereArgs: [routeId],
  );
  return toPoints(jsonDecode(row['points'] as String) as List);
}

/// The route's GPX file, to race it again.
Future<String> routeGpx(int routeId) async {
  final [row] = await (await runsDb()).query(
    'routes',
    columns: ['gpx'],
    where: 'id = ?',
    whereArgs: [routeId],
  );
  return row['gpx'] as String;
}

/// The PB's (fastest attempt's) (seconds, metres along) about once a second, for the
/// ghost to replay; null if no attempt has a trace.
Future<List<(double, double)>?> pbTrace(int routeId) =>
    _trace('route_id = ?', routeId);

/// One attempt's (seconds, metres along), for the ghost to replay; null without a trace.
Future<List<(double, double)>?> attemptTrace(int attemptId) =>
    _trace('id = ?', attemptId);

/// The fastest matching attempt's trace as (seconds, metres along).
Future<List<(double, double)>?> _trace(String where, int arg) async {
  final rows = await (await runsDb()).query(
    'attempts',
    columns: ['trace'],
    where: "$where AND trace != '[]'",
    whereArgs: [arg],
    orderBy: 'time_ms',
    limit: 1,
  );
  if (rows.isEmpty) return null;
  return [
    for (final [num t, num m, _, _]
        in jsonDecode(rows.first['trace'] as String) as List)
      (t.toDouble(), m.toDouble()),
  ];
}

/// The GPX file's own run: the ghost's [route] at the original pace, as if raced by itself.
Attempt originalAttempt(List<List<double>> route, DateTime ranAt) {
  final along = distanceAlong(route);
  final perSecond = 1000 ~/ tick.inMilliseconds;
  final trace = [
    for (var i = 0; i < route.length; i += perSecond)
      (i * tick.inMilliseconds / 1000, along[i], route[i][1], route[i][0]),
    if ((route.length - 1) % perSecond != 0)
      (
        (route.length - 1) * tick.inMilliseconds / 1000,
        along.last,
        route.last[1],
        route.last[0],
      ),
  ];
  final time = tick * route.length;
  return Attempt(
    ranAt: ranAt,
    time: time,
    ghostTime: time,
    metres: along.last,
    splits: splits([for (final s in trace) (s.$1, s.$2)], along, tick),
    trace: trace,
    original: true,
  );
}

/// When the GPX's run started: the first track/route point's time.
DateTime? gpxStartTime(String gpx) => DateTime.tryParse(
  RegExp(
        r'<(?:trkpt|rtept|wpt)\b[\s\S]*?<time>\s*([^<\s]+)\s*</time>',
      ).firstMatch(gpx)?.group(1) ??
      '',
);

Map<String, Object?> _row(Attempt a, int routeId) => {
  'route_id': routeId,
  'ran_at': a.ranAt.millisecondsSinceEpoch,
  'original': a.original ? 1 : 0,
  'dummy': a.dummy ? 1 : 0,
  'pace': a.pace,
  'elevation': a.elevation ? 1 : 0,
  'time_ms': a.time.inMilliseconds,
  'ghost_ms': a.ghostTime.inMilliseconds,
  'distance_m': a.metres,
  'ghost_overtakes': a.ghostOvertakes,
  'runner_overtakes': a.runnerOvertakes,
  'splits': jsonEncode([
    for (final (m, lead, yours, ghost) in a.splits)
      [
        _round(m, 1),
        _round(lead, 2),
        yours.inMilliseconds,
        ghost.inMilliseconds,
      ],
  ]),
  'trace': jsonEncode([
    for (final (t, m, lat, lon) in a.trace)
      [_round(t, 2), _round(m, 1), _round(lat, 7), _round(lon, 7)],
  ]),
};

/// Rounded to [places] decimals, whole numbers as ints (`0`, not `0.0`), to keep the JSON small.
num _round(double x, int places) {
  final p = pow(10, places);
  final r = (x * p).round() / p;
  return r == r.roundToDouble() ? r.toInt() : r;
}
