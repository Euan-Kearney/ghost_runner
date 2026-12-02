import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_runner/run_math.dart';
import 'package:ghost_runner/runs_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    runsDbPath = inMemoryDatabasePath;
  });
  tearDown(closeRunsDb);

  // ~500m north, 1000 ticks (a 50s ghost).
  final route = [
    for (var i = 0; i < 1000; i++) [0.0, i * 0.0000045],
  ];
  const gpx =
      '<gpx><metadata><time>2025-01-01T00:00:00Z</time></metadata><trk><trkseg>'
      '<trkpt lat="0" lon="0"><time>2026-03-04T07:08:09Z</time></trkpt></trkseg></trk></gpx>';
  RunSource source({bool timestamps = true, String pace = '05:30'}) =>
      RunSource(
        fileName: 'Park loop.gpx',
        gpx: gpx,
        hasTimestamps: timestamps,
        pace: pace,
        elevation: false,
      );
  Attempt attempt(int seconds) => Attempt(
    ranAt: DateTime(2026, 5, 1, 9),
    time: Duration(seconds: seconds),
    ghostTime: const Duration(seconds: 50),
    metres: 499.5,
    splits: [
      (200, 4.5, const Duration(seconds: 80), const Duration(seconds: 100)),
    ],
    trace: [(0, 0, 0, 0), (1, 10, 0.0001, 0)],
    pace: '05:30',
    runnerOvertakes: 2,
    ghostOvertakes: 1,
  );

  test('a run saves its route and the attempt', () async {
    await saveRun(source(timestamps: false), route, 12, attempt(40), () async {
      fail("no timestamps: the original isn't fetched");
    });

    final [saved] = await savedRoutes();
    expect(saved.name, 'Park loop');
    expect(saved.metres, closeTo(499.5, 1));
    expect(saved.elevationGain, 12);
    expect(saved.pb, const Duration(seconds: 40));
    final points = await routePoints(saved.id);
    expect(points.first, [0, 0]);
    expect(points.length, greaterThan(90)); // a point every 5m

    final [a] = await attemptsOf(saved.id);
    expect(a.time, const Duration(seconds: 40));
    expect(a.ghostTime, const Duration(seconds: 50));
    expect(a.original, isFalse);
    expect(a.pace, '05:30');
    expect((a.runnerOvertakes, a.ghostOvertakes), (2, 1));
    expect(a.splits, [
      (200.0, 4.5, const Duration(seconds: 80), const Duration(seconds: 100)),
    ]);
    expect(a.ranAt, DateTime(2026, 5, 1, 9));

    final db = await runsDb();
    final [row] = await db.query('attempts', columns: ['trace']);
    expect(row['trace'], '[[0,0,0,0],[1,10,0.0001,0]]');
    final [routeRow] = await db.query('routes', columns: ['gpx']);
    expect(routeRow['gpx'], gpx);
  });

  test('the same GPX again adds an attempt to the same route', () async {
    await saveRun(
      source(timestamps: false),
      route,
      null,
      attempt(60),
      () async => null,
    );
    await saveRun(
      source(timestamps: false),
      route,
      null,
      attempt(45),
      () async => null,
    );

    final [saved] = await savedRoutes();
    expect(saved.elevationGain, isNull);
    expect(saved.pb, const Duration(seconds: 45));
    expect(await attemptsOf(saved.id), hasLength(2));
  });

  test('a GPX with timestamps also saves its own run, once', () async {
    var fetched = 0;
    Future<List<List<double>>?> original() async {
      fetched++;
      return route;
    }

    await saveRun(source(), route, null, attempt(60), original);
    await saveRun(source(), route, null, attempt(61), original);

    expect(fetched, 1);
    final [saved] = await savedRoutes();
    final attempts = await attemptsOf(saved.id);
    expect(attempts, hasLength(3));
    final o = attempts.singleWhere((a) => a.original);
    expect(o.time, const Duration(seconds: 50));
    expect(
      o.ranAt.isAtSameMomentAs(DateTime.utc(2026, 3, 4, 7, 8, 9)),
      isTrue,
    ); // the first point's time
    expect(o.splits.map((s) => s.$1), [200, 400, closeTo(499.5, 1)]);
    expect(saved.pb, const Duration(seconds: 50));
  });

  test('a server error loses only the original, not the run', () async {
    await saveRun(
      source(),
      route,
      null,
      attempt(60),
      () async => throw 'offline',
    );
    final [saved] = await savedRoutes();
    expect(await attemptsOf(saved.id), hasLength(1));
  });

  test('routes list newest first', () async {
    await saveRun(
      source(timestamps: false),
      route,
      null,
      attempt(60),
      () async => null,
    );
    await saveRun(
      RunSource(
        fileName: 'Hill.GPX',
        gpx: '<gpx>other</gpx>',
        hasTimestamps: false,
        pace: '06:00',
        elevation: true,
      ),
      route,
      null,
      attempt(70),
      () async => null,
    );
    expect((await savedRoutes()).map((r) => r.name), ['Hill', 'Park loop']);
  });

  test(
    'originalAttempt: the GPX run at its own pace, sampled once a second',
    () {
      final o = originalAttempt(route, DateTime(2026));
      expect(o.original, isTrue);
      expect(o.time, tick * route.length);
      expect(o.ghostTime, o.time);
      expect(o.trace.length, 51); // 0s to 49s, then the finish
      expect(o.trace.last.$1, closeTo(49.95, 1e-9));
      for (final (_, lead, yours, ghost) in o.splits) {
        expect(lead, closeTo(0, 0.1)); // sampled at 1Hz, the ghost by the tick
        expect((yours - ghost).inMilliseconds.abs(), lessThan(1000));
      }
    },
  );

  test('gpxStartTime reads the first point, not the metadata', () {
    expect(gpxStartTime(gpx), DateTime.utc(2026, 3, 4, 7, 8, 9));
    expect(gpxStartTime('<gpx><trk/></gpx>'), isNull);
  });

  test(
    'a name given at upload names the route, blank keeps the file name',
    () async {
      RunSource named(String name) => RunSource(
        fileName: 'Park loop.gpx',
        name: name,
        gpx: gpx,
        hasTimestamps: false,
        pace: '05:30',
        elevation: false,
      );
      await saveRun(named('  '), route, null, attempt(40), () async => null);
      expect((await savedRoutes()).single.name, 'Park loop');
      // Racing the same GPX again under a new name renames the route.
      await saveRun(
        named(' Sunday 5k '),
        route,
        null,
        attempt(41),
        () async => null,
      );
      expect((await savedRoutes()).single.name, 'Sunday 5k');
      await saveRun(named(''), route, null, attempt(42), () async => null);
      expect((await savedRoutes()).single.name, 'Sunday 5k');
    },
  );

  test('a saved route gives its GPX and its PB trace for a race', () async {
    await saveRun(
      source(timestamps: false),
      route,
      null,
      attempt(60),
      () async => null,
    );
    final id = (await savedRoutes()).single.id;
    expect(await routeGpx(id), gpx);
    final fastest = Attempt(
      ranAt: DateTime(2026),
      time: const Duration(seconds: 40),
      ghostTime: const Duration(seconds: 50),
      metres: 499.5,
      splits: const [],
      trace: const [(0, 0, 0, 0), (20, 250, 0, 0), (40, 499.5, 0, 0)],
    );
    await saveRun(source(), route, null, fastest, () async => null);
    expect(await pbTrace(id), [(0, 0), (20, 250), (40, 499.5)]);
    final slower = (await attemptsOf(
      id,
    )).firstWhere((a) => a.time.inSeconds == 60);
    expect(await attemptTrace(slower.id!), [(0, 0), (1, 10)]);
  });

  test('no PB trace without attempts that have one', () async {
    await saveRun(
      source(timestamps: false),
      route,
      null,
      Attempt(
        ranAt: DateTime(2026),
        time: const Duration(seconds: 40),
        ghostTime: const Duration(seconds: 50),
        metres: 499.5,
        splits: const [],
      ),
      () async => null,
    );
    expect(await pbTrace((await savedRoutes()).single.id), isNull);
  });

  test('renameRoute renames, ignoring blank names', () async {
    await saveRun(
      source(timestamps: false),
      route,
      null,
      attempt(40),
      () async => null,
    );
    final id = (await savedRoutes()).single.id;
    await renameRoute(id, ' River path ');
    expect((await savedRoutes()).single.name, 'River path');
    await renameRoute(id, '   ');
    expect((await savedRoutes()).single.name, 'River path');
  });
}
