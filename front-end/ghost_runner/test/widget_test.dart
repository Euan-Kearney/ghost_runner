import 'dart:convert';

import 'package:file_picker/file_picker.dart';
// ignore: implementation_imports
import 'package:file_picker/src/platform/file_picker_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:ghost_runner/main.dart';
import 'package:ghost_runner/run_page.dart';
import 'package:ghost_runner/runs_db.dart';

/// Picks a dummy GPX file without a dialog, remembering the filter it was asked for.
class _FakePicker extends FilePickerPlatform {
  FileType? type;
  List<String>? allowedExtensions;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    bool cancelUploadOnWindowBlur = true,
  }) async {
    this.type = type;
    this.allowedExtensions = allowedExtensions;
    return FilePickerResult([
      PlatformFile(name: 'run.gpx', size: 5, bytes: utf8.encode('<gpx/>')),
    ]);
  }
}

/// Opens the app and goes to the upload page.
Future<void> openUpload(WidgetTester tester) async {
  await tester.pumpWidget(const MyApp());
  await tester.tap(find.text('Upload run'));
  await tester.pumpAndSettle();
}

/// Opens the upload page and picks a GPX, the fake server answering every upload with [response].
Future<void> pickGpx(
  WidgetTester tester,
  Map<String, Object?> response,
  Future<void> Function() then, {
  int status = 200,
}) => http.runWithClient(() async {
  FilePickerPlatform.instance = _FakePicker();
  await openUpload(tester);
  await tester.tap(find.text('GPX'));
  await tester.pumpAndSettle();
  await then();
}, () => MockClient((_) async => http.Response(jsonEncode(response), status)));

SwitchListTile elevationToggle(WidgetTester tester) =>
    tester.widget(find.widgetWithText(SwitchListTile, 'Adjust for elevation'));

void main() {
  testWidgets('home offers Upload run and Previous runs', (tester) async {
    await tester.pumpWidget(const MyApp());
    expect(find.text('Upload run'), findsOneWidget);
    expect(find.text('Previous runs'), findsOneWidget);
    expect(find.text('GPX'), findsNothing);

    await tester.tap(find.text('Upload run'));
    await tester.pumpAndSettle();
    expect(find.text('GPX'), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Upload run'), findsOneWidget);
  });

  testWidgets('elevation is locked off when the GPX has none', (tester) async {
    await pickGpx(
      tester,
      {
        'route': [
          [0, 0],
          [0, 0.001],
        ],
        'step': 1,
        'ticks': 2,
        'noElevation': true,
      },
      () async {
        await tester.enterText(
          find.widgetWithText(TextField, 'Ghost pace (min/km)'),
          '5:30',
        );
        await tester.pumpAndSettle();

        expect(elevationToggle(tester).onChanged, isNull);
        expect(elevationToggle(tester).value, isFalse);
        expect(find.text('Elevation unavailable'), findsOneWidget);
      },
    );
  });

  testWidgets('a GPX without timestamps needs a pace to start', (tester) async {
    const error = 'Enter a pace: this GPX has no timestamps';
    await pickGpx(tester, {'route': null, 'noTimestamps': true}, () async {
      expect(find.text(error), findsNothing);
      expect(
        find.text('GPX file has no timestamps, so enter a pace instead'),
        findsOneWidget,
      );

      await tester.ensureVisible(find.text('Start'));
      await tester.tap(find.text('Start'));
      await tester.pumpAndSettle();
      expect(find.text(error), findsOneWidget);
      expect(find.byType(RunPage), findsNothing);

      await tester.enterText(
        find.widgetWithText(TextField, 'Ghost pace (min/km)'),
        '5:30',
      );
      await tester.pumpAndSettle();
      expect(find.text(error), findsNothing);
    });
  });

  testWidgets('Start stays disabled after an invalid GPX', (tester) async {
    await pickGpx(tester, {'error': 'Not a valid GPX file'}, () async {
      expect(find.text('Not a valid GPX file'), findsOneWidget);
      expect(find.text('Upload a GPX file to race its ghost'), findsNothing);
      final go = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Start'),
      );
      expect(go.onPressed, isNull);
    }, status: 400);
  });

  testWidgets('a double activation of Start opens one run, not two', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final route = [
      for (var i = 0; i < 200; i++) [0.0, i * 0.0000045],
    ];
    await pickGpx(
      tester,
      {'route': route, 'step': 1, 'ticks': route.length},
      () async {
        final start = find.semantics.byLabel('Start');
        await tester.ensureVisible(find.text('Start'));
        await tester.pump();
        // Screen readers (and clicks on Flutter web's semantics nodes) send tap actions,
        // which the Navigator's pointer absorbing doesn't stop.
        tester.semantics.tap(start);
        tester.semantics.tap(start);
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        expect(find.byType(RunPage, skipOffstage: false), findsOneWidget);
      },
    );
    semantics.dispose();
  });

  testWidgets('Start is disabled until a route is chosen', (tester) async {
    await openUpload(tester);

    expect(find.text('Ghost Runner'), findsOneWidget);
    final go = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Start'),
    );
    expect(go.onPressed, isNull);
  });

  testWidgets('no overflow in a small desktop window', (tester) async {
    tester.view.physicalSize = const Size(537, 415);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const MyApp());
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Upload run'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows an invalid pace error on blur, not while typing', (
    tester,
  ) async {
    await openUpload(tester);

    await tester.enterText(
      find.widgetWithText(TextField, 'Ghost pace (min/km)'),
      '5:3',
    );
    await tester.pump();
    expect(find.textContaining('mm:ss'), findsNothing);

    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(find.textContaining('mm:ss'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Ghost pace (min/km)'),
      '5:30',
    );
    await tester.pump();
    expect(find.textContaining('mm:ss'), findsNothing);
  });

  testWidgets('on a phone, Start is on screen without scrolling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pickGpx(
      tester,
      {
        'route': [
          [0, 0],
          [0, 0.001],
        ],
        'step': 1,
        'ticks': 2,
      },
      () async {
        expect(
          tester.getRect(find.text('Start')).bottom,
          lessThanOrEqualTo(915),
        );
      },
    );
  });

  testWidgets('a run name is capped at $maxRouteName characters', (
    tester,
  ) async {
    await openUpload(tester);
    final name = find.widgetWithText(TextField, 'Run name (optional)');
    await tester.enterText(name, 'x' * 60);
    expect(tester.widget<TextField>(name).controller!.text, 'x' * maxRouteName);
  });

  testWidgets('a zero pace says so, not "use mm:ss"', (tester) async {
    await openUpload(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'Ghost pace (min/km)'),
      '00:00',
    );
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(find.text("Pace can't be zero"), findsOneWidget);
    expect(find.textContaining('mm:ss'), findsNothing);
  });

  testWidgets('the picker offers only .gpx files, except on iOS', (
    tester,
  ) async {
    final picker = _FakePicker();
    FilePickerPlatform.instance = picker;
    await http.runWithClient(() async {
      await openUpload(tester);
      await tester.tap(find.text('GPX'));
      await tester.pumpAndSettle();
      expect(picker.type, FileType.custom);
      expect(picker.allowedExtensions, ['gpx']);

      // iOS greys out extensions it has no type for, so it shows every file.
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      await tester.tap(find.text('GPX'));
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
      expect(picker.type, FileType.any);
    }, () => MockClient((_) async => http.Response('{"route": null}', 200)));
  });

  testWidgets('a failed upload can be retried without picking again', (
    tester,
  ) async {
    var calls = 0;
    await http.runWithClient(
      () async {
        FilePickerPlatform.instance = _FakePicker();
        await openUpload(tester);
        await tester.tap(find.text('GPX'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining("Couldn't reach the server"),
          findsOneWidget,
        );

        await tester.ensureVisible(find.text('Retry'));
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.textContaining("Couldn't reach"), findsNothing);
        expect(find.text('Retry'), findsNothing);
        expect(find.textContaining('Ghost finishes in'), findsOneWidget);
      },
      () => MockClient((_) async {
        if (calls++ == 0) throw http.ClientException('offline');
        return http.Response(
          jsonEncode({
            'route': [
              [0, 0],
              [0, 0.001],
            ],
            'step': 1,
            'ticks': 2,
          }),
          200,
        );
      }),
    );
  });

  testWidgets('a bad GPX offers no Retry', (tester) async {
    await pickGpx(tester, {'error': 'Not a valid GPX file'}, () async {
      expect(find.text('Retry'), findsNothing);
    }, status: 400);
  });

  testWidgets('Start shows an invalid pace error', (tester) async {
    await pickGpx(
      tester,
      {
        'route': [
          [0, 0],
          [0, 0.001],
        ],
        'step': 1,
        'ticks': 2,
      },
      () async {
        await tester.enterText(
          find.widgetWithText(TextField, 'Ghost pace (min/km)'),
          '5:3',
        );
        await tester.pump();
        expect(find.textContaining('mm:ss'), findsNothing);

        await tester.ensureVisible(find.text('Start'));
        await tester.tap(find.text('Start'));
        await tester.pumpAndSettle();
        expect(find.textContaining('mm:ss'), findsOneWidget);
        expect(find.byType(RunPage), findsNothing);
      },
    );
  });

  testWidgets('adjust for elevation needs a pace', (tester) async {
    await openUpload(tester);
    SwitchListTile toggle() => tester.widget(
      find.widgetWithText(SwitchListTile, 'Adjust for elevation'),
    );

    expect(toggle().onChanged, isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Ghost pace (min/km)'),
      '5:30',
    );
    await tester.pump();
    expect(toggle().onChanged, isNotNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'Ghost pace (min/km)'),
      '5:99',
    );
    await tester.pump();
    expect(toggle().onChanged, isNull);
  });

  testWidgets('the longest button label stays on one line inside the circle', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: NeonButton(label: 'Finish', onPressed: () {}),
        ),
      ),
    );
    final label = tester.getRect(find.text('Finish'));
    final button = tester.getRect(find.byType(NeonButton));
    expect(label.height, lessThan(40)); // one line of 24px text, not two
    expect(
      button.contains(label.topLeft) && button.contains(label.bottomRight),
      isTrue,
    );
  });
}
