import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_runner/run_page.dart';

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

    expect(find.text('ROUTE PREVIEW'), findsOneWidget);
    expect(find.text('0.10 km'), findsOneWidget);
    expect(find.text('12 m'), findsOneWidget);
    expect(find.text('00:10'), findsOneWidget); // ghost time
    expect(find.textContaining('/km'), findsOneWidget);
    expect(find.text('👻'), findsNothing); // not on the map until the run
    expect(tester.takeException(), isNull);

    // SoLoud isn't initialised in tests, so the page lands on its error state.
    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('ROUTE PREVIEW'), findsNothing);
    expect(find.text('👻'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview shows -- for elevation gain without elevation', (
    tester,
  ) async {
    await pumpPhone(tester, RunPage(route: route, dummy: true));
    expect(find.text('--'), findsOneWidget);
  });

  testWidgets('Retry skips the preview', (tester) async {
    await pumpPhone(tester, RunPage(route: route, dummy: true, preview: false));
    expect(find.text('ROUTE PREVIEW'), findsNothing);
    expect(find.text('Done'), findsOneWidget);
  });
}
