import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ghost_runner/run_math.dart';

void main() {
  // ~10m of latitude
  const tenMetresLat = 10 / 111195;

  group('atStart', () {
    test('within startRadius of the first point counts as at the start', () {
      final route = [
        [0.0, 0.0],
        [0.0, 1.0],
      ];
      expect(atStart(tenMetresLat, 0, route), isTrue);
      expect(atStart(3 * tenMetresLat, 0, route), isFalse);
    });
  });

  group('metresToStart', () {
    final route = [
      [0.0, 0.0],
      [0.0, 1.0],
    ];
    test('is the distance to the edge of the start circle', () {
      expect(metresToStart(5 * tenMetresLat, 0, route), closeTo(30, 0.01));
    });
    test('is 0 inside the circle', () {
      expect(metresToStart(tenMetresLat, 0, route), 0);
    });
  });

  group('walkToStartPoint', () {
    final from = [0.0, 0.0], start = [0.0, 10 * tenMetresLat]; // 100m north
    test('starts at the device location', () {
      expect(walkToStartPoint(from, start, 0), from);
    });
    test('walks straight towards the start at walkToStartSpeed', () {
      final p = walkToStartPoint(from, start, 50 / walkToStartSpeed);
      expect(p[0], 0);
      expect(p[1], closeTo(5 * tenMetresLat, 1e-9));
    });
    test('stops at the start', () {
      expect(walkToStartPoint(from, start, 1000), start);
    });
  });

  group('displacement', () {
    test('ghost due north while facing north is straight ahead', () {
      final d = displacement(
        originLat: 0,
        originLon: 0,
        targetLat: tenMetresLat,
        targetLon: 0,
        heading: 0,
      );
      expect(d[0], closeTo(0, 0.01));
      expect(d[1], closeTo(10, 0.05));
    });

    test('ghost due north while facing east is on the left', () {
      final d = displacement(
        originLat: 0,
        originLon: 0,
        targetLat: tenMetresLat,
        targetLon: 0,
        heading: 90,
      );
      expect(d[0], closeTo(-10, 0.05));
      expect(d[1], closeTo(0, 0.01));
    });

    test('ghost due north while facing south is behind', () {
      final d = displacement(
        originLat: 0,
        originLon: 0,
        targetLat: tenMetresLat,
        targetLon: 0,
        heading: 180,
      );
      expect(d[1], closeTo(-10, 0.05));
    });
  });

  group('getVolume', () {
    test('full volume up close', () => expect(getVolume([1, 1]), 1));
    test('audible at 80m', () => expect(getVolume([0, 80]), greaterThan(0)));
    test('silent at 100m and beyond', () => expect(getVolume([0, 120]), 0));
    test('half way', () => expect(getVolume([0, 51]), closeTo(0.5, 0.001)));
    test('custom range', () {
      expect(getVolume([0, 21], range: 40), closeTo(0.5, 0.001));
      expect(getVolume([0, 40], range: 40), 0);
    });
  });

  group('heartbeatVolume', () {
    test('full when level', () => expect(heartbeatVolume(0), 1));
    test('heard either side within 20m', () {
      expect(heartbeatVolume(19), greaterThan(0));
      expect(heartbeatVolume(-19), greaterThan(0));
    });
    test('louder the closer', () {
      expect(heartbeatVolume(5), greaterThan(heartbeatVolume(15)));
    });
    test('silent from 20m', () {
      expect(heartbeatVolume(20), 0);
      expect(heartbeatVolume(-60), 0);
    });
  });

  test('breathing fades in before the footsteps fade out', () {
    expect(breathingRange, lessThan(footstepsRange));
    expect(getVolume([0, 110], range: footstepsRange), greaterThan(0));
    expect(getVolume([0, 45], range: breathingRange), greaterThan(0));
  });

  group('lowPassCutoff', () {
    test('ahead is unfiltered', () => expect(lowPassCutoff([0, 10]), 16000));
    test(
      'behind is muffled',
      () => expect(lowPassCutoff([0, -10]), closeTo(2000, 0.01)),
    );
    test('side is in between', () {
      final side = lowPassCutoff([10, 0]);
      expect(side, lessThan(16000));
      expect(side, greaterThan(2000));
    });
    test('more muffled the further behind', () {
      expect(lowPassCutoff([10, -5]), lessThan(lowPassCutoff([10, 5])));
    });
    test(
      'on top of the runner counts as ahead',
      () => expect(lowPassCutoff([0, 0]), 16000),
    );
  });

  group('behindGain', () {
    test('ahead is unchanged', () => expect(behindGain([0, 10]), 1));
    test('dead behind is doubled', () => expect(behindGain([0, -10]), 2));
    test('more boost the further behind', () {
      expect(behindGain([1.5, -10]), greaterThan(behindGain([1.5, -1])));
    });
  });

  group('bearing', () {
    test('north', () => expect(bearing(0, 0, 1, 0), closeTo(0, 1e-9)));
    test('east', () => expect(bearing(0, 0, 0, 1), closeTo(90, 1e-9)));
    test('south', () => expect(bearing(0, 0, -1, 0), closeTo(180, 1e-9)));
    test('west', () => expect(bearing(0, 0, 0, -1), closeTo(270, 1e-9)));
  });

  group('isValidPace', () {
    for (final pace in ['', '05:30', '5:30', '12:00', ' 06:15 ']) {
      test('accepts "$pace"', () => expect(isValidPace(pace), isTrue));
    }
    for (final pace in [
      'abc',
      '5:75',
      '5',
      '05:3',
      '-5:00',
      '00:00x',
      '00:00',
      '0:00',
    ]) {
      test('rejects "$pace"', () => expect(isValidPace(pace), isFalse));
    }
  });

  test('toPoints converts JSON numbers to doubles', () {
    expect(
      toPoints([
        [1, 2],
        [3.5, 4],
      ]),
      [
        [1.0, 2.0],
        [3.5, 4.0],
      ],
    );
  });

  group('routeFromJson', () {
    test('fills in every tick between the server\'s samples', () {
      // Ticks 0..44 at x = tick: the server sent ticks 0, 20, 40 and the last (44).
      final route = routeFromJson({
        'route': [
          [0, 0],
          [20, 2],
          [40, 4],
          [44, 4.4],
        ],
        'step': 20,
        'ticks': 45,
      })!;
      expect(route, hasLength(45));
      for (var k = 0; k < 45; k++) {
        expect(route[k][0], closeTo(k, 1e-9));
        expect(route[k][1], closeTo(k / 10, 1e-9));
      }
    });

    test('the last tick on a step, and a single point', () {
      final route = routeFromJson({
        'route': [
          [0, 0],
          [20, 0],
        ],
        'step': 20,
        'ticks': 21,
      })!;
      expect(route, hasLength(21));
      expect(route[10], [10.0, 0.0]);
      expect(route.last, [20.0, 0.0]);
      expect(
        routeFromJson({
          'route': [
            [1, 2],
          ],
          'step': 20,
          'ticks': 1,
        }),
        [
          [1.0, 2.0],
        ],
      );
    });

    test('null without a route (original pace, no timestamps)', () {
      expect(routeFromJson({'route': null, 'noTimestamps': true}), isNull);
    });
  });

  // A straight 100m track due north, as [lon, lat] points 1m apart.
  final track = [
    for (var m = 0; m <= 100; m++) [0.0, m * tenMetresLat / 10],
  ];
  double lat(double metres) => metres * tenMetresLat / 10;

  group('distanceAlong and waypoints', () {
    test('cumulative metres', () {
      final along = distanceAlong(track);
      expect(along.first, 0);
      expect(along.last, closeTo(100, 0.1));
    });
    test('waypoints every 5m, interpolated between sparse points', () {
      final sparse = [track[0], track[100]];
      final wps = waypoints(sparse, distanceAlong(sparse));
      expect(wps.length, 20); // 0..95m: the track is a hair under 100m
      expect(wps[3][1], closeTo(lat(15), 1e-9));
    });
  });

  group('WaypointTracker', () {
    WaypointTracker tracker() =>
        WaypointTracker(waypoints(track, distanceAlong(track)));

    test('follows the runner along the route, smoothly between waypoints', () {
      final t = tracker();
      for (var m = 0.0; m <= 42; m += 3) {
        t.update(lat(m), 0);
      }
      expect(t.metres, closeTo(42, 0.1));
    });
    test('finished only once the last waypoint is reached', () {
      final t = tracker();
      for (var m = 0.0; m <= 90; m += 3) {
        t.update(lat(m), 0);
      }
      expect(t.finished, isFalse);
      for (var m = 93.0; m <= 100; m += 3) {
        t.update(lat(m), 0);
      }
      expect(t.finished, isTrue);
    });
    test('standing still does not advance', () {
      final t = tracker()..update(lat(10), 0);
      for (var k = 0; k < 20; k++) {
        t.update(lat(10), 0);
      }
      expect(t.reached, 2);
    });
    test(
      'an out-and-back spur at the start does not skip the runner to the way back',
      () {
        // 14m north and straight back, then 50m east (like a GPS wander at the start). The way
        // back's waypoints fall between the way out's, so some are closer to the runner going out.
        List<double> at(double north, double east) => [
          east / 111320,
          north / 111320,
        ];
        final spur = [
          for (var m = 0.0; m <= 14; m++) at(m, 0),
          for (var m = 13.0; m >= 0; m--) at(m, 0),
          for (var m = 1.0; m <= 50; m++) at(0, m),
        ];
        final along = distanceAlong(spur);
        final t = WaypointTracker(waypoints(spur, along));
        for (var i = 0; i < spur.length; i++) {
          t.update(spur[i][1], spur[i][0]);
          expect(t.metres, closeTo(along[i], 5), reason: 'at ${along[i]}m');
        }
        expect(t.metres, closeTo(along.last, 5));
      },
    );
    test('tolerates a GPS gap of up to 10 missed waypoints', () {
      final t = tracker()
        ..update(lat(0), 0)
        ..update(lat(55), 0);
      expect(t.reached, 11);
    });
    test('ignores jumps further ahead (shortcuts, later laps)', () {
      final t = tracker()
        ..update(lat(0), 0)
        ..update(lat(80), 0);
      expect(t.reached, 0);
    });
    test('counts every lap of a circuit that overlaps itself', () {
      // 3 laps of a 50m square (200m a lap), as [lon, lat] points 1m apart.
      List<double> at(int m) {
        final o = (m % 50).toDouble(), deg = tenMetresLat / 10;
        final (x, y) = switch ((m % 200) ~/ 50) {
          0 => (0.0, o), // north
          1 => (o, 50.0), // east
          2 => (50.0, 50 - o), // south
          _ => (50 - o, 0.0), // west, back to the start
        };
        return [x * deg, y * deg];
      }

      final laps = [for (var m = 0; m <= 600; m++) at(m)];
      final t = WaypointTracker(waypoints(laps, distanceAlong(laps)));
      // Run all 3 laps at 3m per fix; crossing the start line must not reset to
      // lap 1 (a 200m error) or skip a lap. Within half a waypoint (2.5m) of a
      // corner, the corner waypoint is closest, so progress can be up to 2.5m out.
      for (var m = 0; m <= 590; m += 3) {
        final p = at(m);
        t.update(p[1], p[0]);
        expect(t.metres, closeTo(m, 2.5), reason: 'at ${m}m');
      }
    });
    test('ignores positions far off the route', () {
      final t = tracker()..update(lat(5), 100 * tenMetresLat / 10);
      expect(t.reached, -1);
      expect(t.metres, 0);
    });
  });

  test('ghostOffset places the ghost ahead/behind, off to one side', () {
    expect(ghostOffset(10, 1), [passingSide, 10]);
    expect(ghostOffset(-3, -1), [-passingSide, -3]);
  });

  group('OvertakeDetector', () {
    Duration s(int seconds) => Duration(seconds: seconds);

    test('the starting order is not an overtake', () {
      expect(OvertakeDetector().update(5, s(0)), isNull);
    });
    test('reports who overtook', () {
      final d = OvertakeDetector()..update(-5, s(0));
      expect(d.update(1, s(1)), isTrue);
      expect(d.update(2, s(10)), isNull);
      expect(d.update(-1, s(20)), isFalse);
    });
    test('at most one per cooldown; a pass that holds is announced after', () {
      final d = OvertakeDetector()..update(-5, s(0));
      expect(d.update(1, s(1)), isTrue);
      expect(d.update(-1, s(2)), isNull);
      expect(d.update(-1, s(5)), isNull);
      expect(d.update(-1, s(6)), isFalse);
    });
    test('neck and neck flip-flops during the cooldown stay quiet', () {
      final d = OvertakeDetector()..update(-5, s(0));
      expect(d.update(1, s(1)), isTrue);
      expect(d.update(-1, s(2)), isNull);
      expect(d.update(1, s(7)), isNull);
    });
    test('the finishing order counts a last pass, cooldown or not', () {
      final d = OvertakeDetector()..update(5, s(0)); // ghost ahead
      expect(d.finish(ghostAhead: false), isFalse); // the runner won
      final e = OvertakeDetector()..update(5, s(0));
      expect(e.update(-1, s(1)), isFalse);
      expect(e.update(1, s(2)), isNull); // ghost back ahead, in the cooldown
      expect(e.finish(ghostAhead: true), isTrue);
    });
    test('the finish is no overtake if the order held, or never began', () {
      final d = OvertakeDetector()..update(5, s(0));
      expect(d.finish(ghostAhead: true), isNull);
      expect(OvertakeDetector().finish(ghostAhead: false), isNull);
    });
  });

  group('fitBottom', () {
    test('a tall screen keeps the room asked for', () {
      expect(fitBottom(915, top: 40, bottom: 400), 400);
    });
    test('a short screen leaves the route at least 40% of the height', () {
      for (final height in [568.0, 412.0]) {
        final bottom = fitBottom(height, top: 40, bottom: 400);
        expect(height - 40 - bottom, greaterThanOrEqualTo(height * 0.4 - 1e-9));
      }
    });
  });

  group('easeGap', () {
    test('starts at the first reading', () => expect(easeGap(null, 30), 30));
    test('moves 5% of the way each tick', () {
      expect(easeGap(10, 30), closeTo(11, 1e-9));
    });
    test('reaches most of a jump in about a second (20 ticks)', () {
      double? gap = 0;
      for (var i = 0; i < 20; i++) {
        gap = easeGap(gap, 100);
      }
      expect(gap, inInclusiveRange(60, 70));
    });
  });

  group('newSide', () {
    test('re-picks once the ghost moves 20m away', () {
      expect(newSide(19, 20), isTrue);
      expect(newSide(-19, -21), isTrue);
    });
    test('keeps the side while close or while staying away', () {
      expect(newSide(5, 10), isFalse);
      expect(newSide(25, 30), isFalse);
      expect(newSide(25, 15), isFalse);
    });
  });

  group('dummyRunnerTick', () {
    // Seconds into the ghost's route the runner has reached.
    double at(int s) => dummyRunnerTick(s, tick, 100000) * 0.05;

    test('starts with the ghost', () => expect(at(0), 0));

    test('swaps places every cycle: ghost ahead, then runner ahead', () {
      expect(at(37), lessThan(37 - 15)); // ghost ahead
      expect(at(112), greaterThan(112 + 15)); // runner ahead
      expect(at(187), lessThan(187 - 15)); // ghost ahead again
    });

    test('never runs backwards', () {
      for (var s = 1; s < 400; s++) {
        expect(at(s), greaterThan(at(s - 1)));
      }
    });

    test('stops at the end of the route', () {
      expect(dummyRunnerTick(1000, tick, 50), 49);
    });
  });

  group('pointAt', () {
    final points = [
      [0.0, 0.0],
      [0.0, 1.0],
      [0.0, 2.0],
    ];

    test('interpolates between waypoints', () {
      expect(pointAt(points, 7.5), [0.0, 1.5]);
    });

    test('clamps to the start and finish', () {
      expect(pointAt(points, -3), [0.0, 0.0]);
      expect(pointAt(points, 50), [0.0, 2.0]);
    });
  });

  group('splitAt', () {
    final points = [
      [0.0, 0.0],
      [0.0, 1.0],
      [0.0, 2.0],
    ];

    test(
      'splits the route at a point between waypoints, shared by both halves',
      () {
        final (done, toGo) = splitAt(points, 7.5);
        expect(done, [
          [0.0, 0.0],
          [0.0, 1.0],
          [0.0, 1.5],
        ]);
        expect(toGo, [
          [0.0, 1.5],
          [0.0, 2.0],
        ]);
      },
    );

    test('at the start and finish', () {
      expect(splitAt(points, 0).$1, [
        [0.0, 0.0],
        [0.0, 0.0],
      ]);
      expect(splitAt(points, 50).$2, [
        [0.0, 2.0],
      ]);
    });
  });

  group('Glide', () {
    Duration ms(int n) => Duration(milliseconds: n);

    test('starts at the first reading', () {
      expect(Glide().update(10, ms(0)), 10);
    });

    test('moves to each new reading over the time since the last one', () {
      final glide = Glide()..update(0, ms(0));
      expect(glide.update(10, ms(1000)), 0);
      expect(glide.update(10, ms(1500)), 5);
      expect(glide.update(10, ms(2000)), 10);
      expect(glide.update(10, ms(2500)), 10); // holds once there
    });

    test('a reading mid-glide carries on from where it had got to', () {
      final glide = Glide()
        ..update(0, ms(0))
        ..update(10, ms(1000));
      expect(glide.update(20, ms(1500)), 5);
      expect(glide.update(20, ms(1750)), 12.5);
    });
  });

  group('statusClip', () {
    test('rounds to 10m, ahead or behind by the sign of the gap', () {
      expect(statusClip(124), 'assets/audio/status/120_ahead.mp3');
      expect(statusClip(-125), 'assets/audio/status/130_behind.mp3');
      expect(statusClip(5), 'assets/audio/status/10_ahead.mp3');
    });
    test('within 5m is level', () {
      expect(statusClip(4.9), 'assets/audio/status/level.mp3');
      expect(statusClip(-2), 'assets/audio/status/level.mp3');
    });
    test('rounds to 100m from a kilometre, capped at 5km', () {
      expect(statusClip(996), 'assets/audio/status/1000_ahead.mp3');
      expect(statusClip(-1449), 'assets/audio/status/1400_behind.mp3');
      expect(statusClip(12000), 'assets/audio/status/5000_ahead.mp3');
    });
    test('every clip it can pick is in the assets', () {
      final missing = {
        for (var gap = -5100; gap <= 5100; gap++) statusClip(gap.toDouble()),
      }.where((path) => !File(path).existsSync());
      expect(missing, isEmpty);
    });
  });

  group('duckGain', () {
    Duration ms(int n) => Duration(milliseconds: n);
    test('fades down, holds while the speech plays, then fades back up', () {
      final ends = ms(2500); // speech from 0.5s to 2.5s
      expect(duckGain(ms(0), ends), 1);
      expect(duckGain(ms(250), ends), closeTo(1 - (1 - duckFloor) / 2, 1e-9));
      expect(duckGain(ms(500), ends), duckFloor);
      expect(duckGain(ms(2500), ends), duckFloor);
      expect(duckGain(ms(2750), ends), closeTo(1 - (1 - duckFloor) / 2, 1e-9));
      expect(duckGain(ms(3000), ends), 1);
    });
    test('holds down until the speech has started', () {
      expect(duckGain(ms(5000), null), duckFloor);
    });
  });

  group('pacePerKm', () {
    test('time per kilometre', () {
      expect(
        pacePerKm(const Duration(minutes: 11), 2000),
        const Duration(minutes: 5, seconds: 30),
      );
      expect(
        pacePerKm(const Duration(minutes: 3), 500),
        const Duration(minutes: 6),
      );
    });

    test('null for a route with no length', () {
      expect(pacePerKm(const Duration(minutes: 1), 0), isNull);
    });
  });

  // A ghost at 1 m/s, one point per 1s tick: 1000s/km.
  const second = Duration(seconds: 1);
  final ghostAlong = [for (var i = 0; i <= 100; i++) i.toDouble()];

  group('ghostSecondsAt', () {
    test('when the ghost first reached a spot', () {
      expect(ghostSecondsAt(ghostAlong, 2, second), 2);
      expect(ghostSecondsAt(ghostAlong, 2.5, second), 3);
      expect(
        ghostSecondsAt([0, 1, 1, 1, 2], 1, second),
        1,
      ); // ghost paused there
    });

    test('past the end is when the ghost finished', () {
      expect(ghostSecondsAt(ghostAlong, 500, second), 101);
      expect(ghostSecondsAt(ghostAlong, -3, second), 0);
    });
  });

  group('splits', () {
    test('lead at the end of each split, and both paces over it', () {
      // Runner at 2 m/s, finishing the 100m at 50s.
      final samples = [for (var t = 0; t <= 50; t++) (t.toDouble(), 2.0 * t)];
      final rows = splits(samples, ghostAlong, second, spacing: 50);
      expect(rows.length, 2);
      expect(rows[0].$1, 50);
      expect(rows[0].$2, 25); // ghost there at 50s, runner at 25s
      expect(rows[0].$3, const Duration(seconds: 500)); // 25s for 50m
      expect(rows[0].$4, const Duration(seconds: 1000)); // 50s for 50m
      expect(rows[1].$1, 100);
      expect(rows[1].$2, 50);
      expect(rows[1].$3, const Duration(seconds: 500));
      expect(rows[1].$4, const Duration(seconds: 1000));
    });

    test('interpolates between samples and ends with a short split', () {
      final along = [for (var i = 0; i <= 120; i++) i.toDouble()];
      final rows = splits(
        [(0, 0), (40, 100), (60, 120)],
        along,
        second,
        spacing: 50,
      );
      expect([for (final r in rows) r.$1], [50, 100, 120]);
      expect(rows[0].$2, 30); // runner reached 50m at 20s
      expect(rows[2].$2, closeTo(60, 1e-9));
      expect(rows[0].$3, const Duration(seconds: 400)); // 20s for 50m
      expect(rows[2].$3, const Duration(seconds: 1000)); // 20s for 20m
      expect(rows[2].$4, const Duration(seconds: 1000));
    });

    test('finishing short of the route end counts as reaching it', () {
      // The tracker finishes at the last waypoint, up to 5m before the end.
      final samples = [for (var t = 0; t <= 49; t++) (t.toDouble(), 2.0 * t)];
      final rows = splits(samples, ghostAlong, second, spacing: 50);
      expect(rows.last.$1, 100);
      expect(rows.last.$2, 51); // ghost at 100s, runner finished at 49s
    });

    test('negative lead when slower', () {
      final samples = [for (var t = 0; t <= 200; t++) (t.toDouble(), t / 2)];
      final rows = splits(samples, ghostAlong, second, spacing: 50);
      expect(rows[0].$2, -50);
      expect(rows[0].$3, const Duration(seconds: 2000));
    });

    test('none without samples', () {
      expect(splits([], ghostAlong, second), isEmpty);
    });
  });

  group('ghostFromTrace', () {
    // 500m north, a waypoint every 5m.
    final points = [
      for (var k = 0; k <= 100; k++) [0.0, k * 5 / 111195],
    ];
    double metres(List<double> p) => p[1] * 111195;

    test('replays the run tick by tick, from the start to the finish', () {
      final ghost = ghostFromTrace([(10, 50), (20, 50), (100, 500)], points);
      expect(tick * ghost.length, const Duration(seconds: 100));
      expect(ghost.first, points.first);
      expect(ghost.last, points.last);
      expect(metres(ghost[100]), closeTo(25, 0.1)); // 5s: from the start
      expect(metres(ghost[300]), closeTo(50, 0.1)); // 15s: standing still
      expect(
        metres(ghost[1200]),
        closeTo(275, 0.5),
      ); // 60s: halfway from 50m to 500m
    });

    test('stretches a trace that stops short to finish at the finish', () {
      final ghost = ghostFromTrace([(50, 245), (100, 490)], points);
      expect(ghost.last, points.last);
      expect(metres(ghost[1000]), closeTo(250, 0.5));
    });
  });
}
