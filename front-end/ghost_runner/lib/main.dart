import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';

import 'previous_runs.dart';
import 'run_math.dart';
import 'run_page.dart';
import 'runs_db.dart';

/// Override with `flutter run --dart-define=API_URL=http://10.0.2.2:3000`
/// (Android emulator) or your computer's LAN IP (real phone).
const apiUrl = String.fromEnvironment(
  'API_URL',
  defaultValue: 'http://localhost:3000',
);

const neon = Color(0xFF39FF14);
const _surface = Color(0xFF0E0E0E);
const _outline = Color(0xFF262626);

/// Bold neon-green text.
TextStyle neonText(double size) => TextStyle(
  fontSize: size,
  fontWeight: FontWeight.w900,
  color: neon,
  height: 1.1,
);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // SQLite compiled to wasm, saved in IndexedDB (web/sqlite3.wasm, web/sqflite_sw.js).
  if (kIsWeb) databaseFactory = databaseFactoryFfiWeb;
  await SoLoud.instance.init(
    sampleRate: 44100,
    bufferSize: 2048,
    channels: Channels.stereo,
  );
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: const BorderSide(color: _outline),
    );
    return MaterialApp(
      title: 'Ghost Runner',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        colorScheme: const ColorScheme.dark(
          primary: neon,
          onPrimary: Colors.black,
          secondary: neon,
          onSecondary: Colors.black,
          surface: _surface,
          onSurface: Colors.white,
          outline: _outline,
          error: Color(0xFFFF4D6D),
        ),
        // A running app: 48dp touch targets on every platform, desktop browsers included.
        materialTapTargetSize: MaterialTapTargetSize.padded,
        // No green tint when content scrolls under the app bar.
        appBarTheme: const AppBarTheme(scrolledUnderElevation: 0),
        // Tiles sit in cards: round their highlight to match.
        listTileTheme: ListTileThemeData(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
        ),
        cardTheme: CardThemeData(
          color: _surface,
          elevation: 0,
          margin: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: const BorderSide(color: _outline),
          ),
        ),
        inputDecorationTheme: InputDecorationThemeData(
          filled: true,
          fillColor: _surface,
          hintStyle: const TextStyle(
            color: Colors.white38,
          ), // not mistaken for typed text
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: neon, width: 2),
          ),
        ),
      ),
      home: const HomePage(),
    );
  }
}

/// Big round button (Start / Stop / Done). Labels are short (≤ 6 letters) so none shrink and they all match.
class NeonButton extends StatelessWidget {
  const NeonButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? Theme.of(context).colorScheme.error : neon;
    return SizedBox(
      width: 120,
      height: 120,
      child: FilledButton(
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          shape: const CircleBorder(),
          // Black ring so the button stands out over the bar chart and map.
          side: const BorderSide(color: Colors.black, width: 6),
          backgroundColor: color,
          foregroundColor: Colors.black,
          disabledBackgroundColor: _outline,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          textStyle: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            letterSpacing: 2,
          ),
        ),
        // Safety net: shrink a too-long label onto one line instead of wrapping.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, maxLines: 1),
        ),
      ),
    );
  }
}

/// App bar of the pages under home: the app's name beside Back, in place of [appHeader]
/// (which would push the upload page's Start off a phone screen).
AppBar titleBar() => AppBar(
  backgroundColor: Colors.transparent,
  centerTitle: true,
  title: Text('Ghost Runner', style: neonText(24)),
);

/// Title and tagline at the top of the home page.
const appHeader = [
  SizedBox(height: 12),
  Text('👻', textAlign: TextAlign.center, style: TextStyle(fontSize: 56)),
  _Title(),
  SizedBox(height: 4),
  Text(
    'Race the ghost of a run',
    textAlign: TextAlign.center,
    style: TextStyle(color: Colors.white60),
  ),
  SizedBox(height: 32),
];

class _Title extends StatelessWidget {
  const _Title();

  @override
  Widget build(BuildContext context) =>
      Text('Ghost Runner', textAlign: TextAlign.center, style: neonText(34));
}

/// Choose between uploading a new run and looking back at saved routes.
class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ...appHeader,
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(16),
                      leading: const Icon(Icons.upload_file, color: neon),
                      title: const Text('Upload run'),
                      subtitle: const Text('Race the ghost of a GPX file'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(builder: (_) => const UploadPage()),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(16),
                      leading: const Icon(Icons.history, color: neon),
                      title: const Text('Previous runs'),
                      subtitle: const Text('Your saved routes and attempts'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const PreviousRunsPage(),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Upload a GPX and race its ghost; or, given a saved [routeId], race that route again
/// (no upload or name, plus Race PB); given a [replay] attempt of it too, the ghost
/// copies that attempt (no pace either).
class UploadPage extends StatefulWidget {
  const UploadPage({super.key, this.routeId, this.routeName = '', this.replay});

  final int? routeId;
  final String routeName;
  final Attempt? replay;

  @override
  State<UploadPage> createState() => _UploadPageState();
}

class _UploadPageState extends State<UploadPage> {
  final _paceController = TextEditingController();
  final _nameController = TextEditingController();
  bool _dummyRoute = false;
  bool _walkToStart = false;
  bool _adjustElevation = false;

  PlatformFile? _file;
  List<List<double>>? _route; // ghost positions, one per 50ms tick
  String? _loadedKey; // _routeKey the current route was built with
  bool _noElevation = false; // the GPX has no (or incomplete) elevation
  num? _elevationGain; // metres climbed, null without elevation
  bool _noTimestamps =
      false; // the GPX has no timestamps, so a pace is required
  bool _paceError =
      false; // show pace errors: set on blur or Start, cleared while typing
  bool _loading = false;
  String? _error;
  bool _offline = false; // [_error] is the server being unreachable
  int _requestId = 0; // only the latest upload may update the state
  // Saved route only: the ghost replays the PB's (or [UploadPage.replay]'s) trace on the
  // route's waypoints.
  late bool _replaying = widget.replay != null;
  List<(double, double)>? _trace; // null: no trace to replay
  List<List<double>>? _points;

  @override
  void initState() {
    super.initState();
    if (widget.routeId case final id?) _loadSaved(id);
  }

  /// A saved route: its GPX stands in for the picked file.
  Future<void> _loadSaved(int id) async {
    try {
      final (gpx, trace, points) = await (
        routeGpx(id),
        switch (widget.replay?.id) {
          final attempt? => attemptTrace(attempt),
          null => pbTrace(id),
        },
        routePoints(id),
      ).wait;
      if (!mounted) return;
      final bytes = utf8.encode(gpx);
      _file = PlatformFile(
        name: '${widget.routeName}.gpx',
        size: bytes.length,
        bytes: bytes,
      );
      _trace = trace;
      _points = points;
    } catch (e) {
      debugPrint('Load saved route: $e');
      if (mounted) setState(() => _error = "Couldn't load the saved route");
      return;
    }
    await _loadRoute();
  }

  String get _pace => _paceController.text.trim();
  bool get _elevation => _adjustElevation && _pace.isNotEmpty;
  String get _routeKey => '$_pace $_elevation'; // what the route depends on

  @override
  void dispose() {
    _paceController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    final result = await FilePicker.pickFiles(
      withData: true,
      // iOS greys out extensions it has no type for, so it lists every file (the server
      // still rejects non-GPX). Android lists everything too if it doesn't know .gpx.
      type: ios ? FileType.any : FileType.custom,
      allowedExtensions: ios ? null : ['gpx'],
    );
    if (result == null) return;
    _file = result.files.first;
    _paceError = false;
    await _loadRoute();
  }

  /// Sends the GPX file to the server, which builds the ghost's route at the chosen pace.
  Future<void> _loadRoute() async {
    final file = _file;
    if (file == null || !isValidPace(_pace)) return;
    final id = ++_requestId;
    final key = _routeKey;
    final pace = _pace;
    setState(() {
      _loading = true;
      _error = null;
      _route = null;
    });

    String? error;
    var offline = false;
    List<List<double>>? route;
    var noElevation = false;
    var noTimestamps = false;
    num? elevationGain;
    try {
      // withData: the bytes are always loaded, and needed to save the route.
      final response = await postRoute(
        file.bytes!,
        file.name,
        pace,
        elevation: _elevation,
      );
      final body = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode == 200) {
        // null: original pace without timestamps, the user must enter a pace.
        if (body['route'] case final List r) route = toPoints(r);
        noElevation = body['noElevation'] == true;
        noTimestamps = body['noTimestamps'] == true;
        elevationGain = body['elevationGain'] as num?;
      } else {
        error =
            body['error'] as String? ??
            'Upload failed (${response.statusCode})';
      }
    } catch (e) {
      error = "Couldn't reach the server at $apiUrl";
      offline = true;
      debugPrint('Upload error: $e');
    }
    if (!mounted || id != _requestId) return;
    setState(() {
      _loading = false;
      _error = error;
      _offline = offline;
      _route = route;
      _noElevation = noElevation;
      _noTimestamps = noTimestamps;
      _elevationGain = elevationGain;
      if (route != null) _loadedKey = key;
    });
  }

  // A run is opening (or open): a second Start does nothing.
  bool _going = false;

  Future<void> _go() async {
    // Screen readers' tap actions skip the Navigator's pointer absorbing, so a double
    // activation would otherwise open two runs.
    if (_going) return;
    _going = true;
    try {
      await _openRun();
    } finally {
      _going = false;
    }
  }

  Future<void> _openRun() async {
    final pb = _replaying ? _trace : null;
    if (pb == null) {
      if (!isValidPace(_pace) || (_noTimestamps && _pace.isEmpty)) {
        setState(() => _paceError = true);
        return;
      }
      // Pace or elevation changed since upload: rebuild the route first.
      if (_loadedKey != _routeKey) await _loadRoute();
    }
    final route = pb != null ? ghostFromTrace(pb, _points!) : _route;
    final file = _file;
    if (route == null || file == null || !mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RunPage(
          route: route,
          source: RunSource(
            fileName: file.name,
            name: _nameController.text,
            gpx: utf8.decode(file.bytes!, allowMalformed: true),
            hasTimestamps: !_noTimestamps,
            // What the ghost was, shown as "vs … ghost" in the attempts.
            pace: switch ((pb, widget.replay)) {
              (null, _) => _pace,
              (_, final a?) => '${formatDuration(a.time)} run',
              _ => 'PB',
            },
            elevation: _elevation,
          ),
          elevationGain: _elevationGain,
          dummy: _dummyRoute,
          walkToStart: _dummyRoute && _walkToStart,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final paceValid = isValidPace(_pace);
    final paceSet = paceValid && _pace.isNotEmpty;
    final pb = _trace;
    // Racing the PB needs no server, so a server error doesn't stop it.
    final canStart =
        _file != null &&
        !_loading &&
        (_error == null || (_replaying && pb != null));
    final saved = widget.routeId != null;
    final replay = widget.replay;

    return Scaffold(
      appBar: titleBar(),
      body: SafeArea(
        child: LayoutBuilder(
          // Fill the window when it's tall enough, scroll when it isn't (small desktop windows).
          builder: (context, viewport) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 520,
                  minHeight: max(0, viewport.maxHeight - 40),
                ),
                child: Column(
                  // Form at the top, GO at the bottom.
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (saved) ...[
                          Text(
                            widget.routeName,
                            textAlign: TextAlign.center,
                            style: neonText(30),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (replay != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'Ghost copies your ${formatDuration(replay.time)} run',
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Colors.white60),
                              ),
                            ),
                        ],
                        if (saved && replay == null) ...[
                          const SizedBox(height: 16),
                          Card(
                            child: SwitchListTile(
                              secondary: const Icon(Icons.emoji_events),
                              title: const Text('Race PB'),
                              subtitle: Text(
                                pb == null
                                    ? 'No PB to race yet'
                                    : 'Ghost runs your PB, ${formatDuration(Duration(milliseconds: (pb.last.$1 * 1000).round()))}',
                              ),
                              value: _replaying && pb != null,
                              onChanged: pb == null
                                  ? null
                                  : (v) => setState(() {
                                      _replaying = v;
                                      if (v) _paceController.clear();
                                      _paceError = false;
                                    }),
                            ),
                          ),
                        ],
                        if (!saved) ...[
                          Card(
                            child: ListTile(
                              contentPadding: const EdgeInsets.fromLTRB(
                                16,
                                8,
                                12,
                                8,
                              ),
                              leading: const Icon(Icons.route, color: neon),
                              title: Text(
                                _file?.name ?? 'No route selected',
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: switch (_routeSummary()) {
                                final s? => Text(s),
                                null => null,
                              },
                              trailing: _loading
                                  ? const SizedBox.square(
                                      dimension: 24,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : OutlinedButton.icon(
                                      onPressed: _pickFile,
                                      icon: const Icon(Icons.upload_file),
                                      label: const Text('GPX'),
                                    ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _nameController,
                            textCapitalization: TextCapitalization.sentences,
                            inputFormatters: [
                              LengthLimitingTextInputFormatter(maxRouteName),
                            ],
                            decoration: InputDecoration(
                              labelText: 'Run name (optional)',
                              hintText: _file == null
                                  ? null
                                  : defaultRouteName(_file!.name),
                              prefixIcon: const Icon(Icons.edit),
                              helperText: 'Leave blank to use the file name',
                            ),
                          ),
                        ],
                        if (replay == null) ...[
                          const SizedBox(height: 16),
                          Focus(
                            onFocusChange: (focused) {
                              if (!focused) setState(() => _paceError = true);
                            },
                            child: TextField(
                              controller: _paceController,
                              enabled: !_replaying,
                              keyboardType: TextInputType.datetime,
                              onChanged: (_) {
                                setState(() => _paceError = false);
                                if (_loadedKey != _routeKey) _loadRoute();
                              },
                              decoration: InputDecoration(
                                labelText: 'Ghost pace (min/km)',
                                hintText: '05:30',
                                prefixIcon: const Icon(Icons.speed),
                                helperText: _replaying
                                    ? 'Racing your PB'
                                    : _noTimestamps
                                    ? 'GPX file has no timestamps, so enter a pace instead'
                                    : 'Leave blank to match the original run',
                                errorText: !_paceError
                                    ? null
                                    : RegExp(r'^0?0:00$').hasMatch(_pace)
                                    ? "Pace can't be zero"
                                    : !paceValid
                                    ? 'Use mm:ss, e.g. 05:30'
                                    : _noTimestamps && _pace.isEmpty
                                    ? 'Enter a pace: this GPX has no timestamps'
                                    : null,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Card(
                          child: SwitchListTile(
                            secondary: const Icon(Icons.smart_toy_outlined),
                            title: const Text('Dummy run'),
                            subtitle: const Text(
                              'Simulate yourself on the route, no GPS needed',
                            ),
                            value: _dummyRoute,
                            onChanged: (v) => setState(() => _dummyRoute = v),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Card(
                          child: SwitchListTile(
                            secondary: const Icon(Icons.directions_walk),
                            title: const Text(
                              'Walk to start from current location',
                            ),
                            subtitle: Text(
                              _dummyRoute
                                  ? 'Testing: simulate walking from here to the start first'
                                  : 'Turn on Dummy run to use this',
                            ),
                            value: _walkToStart && _dummyRoute,
                            onChanged: _dummyRoute
                                ? (v) => setState(() => _walkToStart = v)
                                : null,
                          ),
                        ),
                        // A copied run has no pace to adjust.
                        if (replay == null) ...[
                          const SizedBox(height: 16),
                          Card(
                            child: SwitchListTile(
                              secondary: const Icon(Icons.terrain),
                              title: const Text('Adjust for elevation'),
                              subtitle: Text(
                                _noElevation
                                    ? 'Elevation unavailable'
                                    : paceSet
                                    ? 'Ghost slows uphill and speeds up downhill'
                                    : 'Enter a pace to use this',
                              ),
                              value:
                                  _adjustElevation && paceSet && !_noElevation,
                              onChanged: paceSet && !_noElevation
                                  ? (v) {
                                      setState(() => _adjustElevation = v);
                                      _loadRoute();
                                    }
                                  : null,
                            ),
                          ),
                        ],
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.error),
                            ),
                          ),
                        // Only the server being out of reach is worth retrying; a bad GPX stays bad.
                        if (_error != null && _offline)
                          Center(
                            child: TextButton.icon(
                              onPressed: _loadRoute,
                              icon: const Icon(Icons.refresh),
                              label: const Text('Retry'),
                            ),
                          ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 32, bottom: 8),
                      child: Center(
                        child: NeonButton(
                          label: 'Start',
                          onPressed: canStart ? _go : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String? _routeSummary() {
    final route = _route;
    if (_loading) return 'Processing…';
    if (_error != null) return null; // the error shows below the card
    if (route == null) {
      return _noTimestamps
          ? 'No timestamps in this GPX: enter a ghost pace'
          : 'Upload a GPX file to race its ghost';
    }
    // Pace is invalid (valid edits reload).
    if (_loadedKey != _routeKey) return null;
    return 'Ghost finishes in ${formatDuration(tick * route.length)}';
  }
}

/// Sends a GPX file to the server, which builds the ghost's route at [pace] ('' = the original run's).
Future<http.Response> postRoute(
  List<int> gpx,
  String fileName,
  String pace, {
  bool elevation = false,
}) async {
  final request = http.MultipartRequest(
    'POST',
    Uri.parse('$apiUrl/api/runs/upload'),
  );
  request.fields['pace'] = pace.isEmpty ? '00:00' : pace;
  if (elevation) request.fields['elevation'] = 'true';
  request.files.add(
    http.MultipartFile.fromBytes('gpxFile', gpx, filename: fileName),
  );
  return http.Response.fromStream(await request.send());
}

/// e.g. "4 Mar 2026".
String formatDate(DateTime d) {
  const months = 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec';
  return '${d.day} ${months.split(' ')[d.month - 1]} ${d.year}';
}

/// Two-way toggles (Gap | Pace, Time | Date): the chosen side in neon.
final neonSegments = SegmentedButton.styleFrom(
  selectedBackgroundColor: neon,
  selectedForegroundColor: Colors.black,
);

String formatDuration(Duration d) {
  final minutes = (d.inMinutes % 60).toString().padLeft(2, '0');
  final seconds = (d.inSeconds % 60).toString().padLeft(2, '0');
  return d.inHours > 0 ? '${d.inHours}:$minutes:$seconds' : '$minutes:$seconds';
}
