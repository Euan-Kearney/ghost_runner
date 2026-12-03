import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ghost_runner/main.dart';
import 'package:ghost_runner/previous_runs.dart';
import 'package:ghost_runner/runs_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    runsDbPath = inMemoryDatabasePath;
  });
  tearDown(closeRunsDb);

  final route = [
    for (var i = 0; i < 100; i++) [0.0, i * 0.0000045],
  ];

  /// Saves "Park loop" (or [name]) with one 40s (or [seconds]) attempt.
  Future<void> saveParkLoop(
    WidgetTester tester, {
    String name = '',
    int seconds = 40,
  }) => tester.runAsync(
    () => saveRun(
      RunSource(
        fileName: 'Park loop.gpx',
        name: name,
        gpx: '<gpx/>',
        hasTimestamps: false,
        pace: '05:30',
        elevation: false,
      ),
      route,
      null,
      Attempt(
        ranAt: DateTime(2026),
        time: Duration(seconds: seconds),
        ghostTime: const Duration(seconds: 50),
        metres: 44,
        splits: const [],
        trace: const [(0, 0, 0, 0), (40, 44, 0, 0)],
      ),
      () async => null,
    ),
  );

  /// Pumps while real database I/O runs outside the fake clock (spinners never settle).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 400));
    }
  }

  testWidgets('a route renamed on its page is renamed in the list', (
    tester,
  ) async {
    await saveParkLoop(tester);
    await tester.pumpWidget(const MaterialApp(home: PreviousRunsPage()));
    await settle(tester);
    await tester.tap(find.text('Park loop'));
    await settle(tester);
    await tester.tap(find.byTooltip('Rename'));
    await settle(tester);
    expect(find.text('Rename route'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'x' * 60);
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).last)
          .controller
          .text,
      'x' * maxRouteName,
    );
    await tester.enterText(find.byType(TextField).last, 'Sunday 5k');
    await tester.tap(find.text('Save'));
    await settle(tester);
    expect(find.text('Sunday 5k'), findsOneWidget);

    await tester.pageBack();
    await settle(tester);
    expect(find.text('Sunday 5k'), findsOneWidget);
    expect(find.text('Park loop'), findsNothing);
  });

  testWidgets('a run saved while racing shows on the route page back', (
    tester,
  ) async {
    await saveParkLoop(tester);
    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MaterialApp(home: PreviousRunsPage()));
        await settle(tester);
        await tester.tap(find.text('Park loop'));
        await settle(tester);
        await tester.tap(find.text('Race the ghost'));
        await settle(tester);
        // The race, saved by its results page.
        await saveParkLoop(tester, seconds: 35);
        await tester.pageBack();
        await settle(tester);
        expect(find.text('00:35'), findsOneWidget);
      },
      () => MockClient(
        (_) async => http.Response(
          jsonEncode({
            'route': route,
            'step': 1,
            'ticks': route.length,
            'noTimestamps': false,
          }),
          200,
        ),
      ),
    );
  });

  testWidgets('a long-named route page fits a landscape phone and scrolls', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(915, 412);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await saveParkLoop(
      tester,
      name:
          'Ridiculously long route name that goes on and on along the river and back again',
    );
    await tester.pumpWidget(const MaterialApp(home: PreviousRunsPage()));
    await settle(tester);
    await tester.tap(find.textContaining('Ridiculously'));
    await settle(tester);
    expect(tester.takeException(), isNull);
    // Names saved before the length cap still fit: two lines at most.
    expect(
      tester.widget<Text>(find.textContaining('Ridiculously')).maxLines,
      2,
    );
    // The long name fills the list; the attempt is a scroll away.
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('00:40').hitTestable(), findsOneWidget);
    expect(find.text('Race the ghost').hitTestable(), findsOneWidget);
    expect(find.text('Preview route').hitTestable(), findsOneWidget);
  });

  testWidgets('Race the ghost: no upload or name, and Race PB locks the pace', (
    tester,
  ) async {
    await saveParkLoop(tester);
    final pace = find.widgetWithText(TextField, 'Ghost pace (min/km)');
    await http.runWithClient(
      () async {
        await tester.pumpWidget(const MaterialApp(home: PreviousRunsPage()));
        await settle(tester);
        await tester.tap(find.text('Park loop'));
        await settle(tester);
        await tester.tap(find.text('Race the ghost'));
        await settle(tester);

        expect(find.text('GPX'), findsNothing);
        expect(find.text('Run name (optional)'), findsNothing);
        expect(find.text('Ghost runs your PB, 00:40'), findsOneWidget);

        await tester.enterText(pace, '05:30');
        await settle(tester);
        await tester.tap(find.text('Race PB'));
        await settle(tester);
        final field = tester.widget<TextField>(pace);
        expect(field.enabled, isFalse);
        expect(field.controller!.text, isEmpty);
        expect(find.text('Racing your PB'), findsOneWidget);
      },
      () => MockClient(
        (_) async => http.Response(
          jsonEncode({
            'route': route,
            'step': 1,
            'ticks': route.length,
            'noTimestamps': false,
          }),
          200,
        ),
      ),
    );
  });

  testWidgets(
    'Race from an attempt: the ghost copies it, only the toggles left',
    (tester) async {
      await saveParkLoop(tester);
      await http.runWithClient(
        () async {
          await tester.pumpWidget(const MaterialApp(home: PreviousRunsPage()));
          await settle(tester);
          await tester.tap(find.text('Park loop'));
          await settle(tester);
          await tester.tap(find.text('00:40'));
          await settle(tester);
          await tester.tap(find.text('Race'));
          await settle(tester);

          expect(find.text('Ghost copies your 00:40 run'), findsOneWidget);
          expect(find.text('GPX'), findsNothing);
          expect(find.text('Run name (optional)'), findsNothing);
          expect(find.text('Race PB'), findsNothing);
          expect(find.text('Ghost pace (min/km)'), findsNothing);
          for (final s in [
            'Dummy run',
            'Walk to start from current location',
          ]) {
            expect(find.text(s), findsOneWidget);
          }
          // It needs a pace, and a copied run has none.
          expect(find.text('Adjust for elevation'), findsNothing);
          expect(
            tester.widget<NeonButton>(find.byType(NeonButton)).onPressed,
            isNotNull,
          );
        },
        () => MockClient(
          (_) async => http.Response(
            jsonEncode({
              'route': route,
              'step': 1,
              'ticks': route.length,
              'noTimestamps': false,
            }),
            200,
          ),
        ),
      );
    },
  );
}
