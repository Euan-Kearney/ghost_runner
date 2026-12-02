import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_runner/main.dart';
import 'package:ghost_runner/run_math.dart';
import 'package:ghost_runner/run_page.dart';
import 'package:ghost_runner/runs_db.dart';

void main() {
  // ~100m north, 200 ticks (10s).
  final route = [
    for (var i = 0; i < 200; i++) [0.0, i * 0.0000045],
  ];

  Future<void> pumpPhone(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(390, 844); // iPhone-sized
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(home: page));
    await tester.pump();
  }

  testWidgets('previews the route, then Next heads to the start', (
    tester,
  ) async {
    await pumpPhone(
      tester,
      RunPage(route: route, dummy: true, elevationGain: 12),
    );

    expect(find.text('Route preview'), findsOneWidget);
    expect(find.text('0.10 km'), findsOneWidget);
    expect(find.text('12 m'), findsOneWidget);
    expect(find.text('00:10'), findsOneWidget); // ghost time
    expect(find.textContaining('/km'), findsOneWidget);
    expect(find.text('👻'), findsNothing); // not on the map until the run
    expect(tester.takeException(), isNull);

    // SoLoud isn't initialised in tests, so the page lands on its error state.
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Route preview'), findsNothing);
    expect(find.text('👻'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed start is red, explains itself and can be retried', (
    tester,
  ) async {
    await pumpPhone(tester, RunPage(route: route, dummy: true));
    await tester.tap(find.text('Next'));
    await tester.pump(); // SoLoud isn't initialised in tests: an error
    final red = Theme.of(tester.element(find.text('!'))).colorScheme.error;
    expect(tester.widget<Text>(find.text('!')).style?.color, red);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    expect(find.text('!'), findsOneWidget); // still no sound in tests
    expect(tester.takeException(), isNull);
  });

  testWidgets('the 🏁 and 🏆 stand above their point, clear of the runners', (
    tester,
  ) async {
    await pumpPhone(tester, RunPage(route: route, dummy: true));
    final markers = tester
        .widget<MarkerLayer>(find.byType(MarkerLayer))
        .markers;
    expect(markers, hasLength(2)); // just the flags before the run
    for (final m in markers) {
      expect(m.alignment, Alignment.topCenter);
    }
  });

  testWidgets('a screen reader hears one map, not a button of emoji', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpPhone(tester, RunPage(route: route, dummy: true));
    expect(find.bySemanticsLabel('Map of the route'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('🏁|🏆')), findsNothing);
    semantics.dispose();
  });

  testWidgets('on a wide screen the panel and buttons stay phone-width', (
    tester,
  ) async {
    await pumpPhone(tester, RunPage(route: route, dummy: true));
    tester.view.physicalSize = const Size(1440, 900);
    await tester.pump();
    expect(
      tester
          .getSize(
            find
                .ancestor(
                  of: find.text('Route preview'),
                  matching: find.byType(Container),
                )
                .first,
          )
          .width,
      lessThanOrEqualTo(520),
    );
  });

  testWidgets('preview shows -- for elevation gain without elevation', (
    tester,
  ) async {
    await pumpPhone(tester, RunPage(route: route, dummy: true));
    expect(find.text('--'), findsOneWidget);
  });

  group('ResultsPage', () {
    // ~500m, a 50s ghost; splits at 0.2km, 0.4km and the finish.
    final long = [
      for (var i = 0; i < 1000; i++) [0.0, i * 0.0000045],
    ];
    final along = distanceAlong(long);
    // A runner at constant speed, sampled once a second, finishing in [time].
    Attempt attempt(Duration time) => Attempt(
      ranAt: DateTime(2026, 3, 4),
      time: time,
      ghostTime: tick * long.length,
      metres: along.last,
      splits: splits(
        [
          for (var t = 0; t <= time.inSeconds; t++)
            (t.toDouble(), 499.88 * t / time.inSeconds),
        ],
        along,
        tick,
      ),
      ghostOvertakes: 1,
      runnerOvertakes: 2,
    );
    Widget results(Duration time) => ResultsPage(
      key: ValueKey(time), // a fresh page each pump, not the last one's state
      run: RunPage(route: long, dummy: true),
      attempt: attempt(time),
    );
    Color? colorOf(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text)).style?.color;

    testWidgets('shows the margin, paces, distance and overtakes', (
      tester,
    ) async {
      await pumpPhone(tester, results(const Duration(seconds: 40)));
      final red = Theme.of(
        tester.element(find.byType(ResultsPage)),
      ).colorScheme.error;

      expect(find.text('🏆'), findsOneWidget);
      expect(find.text('You beat the ghost by 00:10'), findsOneWidget);
      expect(find.text('0.50 km'), findsOneWidget);
      expect(find.text('2 / 1'), findsOneWidget);
      expect(colorOf(tester, '00:40'), neon); // your time
      expect(colorOf(tester, '01:20 /km'), neon); // your pace
      expect(colorOf(tester, '2 / 1'), neon);
      expect(tester.takeException(), isNull);

      await pumpPhone(tester, results(const Duration(seconds: 60)));
      expect(find.text('The ghost won by 00:10'), findsOneWidget);
      expect(colorOf(tester, '01:00'), red);
      expect(find.text('🏆'), findsNothing);
    });

    testWidgets('the margin is rounded like the splits\' lead', (tester) async {
      await pumpPhone(tester, results(const Duration(milliseconds: 63900)));
      expect(find.text('The ghost won by 00:14'), findsOneWidget); // 13.9s
    });

    // The pace chart's bars, top to bottom: (colour, width as a fraction of the fastest).
    List<(Color?, double)> bars(WidgetTester tester) => [
      for (final f in tester.widgetList<FractionallySizedBox>(
        find.byType(FractionallySizedBox),
      ))
        (
          ((f.child! as Container).decoration! as BoxDecoration).color,
          f.widthFactor!,
        ),
    ];

    testWidgets('splits: a lead table, or a chart of both paces', (
      tester,
    ) async {
      await pumpPhone(tester, results(const Duration(seconds: 40)));
      expect(find.text('Lead (s)'), findsOneWidget);
      for (final (split, lead) in [
        ('0.2 km', '+4'),
        ('0.4 km', '+8'),
        ('Finish', '+10'),
      ]) {
        expect(
          find.descendant(of: find.byType(Table), matching: find.text(split)),
          findsOneWidget,
        );
        expect(colorOf(tester, lead), neon);
      }

      expect(bars(tester), isEmpty);

      await tester.tap(find.text('Pace'));
      await tester.pump();
      final red = Theme.of(
        tester.element(find.byType(ResultsPage)),
      ).colorScheme.error;
      expect(find.byType(Table), findsNothing);
      expect(find.text('Pace per 200m'), findsOneWidget);
      expect(find.text('You'), findsOneWidget); // the legend
      expect(find.text('Ghost'), findsOneWidget);
      expect(find.text('0.2 km'), findsOneWidget);
      expect(find.text('0.4 km'), findsOneWidget);
      expect(
        find.text('Finish'),
        findsNWidgets(2),
      ); // the last split, and the button
      // You: 80s/km each split (full width), faster than the ghost's ~100s/km.
      expect(find.text('01:20'), findsNWidgets(3));
      expect(find.text('01:40'), findsWidgets);
      var shown = bars(tester);
      expect(shown.map((b) => b.$1), [neon, red, neon, red, neon, red]);
      for (final (i, (_, width)) in shown.indexed) {
        expect(width, closeTo(i.isEven ? 1 : 0.8, 0.02));
      }
      expect(tester.takeException(), isNull);

      await pumpPhone(tester, results(const Duration(seconds: 60)));
      for (final lead in ['-4', '-8', '-10']) {
        expect(colorOf(tester, lead), red);
      }
      await tester.tap(find.text('Pace'));
      await tester.pump();
      // You: 120s/km, slower than the ghost, so the ghost's bars are the full ones.
      expect(find.text('02:00'), findsNWidgets(3));
      shown = bars(tester);
      for (final (i, (_, width)) in shown.indexed) {
        expect(width, closeTo(i.isEven ? 0.83 : 1, 0.02));
      }
    });

    testWidgets('the splits scroll under the buttons, to the bottom', (
      tester,
    ) async {
      await pumpPhone(tester, results(const Duration(seconds: 40)));
      final list = tester.getRect(find.byType(ListView));
      final finish = tester.getRect(find.widgetWithText(NeonButton, 'Finish'));
      expect(
        list.bottom,
        844,
      ); // the whole screen, not stopping above the buttons
      expect(finish.bottom, lessThan(list.bottom));
      // Room to scroll the last split up clear of the buttons.
      final padding = tester.widget<ListView>(find.byType(ListView)).padding;
      expect(
        padding?.resolve(TextDirection.ltr).bottom,
        greaterThanOrEqualTo(list.bottom - finish.top),
      );
    });

    testWidgets('on a wide screen the results stay phone-width', (
      tester,
    ) async {
      await pumpPhone(tester, results(const Duration(seconds: 40)));
      tester.view.physicalSize = const Size(1440, 900);
      await tester.pump();
      expect(tester.getSize(find.byType(Table)).width, lessThanOrEqualTo(520));
    });

    testWidgets('Finish goes home, past the upload page', (tester) async {
      await pumpPhone(tester, const Text('Home'));
      tester.state<NavigatorState>(find.byType(Navigator))
        ..push(MaterialPageRoute(builder: (_) => const Text('Upload')))
        ..push(
          MaterialPageRoute(
            builder: (_) => results(const Duration(seconds: 40)),
          ),
        );
      await tester.pumpAndSettle();

      expect(find.widgetWithText(NeonButton, 'Retry'), findsNothing);
      await tester.tap(find.widgetWithText(NeonButton, 'Finish'));
      await tester.pumpAndSettle();
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Upload'), findsNothing);
    });

    testWidgets('a saved attempt shows its date and only Back', (tester) async {
      await pumpPhone(
        tester,
        ResultsPage(attempt: attempt(const Duration(seconds: 40))),
      );
      expect(find.text('You beat the ghost by 00:10'), findsOneWidget);
      expect(find.text('4 Mar 2026'), findsOneWidget);
      expect(find.text('Back'), findsOneWidget);
    });

    testWidgets('the original run: time, pace, distance and a split chart', (
      tester,
    ) async {
      await pumpPhone(
        tester,
        ResultsPage(attempt: originalAttempt(long, DateTime(2026, 3, 4))),
      );
      expect(find.text('Original run'), findsOneWidget);
      expect(find.text('4 Mar 2026'), findsOneWidget);
      expect(find.text('00:50'), findsOneWidget); // time
      expect(find.text('0.50 km'), findsOneWidget);
      expect(find.text('Pace per 200m'), findsOneWidget);
      for (final split in ['0.2 km', '0.4 km', 'Finish']) {
        expect(find.text(split), findsOneWidget);
      }
      // No ghost to race: no margin, overtakes or gap table.
      expect(find.textContaining('ghost'), findsNothing);
      expect(find.byType(Table), findsNothing);
      expect(find.text('Back'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('a saved route previews without a ghost or Next', (tester) async {
    await pumpPhone(
      tester,
      RunPage(route: route, dummy: true, elevationGain: 5, previewOnly: true),
    );
    expect(find.text('Route preview'), findsOneWidget);
    expect(find.text('5 m'), findsOneWidget);
    expect(find.text('Ghost time'), findsNothing);
    expect(find.text('Next'), findsNothing);
    expect(find.text('Back'), findsOneWidget);
  });

  testWidgets('a saved route previews its full distance, not its waypoints\'', (
    tester,
  ) async {
    // The saved waypoints (~0.1 km here) stop at the last whole 5m; the saved
    // distance is the route's own.
    await pumpPhone(
      tester,
      RunPage(
        route: waypoints(route, distanceAlong(route)),
        dummy: true,
        previewOnly: true,
        metres: 1234,
      ),
    );
    expect(find.text('1.23 km'), findsOneWidget);
  });

  testWidgets('while it loads, the run page says so and Stop works', (
    tester,
  ) async {
    // Location permission never answers: the page stays loading.
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter.baseflow.com/geolocator'),
      (_) => Completer<Object?>().future,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/geolocator'),
        null,
      ),
    );
    await pumpPhone(tester, RunPage(route: route, dummy: false));
    await tester.tap(find.text('Next'));
    await tester.pump();

    expect(find.text('Loading…'), findsOneWidget);
    expect(find.text('Waiting for GPS…'), findsNothing);
    await tester.tap(find.text('Stop'));
    await tester.pump();
    await tester.tap(find.text('Stop').last); // the dialog's
    await tester.pump();
    expect(find.text('Run stopped, not saved'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
  });
}
