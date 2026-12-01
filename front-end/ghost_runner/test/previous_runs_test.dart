import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_runner/previous_runs.dart';
import 'package:ghost_runner/run_page.dart';
import 'package:ghost_runner/runs_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfiNoIsolate;
    runsDbPath = inMemoryDatabasePath;
  });
  tearDown(closeRunsDb);

  // ~500m north, a 50s ghost.
  final route = [
    for (var i = 0; i < 1000; i++) [0.0, i * 0.0000045],
  ];
  RunSource source(String name, {String pace = '05:30'}) => RunSource(
    fileName: '$name.gpx',
    gpx: '<gpx>$name</gpx>',
    hasTimestamps: false,
    pace: pace,
    elevation: false,
  );
  Attempt attempt(int seconds, DateTime ranAt, {bool dummy = false}) => Attempt(
    ranAt: ranAt,
    time: Duration(seconds: seconds),
    ghostTime: const Duration(seconds: 50),
    metres: 499.5,
    splits: const [],
    dummy: dummy,
    pace: '05:30',
  );

  /// Lets the database's futures finish outside the test's fake clock, then rebuilds.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  Future<void> open(WidgetTester tester) async {
    // Opened on the real clock: the database's own futures never finish on the test's fake one.
    await tester.runAsync(runsDb);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PreviousRunsPage()));
    await settle(tester);
  }

  testWidgets('no routes yet', (tester) async {
    await open(tester);
    expect(find.textContaining('No saved routes yet'), findsOneWidget);
  });

  testWidgets('routes newest first with distance and PB, searchable', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await saveRun(
        source('Park loop'),
        route,
        null,
        attempt(60, DateTime(2026)),
        () async => null,
      );
      await saveRun(
        source('Park loop'),
        route,
        null,
        attempt(45, DateTime(2026)),
        () async => null,
      );
      await saveRun(
        source('Hill'),
        route,
        null,
        attempt(70, DateTime(2026)),
        () async => null,
      );
    });
    await open(tester);

    final names = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((t) => (t.title as Text).data);
    expect(names, ['Hill', 'Park loop']);
    expect(find.text('00:45'), findsOneWidget); // Park loop's PB
    expect(find.text('01:10'), findsOneWidget);
    expect(find.text('0.50 km'), findsNWidgets(2));

    await tester.enterText(find.byType(TextField), 'PARK');
    await tester.pump();
    expect(find.text('Hill'), findsNothing);
    expect(find.text('Park loop'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'river');
    await tester.pump();
    expect(find.text('No routes match "river"'), findsOneWidget);
  });

  testWidgets(
    'a route lists its attempts by time or date, each opening its results',
    (tester) async {
      await tester.runAsync(() async {
        for (final (s, day) in [(60, 1), (45, 2), (55, 3)]) {
          await saveRun(
            source('Park loop'),
            route,
            12,
            attempt(s, DateTime(2026, 5, day), dummy: s == 55),
            () async => null,
          );
        }
      });
      await open(tester);
      await tester.tap(find.text('Park loop'));
      await tester.pump(const Duration(seconds: 1));
      await settle(tester);

      expect(find.text('0.50 km · 12 m climb'), findsOneWidget);
      List<String?> times() => tester
          .widgetList<ListTile>(
            // Not the routes list, still underneath.
            find.descendant(
              of: find.byType(RoutePage),
              matching: find.byType(ListTile),
            ),
          )
          .map((t) => (t.title as Text).data)
          .toList();
      expect(times(), ['00:45', '00:55', '01:00']); // fastest first
      expect(find.textContaining('Dummy'), findsOneWidget);

      await tester.tap(find.text('Date'));
      await tester.pump();
      expect(times(), ['00:55', '00:45', '01:00']); // newest first

      await tester.tap(
        find.descendant(
          of: find.byType(RoutePage),
          matching: find.text('00:45'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(ResultsPage), findsOneWidget);
      expect(find.text('You beat the ghost by 00:05'), findsOneWidget);
      expect(find.text('2 May 2026'), findsOneWidget);
      // Preview route: its map is tested in run_page_test (with real async here, the
      // map's tile cache would need the path_provider plugin).
    },
  );
}
