import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/tile_math.dart';
import '../core/trail.dart';
import '../data/maps.dart';
import '../data/pro.dart';
import '../data/trails.dart';

String durationLabel(Duration value) {
  final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
  final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
  return value.inHours > 0
      ? '${value.inHours}:$minutes:$seconds'
      : '$minutes:$seconds';
}

String megabytes(int bytes) => (bytes / 1000000).toStringAsFixed(2);

class _Sheet extends StatelessWidget {
  const _Sheet({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        21,
        6,
        21,
        18 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.caption);
  final String title;
  final String caption;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 29,
            fontWeight: FontWeight.w800,
            letterSpacing: -.9,
          ),
        ),
        Text(
          caption,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

class DownloadSheet extends StatefulWidget {
  const DownloadSheet({
    super.key,
    required this.store,
    required this.bounds,
    required this.name,
    required this.zoom,
    required this.pro,
    required this.freeUsed,
    required this.upgrade,
  });
  final TileStore store;
  final TileBounds bounds;
  final String name;
  final int zoom;
  final ProAccess pro;
  final bool freeUsed;
  final VoidCallback upgrade;

  @override
  State<DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<DownloadSheet> {
  late final _name = TextEditingController(text: widget.name);
  late RangeValues _zoom = RangeValues(
    (widget.zoom - 1).clamp(3, 16).toDouble(),
    widget.zoom.clamp(3, 16).toDouble(),
  );
  int? _done;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _download() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name for this area.');
      return;
    }
    setState(() {
      _done = 0;
      _error = null;
    });
    try {
      await widget.store.download(
        name: name,
        bounds: widget.bounds,
        minZoom: _zoom.start.round(),
        maxZoom: _zoom.end.round(),
        pro: widget.pro.enabled,
        onProgress: (done, _) {
          if (mounted) setState(() => _done = done);
        },
      );
      final latest = (await widget.store.regions()).first;
      if (mounted) Navigator.pop(context, latest);
    } catch (e) {
      if (mounted) {
        setState(() {
          _done = null;
          _error = e is StateError
              ? e.message
              : 'Download failed. Check your connection and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.pro,
    builder: (context, _) => _buildSheet(context),
  );

  Widget _buildSheet(BuildContext context) {
    final bounds = widget.bounds;
    final tiles = bounds.count(_zoom.start.round(), _zoom.end.round());
    final upgrade =
        !widget.pro.enabled && (widget.freeUsed || tiles > TileStore.freeTiles);
    final tooLarge = tiles > TileStore.maxTiles;
    return PopScope(
      canPop: _done == null,
      child: _Sheet(
        children: [
          const _Heading(
            'Save offline area',
            'USGS Topo • contours, relief and trails',
          ),
          TextField(
            controller: _name,
            enabled: _done == null,
            maxLength: 60,
            decoration: const InputDecoration(
              labelText: 'Area name',
              counterText: '',
            ),
          ),
          const SizedBox(height: 13),
          Text(
            'Zoom ${_zoom.start.round()}–${_zoom.end.round()}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          RangeSlider(
            min: 3,
            max: 16,
            divisions: 13,
            values: _zoom,
            labels: RangeLabels(
              '${_zoom.start.round()}',
              '${_zoom.end.round()}',
            ),
            onChanged: _done != null
                ? null
                : (value) => setState(() => _zoom = value),
          ),
          Text(
            '$tiles tiles  ·  approx. ${megabytes(tiles * TileStore.estimatedTileBytes)} MB',
          ),
          Text(
            'SW ${bounds.south.toStringAsFixed(3)}, ${bounds.west.toStringAsFixed(3)}  •  NE ${bounds.north.toStringAsFixed(3)}, ${bounds.east.toStringAsFixed(3)}',
            style: TextStyle(
              fontSize: 10,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          if (_done case final done?) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(value: done / tiles),
            Text('Saving $done of $tiles tiles…'),
          ],
          if (_error != null)
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          if (tooLarge)
            const Text(
              'This is too many tiles. Choose a smaller area or lower maximum zoom.',
            )
          else if (upgrade)
            const Text('Free includes one area of up to 120 tiles.'),
          const SizedBox(height: 15),
          if (upgrade && !tooLarge)
            FilledButton(
              onPressed: _done == null ? widget.upgrade : null,
              child: const Text('See Trail Pro'),
            )
          else
            FilledButton.icon(
              onPressed: tooLarge || _done != null ? null : _download,
              icon: const Icon(CupertinoIcons.arrow_down_circle),
              label: const Text('Download map'),
            ),
          TextButton(
            onPressed: _done != null ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}

class LayerSheet extends StatelessWidget {
  const LayerSheet({super.key, required this.selected, required this.pro});
  final MapStyle selected;
  final bool pro;

  @override
  Widget build(BuildContext context) => _Sheet(
    children: [
      const _Heading('Map layers', 'Pick the detail you want to see.'),
      for (final style in MapStyle.values)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(switch (style) {
            MapStyle.topo => Icons.terrain,
            MapStyle.usgs => CupertinoIcons.arrow_down_circle,
            MapStyle.streets => CupertinoIcons.map,
            MapStyle.hillshade => CupertinoIcons.sun_haze,
            MapStyle.satellite => CupertinoIcons.globe,
          }),
          title: Text(
            style.label,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          trailing: style.premium && !pro
              ? const Icon(CupertinoIcons.lock, size: 19)
              : style == selected
              ? const Icon(CupertinoIcons.check_mark)
              : null,
          onTap: () => Navigator.pop(context, style),
        ),
    ],
  );
}

class ProSheet extends StatelessWidget {
  const ProSheet({super.key, required this.pro});
  final ProAccess pro;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: pro,
    builder: (context, _) => _Sheet(
      children: [
        const _Heading(
          'Trail Pro',
          'A yearly subscription for more time off the grid.',
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(CupertinoIcons.arrow_down_circle),
          title: Text('More offline areas and larger downloads'),
        ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(CupertinoIcons.square_stack),
          title: Text('Satellite and hillshade map layers'),
        ),
        if (pro.notice != null) Text(pro.notice!),
        if (!pro.configured)
          const Text('Purchases are not available in this build.'),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: pro.product == null || pro.enabled
              ? null
              : () async {
                  try {
                    await pro.purchase();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Could not open the store.'),
                        ),
                      );
                    }
                  }
                },
          child: Text(
            pro.enabled
                ? 'Pro is active'
                : 'Subscribe yearly${pro.product == null ? '' : ' · ${pro.product!.price}'}',
          ),
        ),
        TextButton(
          onPressed: pro.configured
              ? () async {
                  try {
                    await pro.restore();
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Could not restore purchases.'),
                        ),
                      );
                    }
                  }
                }
              : null,
          child: const Text('Restore purchases'),
        ),
      ],
    ),
  );
}

class WaypointSheet extends StatefulWidget {
  const WaypointSheet({super.key});

  @override
  State<WaypointSheet> createState() => _WaypointSheetState();
}

class _WaypointSheetState extends State<WaypointSheet> {
  final _name = TextEditingController();
  String? _image;
  bool _picking = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _choosePhoto() async {
    setState(() => _picking = true);
    try {
      final picture = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
      );
      if (mounted && picture != null) setState(() => _image = picture.path);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not open photos.')));
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Sheet(
    children: [
      const SizedBox(height: 16),
      const _Heading(
        'Add waypoint',
        'Pin a spot at your current GPS location.',
      ),
      TextField(
        controller: _name,
        maxLength: 60,
        decoration: const InputDecoration(labelText: 'Name', counterText: ''),
      ),
      TextButton.icon(
        onPressed: _picking ? null : _choosePhoto,
        icon: const Icon(CupertinoIcons.photo),
        label: Text(_image == null ? 'Attach photo' : 'Change photo'),
      ),
      FilledButton(
        onPressed: _picking
            ? null
            : () => Navigator.pop(context, (
                name: _name.text.trim().isEmpty
                    ? 'Waypoint'
                    : _name.text.trim(),
                image: _image,
              )),
        child: const Text('Save waypoint'),
      ),
    ],
  );
}

enum TrailAction { map, share, download }

class TrailDetails extends StatelessWidget {
  const TrailDetails({super.key, required this.trail, required this.canShow});
  final Trail trail;
  final bool canShow;

  @override
  Widget build(BuildContext context) {
    final stats = TrailStats.of(trail);
    final series = _profile(trail);
    final colors = Theme.of(context).colorScheme;
    return _Sheet(
      children: [
        _Heading(
          trail.name,
          '${trail.points.length} points  ·  ${trail.waypoints.length} waypoints',
        ),
        Wrap(
          spacing: 10,
          runSpacing: 8,
          children: [
            _stat(
              context,
              'Distance',
              '${(stats.distance / 1000).toStringAsFixed(2)} km',
            ),
            _stat(context, 'Time', durationLabel(stats.duration)),
            _stat(context, 'Ascent', '↑ ${stats.ascent.round()} m'),
            _stat(context, 'Descent', '↓ ${stats.descent.round()} m'),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'Elevation profile',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        if (series.any((s) => s.length >= 2))
          SizedBox(
            height: 92,
            child: CustomPaint(painter: _Profile(series, colors.primary)),
          )
        else
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text('Not enough elevation data.'),
          ),
        for (final waypoint in trail.waypoints)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: waypoint.photoPath == null
                ? const Icon(CupertinoIcons.flag)
                : ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: FutureBuilder<File>(
                      future: TrailLibrary.resolvePhoto(waypoint.photoPath!),
                      builder: (context, snapshot) {
                        final file = snapshot.data;
                        if (file == null) {
                          return const Icon(CupertinoIcons.flag);
                        }
                        return Image.file(
                          file,
                          height: 42,
                          width: 42,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              const Icon(CupertinoIcons.flag),
                        );
                      },
                    ),
                  ),
            title: Text(waypoint.name ?? 'Waypoint'),
          ),
        const SizedBox(height: 8),
        if (canShow)
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, TrailAction.map),
            icon: const Icon(CupertinoIcons.map),
            label: const Text('Show on map'),
          ),
        TextButton.icon(
          onPressed: () => Navigator.pop(context, TrailAction.download),
          icon: const Icon(CupertinoIcons.arrow_down_circle),
          label: const Text('Download region around this route'),
        ),
        TextButton.icon(
          onPressed: () => Navigator.pop(context, TrailAction.share),
          icon: const Icon(CupertinoIcons.share),
          label: const Text('Export GPX'),
        ),
      ],
    );
  }

  Widget _stat(BuildContext context, String name, String value) => Container(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.secondaryContainer,
      borderRadius: BorderRadius.circular(13),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(name, style: const TextStyle(fontSize: 11)),
        Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
      ],
    ),
  );
}

List<List<Offset>> _profile(Trail trail) {
  final result = <List<Offset>>[];
  var distance = 0.0;
  for (final segment in trail.segments) {
    var run = <Offset>[];
    for (var i = 0; i < segment.length; i++) {
      final point = segment[i];
      if (i > 0) {
        distance += TrailStats.of(
          Trail(
            name: '',
            segments: [
              [segment[i - 1], point],
            ],
          ),
        ).distance;
      }
      if (point.elevation case final height?) {
        run.add(Offset(distance, height));
      } else if (run.isNotEmpty) {
        result.add(run);
        run = [];
      }
    }
    if (run.isNotEmpty) result.add(run);
  }
  return result;
}

class _Profile extends CustomPainter {
  _Profile(this.series, this.color);
  final List<List<Offset>> series;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final values = series.expand((run) => run);
    final maxX = values.map((p) => p.dx).reduce(math.max);
    final minY = values.map((p) => p.dy).reduce(math.min);
    final maxY = values.map((p) => p.dy).reduce(math.max);
    final spread = math.max(1, maxY - minY);
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    for (final run in series.where((run) => run.length > 1)) {
      final path = Path();
      for (var i = 0; i < run.length; i++) {
        final x = 3 + run[i].dx / math.max(maxX, 1) * (size.width - 6);
        final y = 12 + (maxY - run[i].dy) / spread * (size.height - 24);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, stroke);
    }
  }

  @override
  bool shouldRepaint(_Profile oldDelegate) =>
      series != oldDelegate.series || color != oldDelegate.color;
}
