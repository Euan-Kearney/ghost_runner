import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'main.dart';
import 'run_page.dart';
import 'runs_db.dart';

/// Saved routes, newest first, with a search by name. Each opens its [RoutePage].
class PreviousRunsPage extends StatefulWidget {
  const PreviousRunsPage({super.key});

  @override
  State<PreviousRunsPage> createState() => _PreviousRunsPageState();
}

class _PreviousRunsPageState extends State<PreviousRunsPage> {
  Future<List<SavedRoute>> _routes = savedRoutes();
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: Colors.white60);
    return Scaffold(
      appBar: titleBar(),
      body: SafeArea(
        child: FutureBuilder(
          future: _routes,
          builder: (context, snapshot) {
            final routes = snapshot.data ?? [];
            final query = _query.toLowerCase();
            final shown = [
              for (final r in routes)
                if (r.name.toLowerCase().contains(query)) r,
            ];
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                // One list, header included, so the routes get the whole screen once scrolled.
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    TextField(
                      onChanged: (v) => setState(() => _query = v.trim()),
                      decoration: const InputDecoration(
                        hintText: 'Search routes',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (snapshot.hasError)
                      Text(
                        "Couldn't load your saved routes",
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      )
                    else if (!snapshot.hasData)
                      const Center(child: CircularProgressIndicator())
                    else if (shown.isEmpty)
                      Text(
                        routes.isEmpty
                            ? 'No saved routes yet. Finish a run to save its route.'
                            : 'No routes match "$_query"',
                        textAlign: TextAlign.center,
                        style: muted,
                      )
                    else
                      for (final r in shown)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Card(
                            child: ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              leading: const Icon(Icons.route, color: neon),
                              title: Text(
                                r.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(formatKm(r.metres)),
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    r.pb == null ? '--' : formatDuration(r.pb!),
                                    style: neonText(18).copyWith(
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  Text('PB', style: muted),
                                ],
                              ),
                              onTap: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => RoutePage(route: r),
                                  ),
                                );
                                // It may have been renamed.
                                if (!mounted) return;
                                // A block, not `=>`: setState rejects a callback returning a Future.
                                setState(() {
                                  _routes = savedRoutes();
                                });
                              },
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// One saved route: its attempts, sorted by time or date, each opening its results,
/// and a preview of the route on the map.
class RoutePage extends StatefulWidget {
  const RoutePage({super.key, required this.route});

  final SavedRoute route;

  @override
  State<RoutePage> createState() => _RoutePageState();
}

class _RoutePageState extends State<RoutePage> {
  late Future<List<Attempt>> _attempts = attemptsOf(widget.route.id);
  bool _byTime = true; // fastest first, else newest first
  late String _name = widget.route.name;

  Future<void> _rename() async {
    // No controller: disposing one here would break the dialog's closing animation.
    var typed = _name;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename route'),
        content: TextFormField(
          initialValue: _name,
          onChanged: (v) => typed = v,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          inputFormatters: [LengthLimitingTextInputFormatter(maxRouteName)],
          onFieldSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, typed),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name == null || name.trim().isEmpty) return;
    await renameRoute(widget.route.id, name);
    if (mounted) setState(() => _name = name.trim());
  }

  Future<void> _preview() async {
    final points = await routePoints(widget.route.id);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RunPage(
          route: points,
          dummy: true,
          elevationGain: widget.route.elevationGain,
          previewOnly: true,
          metres: widget.route.metres,
        ),
      ),
    );
  }

  /// Opens [page]; a race from it may have saved an attempt, so reload them after.
  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (!mounted) return;
    setState(() {
      _attempts = attemptsOf(widget.route.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final gain = route.elevationGain;
    final muted = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(color: Colors.white60);
    return Scaffold(
      appBar: AppBar(backgroundColor: Colors.transparent),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header and attempts scroll together, so short (landscape) screens still show them.
                  Expanded(
                    child: FutureBuilder(
                      future: _attempts,
                      builder: (context, snapshot) {
                        final attempts = [...?snapshot.data]
                          ..sort(
                            (a, b) => _byTime
                                ? a.time.compareTo(b.time)
                                : b.ranAt.compareTo(a.ranAt),
                          );
                        return ListView(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Flexible(
                                  child: Text(
                                    _name,
                                    textAlign: TextAlign.center,
                                    style: neonText(30),
                                    // Names from before [maxRouteName] can be longer.
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                IconButton(
                                  onPressed: _rename,
                                  icon: const Icon(Icons.edit),
                                  tooltip: 'Rename',
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${formatKm(route.metres)} · ${gain == null ? 'no elevation data' : '${gain.round()} m climb'}',
                              textAlign: TextAlign.center,
                              style: muted,
                            ),
                            const SizedBox(height: 24),
                            Text(
                              'Attempts',
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            Center(
                              child: SegmentedButton<bool>(
                                segments: const [
                                  ButtonSegment(
                                    value: true,
                                    label: Text('Time'),
                                  ),
                                  ButtonSegment(
                                    value: false,
                                    label: Text('Date'),
                                  ),
                                ],
                                selected: {_byTime},
                                onSelectionChanged: (s) =>
                                    setState(() => _byTime = s.single),
                                showSelectedIcon: false,
                                style: neonSegments,
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (snapshot.hasError)
                              Text(
                                "Couldn't load the attempts",
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              )
                            else if (!snapshot.hasData)
                              const Center(child: CircularProgressIndicator())
                            else
                              for (final a in attempts) _attemptTile(a, muted),
                          ],
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => _open(
                      UploadPage(routeId: widget.route.id, routeName: _name),
                    ),
                    icon: const Icon(Icons.directions_run),
                    label: const Text('Race the ghost'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(56),
                      textStyle: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _preview,
                    icon: const Icon(Icons.map),
                    label: const Text('Preview route'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: neon,
                      side: const BorderSide(color: neon, width: 2),
                      minimumSize: const Size.fromHeight(56),
                      textStyle: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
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

  /// The time (green if it beat the ghost, red if not, white for the GPX's own run),
  /// when, its pace and what it raced.
  Widget _attemptTile(Attempt a, TextStyle? muted) {
    final color = a.original
        ? Colors.white
        : a.won
        ? neon
        : Theme.of(context).colorScheme.error;
    final details = [
      formatDate(a.ranAt),
      formatPace(a.time, a.metres),
      if (a.original)
        'Original run'
      else
        'vs ${a.pace.isEmpty ? 'original pace' : '${a.pace} ghost'}',
      if (a.dummy) 'Dummy',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          title: Text(
            formatDuration(a.time),
            style: neonText(22).copyWith(
              color: color,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          subtitle: Text(details.join(' · '), style: muted),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _open(
            ResultsPage(
              attempt: a,
              onRace: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => UploadPage(
                    routeId: widget.route.id,
                    routeName: _name,
                    replay: a,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
