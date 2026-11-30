import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';

import '../core/gpx.dart';
import '../core/tile_math.dart';
import '../core/trail.dart';
import '../data/maps.dart';
import '../data/pro.dart';
import '../data/recording_draft.dart';
import '../data/trails.dart';
import 'design.dart';
import 'map_view.dart';
import 'sheets.dart';

class TrailHome extends StatefulWidget {
  const TrailHome({
    super.key,
    this.tileStore,
    this.recordingDraftStore,
    this.library,
    this.gps,
  });

  final TileStore? tileStore;
  final RecordingDraftStore? recordingDraftStore;
  final TrailLibrary? library;
  final GpsRecorder? gps;

  @override
  State<TrailHome> createState() => _TrailHomeState();
}

class _TrailHomeState extends State<TrailHome> {
  late final _gps = widget.gps ?? GpsRecorder();
  late final _tiles = widget.tileStore ?? TileStore();
  late final _draftStore = widget.recordingDraftStore ?? RecordingDraftStore();
  late final _library = widget.library ?? TrailLibrary();
  final _elevations = Elevations();
  final _pro = ProAccess();
  final _map = MapController();
  final _mapKey = GlobalKey();
  final _plan = <LatLng>[];
  final _trailSubtitles = Expando<String>();
  late final Future<bool> _libraryLoaded;
  late final Future<void> _draftLoaded;
  List<Trail> _trails = [];
  List<OfflineRegion> _regions = [];
  MapStyle _style = MapStyle.topo;
  Trail? _trail;
  Trail? _pendingRecording;
  RecordingDraft? _recoveredRecording;
  String? _recordingName;
  Timer? _clock;
  OfflineRegion? _activeRegion;
  int _page = 0;
  int _revision = 0;
  bool _ready = false;
  bool _cacheOnly = false;
  bool _selecting = false;
  bool _planning = false;
  bool _savingPlan = false;
  bool _starting = false;
  bool _finishing = false;
  bool _savingRecording = false;
  int _checkpointsInFlight = 0;
  (RecordingState, int, int)? _lastCheckpoint;
  bool _draftWarningShown = false;

  bool get _recording => _gps.state != RecordingState.idle;

  @override
  void initState() {
    super.initState();
    _gps.addListener(_refresh);
    _pro.addListener(_refresh);
    _libraryLoaded = _loadLibrary();
    _draftLoaded = _restoreRecording();
    unawaited(_load());
  }

  Future<void> _restoreRecording() async {
    try {
      final draft = await _draftStore.load();
      if (!mounted || draft == null) return;
      if (draft.state == RecordingState.idle &&
          await _libraryLoaded &&
          _trails.any(
            (trail) =>
                jsonEncode(trail.toJson()) == jsonEncode(draft.trail.toJson()),
          )) {
        await _draftStore.clear();
        return;
      }
      if (mounted) setState(() => _recoveredRecording = draft);
    } catch (_) {
      _draftWarningShown = true;
      _message(
        'Could not restore the previous recording. Recovery may be unavailable.',
      );
    }
  }

  String _newRecordingName() {
    final date = DateTime.now();
    return 'Trail · ${date.month}/${date.day}';
  }

  Future<bool> _writeDraft(RecordingDraft draft) async {
    try {
      await _draftStore.save(draft);
      return true;
    } catch (_) {
      if (!_draftWarningShown) {
        _draftWarningShown = true;
        _message(
          'Could not back up this recording. Finish and save before closing the app.',
        );
      }
      return false;
    }
  }

  Future<void> _checkpointRecording({bool force = false}) async {
    if (!_recording || _finishing || (_checkpointsInFlight > 0 && !force)) {
      return;
    }
    final key = (_gps.state, _gps.contentRevision, _gps.elapsed.inMilliseconds);
    if (key == _lastCheckpoint && _checkpointsInFlight == 0) return;
    final trail = _gps.snapshot(_recordingName ?? _newRecordingName());
    if (trail.points.isEmpty && trail.waypoints.isEmpty) return;
    _checkpointsInFlight++;
    try {
      if (await _writeDraft(RecordingDraft(trail, _gps.state))) {
        _lastCheckpoint = key;
      }
    } finally {
      _checkpointsInFlight--;
    }
  }

  Future<bool> _loadLibrary() async {
    try {
      final trails = await _library.load();
      if (mounted) setState(() => _trails = trails);
      return true;
    } catch (_) {
      _message('Could not load your saved trails.');
      return false;
    }
  }

  Future<void> _load() async {
    try {
      final regions = await _tiles.regions();
      if (mounted) setState(() => _regions = regions);
    } catch (_) {
      _message('Could not load your downloaded maps.');
    }
    try {
      await _gps.follow(requestPermission: false);
    } catch (_) {}
    try {
      await _pro.load();
    } catch (_) {
      _message('The store is temporarily unavailable.');
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _error(Object error) =>
      error is StateError ? error.message : error.toString();

  @override
  void dispose() {
    _clock?.cancel();
    _gps.dispose();
    _pro.dispose();
    _map.dispose();
    super.dispose();
  }

  void _locate() async {
    try {
      if (_gps.position == null) await _gps.follow();
      final fix = _gps.position;
      if (fix != null && _ready) {
        _map.move(
          LatLng(fix.latitude, fix.longitude),
          _map.camera.zoom.clamp(13, 19),
        );
      } else {
        _message('Waiting for a GPS fix. Try again outdoors.');
      }
    } catch (e) {
      _message(_error(e));
    }
  }

  Future<void> _start({RecordingDraft? recovered}) async {
    if (_pendingRecording != null || _finishing || _starting) return;
    setState(() => _starting = true);
    try {
      await _draftLoaded;
      if (!mounted || _recoveredRecording != recovered) return;
      _recordingName = recovered?.trail.name ?? _newRecordingName();
      await _gps.start(recovered: recovered?.trail);
      if (!mounted) return;
      setState(() {
        _recoveredRecording = null;
        _trail = null;
        _plan.clear();
        _planning = false;
      });
      _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
        _refresh();
        if (timer.tick.isEven) unawaited(_checkpointRecording());
      });
      unawaited(_checkpointRecording(force: true));
    } catch (e) {
      _message(_error(e));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _stop() async {
    if (_finishing) return;
    setState(() => _finishing = true);
    _clock?.cancel();
    try {
      final trail = await _gps.stop(_recordingName ?? _newRecordingName());
      if (trail.points.isEmpty && trail.waypoints.isEmpty) {
        _message('No GPS points were recorded.');
        return;
      }
      if (!mounted) return;
      await _finishRecording(trail);
    } catch (e) {
      _message(_error(e));
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  Future<void> _finishRecording(Trail trail) async {
    setState(() {
      _recoveredRecording = null;
      _trail = trail;
      _pendingRecording = trail;
    });
    final backup = _writeDraft(RecordingDraft(trail, RecordingState.idle));
    await _saveRecording(backup: backup);
  }

  Future<void> _saveRecording({Future<bool>? backup}) async {
    final trail = _pendingRecording;
    if (trail == null || _savingRecording) return;
    setState(() => _savingRecording = true);
    try {
      await backup;
      await _save(trail);
      try {
        await _draftStore.clear();
      } catch (_) {
        _message(
          'Recording saved, but its recovery copy could not be cleared.',
        );
      }
      if (!mounted) return;
      setState(() => _pendingRecording = null);
      await _details(trail);
    } catch (e) {
      _message('Recording not saved: ${_error(e)}');
    } finally {
      if (mounted) setState(() => _savingRecording = false);
    }
  }

  Future<void> _save(Trail trail) async {
    if (!await _libraryLoaded) {
      throw StateError(
        'Your saved trails could not be loaded. Restart the app before saving.',
      );
    }
    final next = [trail, ..._trails];
    await _library.save(next);
    if (mounted) setState(() => _trails = next);
  }

  Future<void> _waypoint() async {
    if (_gps.position == null) {
      _message('Wait for a GPS fix first.');
      return;
    }
    final result = await showModalBottomSheet<({String name, String? image})>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const WaypointSheet(),
    );
    if (!mounted || result == null || !_recording) return;
    try {
      final path = result.image != null
          ? await _library.keepPhoto(result.image!)
          : null;
      if (_recording) {
        _gps.waypoint(result.name, path);
        unawaited(_checkpointRecording(force: true));
      }
    } catch (e) {
      _message(_error(e));
    }
  }

  Future<void> _import() async {
    try {
      final files = await FilePicker.pickFiles(dialogTitle: 'Open a GPX track');
      final selected = files.firstOrNull;
      if (selected == null) return;
      if (!selected.name.toLowerCase().endsWith('.gpx')) {
        throw const FormatException('Choose a .gpx file.');
      }
      final length = await selected.length();
      if (length != null && length > 20 * 1024 * 1024) {
        throw const FormatException('Choose a GPX file smaller than 20 MB.');
      }
      final value = await selected.readAsBytes();
      final trail = Gpx.parseBytes(
        value,
        fallbackName: selected.name.substring(0, selected.name.length - 4),
      );
      await _save(trail);
      if (!mounted) return;
      if (!_recording) _showTrail(trail);
      await _details(trail);
    } catch (e) {
      _message(_error(e));
    }
  }

  Future<void> _export(Trail trail) async {
    try {
      final box = context.findRenderObject() as RenderBox?;
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              utf8.encode(Gpx.write(trail)),
              mimeType: 'application/gpx+xml',
            ),
          ],
          fileNameOverrides: [
            '${trail.name.replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '-')}.gpx',
          ],
          sharePositionOrigin: box == null
              ? null
              : box.localToGlobal(Offset.zero) & box.size,
        ),
      );
    } catch (e) {
      _message(_error(e));
    }
  }

  void _showTrail(Trail trail) {
    final points = [
      ...trail.points,
      ...trail.waypoints,
    ].map((p) => p.position).toList();
    if (_recording || points.isEmpty) return;
    setState(() {
      _trail = trail;
      _planning = false;
      _selecting = false;
      _plan.clear();
      _page = 0;
    });
    if (!_ready) return;
    if (points.length == 1) {
      _map.move(points.single, 14);
    } else {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding: const EdgeInsets.all(65),
          minZoom: _offlineZoomFloor,
          maxZoom: 16,
        ),
      );
    }
  }

  Future<void> _details(Trail trail) async {
    final action = await showModalBottomSheet<TrailAction>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TrailDetails(trail: trail, canShow: !_recording),
    );
    if (!mounted) return;
    switch (action) {
      case TrailAction.map:
        _showTrail(trail);
      case TrailAction.share:
        await _export(trail);
      case TrailAction.download:
        final points = [
          ...trail.points,
          ...trail.waypoints,
        ].map((p) => p.position);
        if (points.isNotEmpty) {
          await _download(TileBounds.around(points), trail.name, 12);
        }
      case null:
        break;
    }
  }

  Future<void> _savePlan() async {
    if (_plan.length < 2 || _savingPlan) return;
    setState(() => _savingPlan = true);
    try {
      final positions = List<LatLng>.of(_plan);
      List<TrailPoint> points;
      try {
        points = await _elevations.fill(positions);
      } catch (_) {
        points = positions.map(TrailPoint.new).toList();
      }
      if (points.any((point) => point.elevation == null)) {
        _message(
          'Some elevation data is unavailable; your route can still be saved.',
        );
      }
      final trail = Trail(
        name: 'Planned route ${_trails.length + 1}',
        segments: [points],
      );
      if (!mounted) return;
      await _save(trail);
      if (!mounted) return;
      _showTrail(trail);
      await _details(trail);
    } catch (e) {
      _message(_error(e));
    } finally {
      if (mounted) setState(() => _savingPlan = false);
    }
  }

  void _tapMap(LatLng point) {
    if (_planning && !_selecting && !_savingPlan && _plan.length < 60) {
      setState(() => _plan.add(point));
    }
  }

  void _selectArea() => setState(() {
    _page = 0;
    _selecting = true;
  });

  double get _offlineZoomFloor =>
      minimumMapZoom(_cacheOnly ? _activeRegion?.minZoom : null);

  void _cancelAreaSelection() {
    if (_ready && _map.camera.zoom < _offlineZoomFloor) {
      _map.move(_map.camera.center, _offlineZoomFloor);
    }
    setState(() => _selecting = false);
  }

  Future<void> _areaFromMap() async {
    if (!_ready) return;
    final box = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final size = box.size;
    final camera = _map.camera;
    final northWest = camera.screenOffsetToLatLng(
      Offset(size.width * .14, size.height * .29),
    );
    final southEast = camera.screenOffsetToLatLng(
      Offset(size.width * .86, size.height * .71),
    );
    final bounds = TileBounds(
      southEast.latitude,
      northWest.longitude,
      northWest.latitude,
      southEast.longitude,
    );
    await _download(
      bounds,
      'Trail area ${_regions.length + 1}',
      camera.zoom.round(),
    );
  }

  Future<void> _download(TileBounds bounds, String name, int zoom) async {
    final result = await showModalBottomSheet<OfflineRegion>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      isDismissible: false,
      enableDrag: false,
      builder: (context) => DownloadSheet(
        store: _tiles,
        bounds: bounds,
        name: name,
        zoom: zoom,
        pro: _pro,
        freeUsed: _regions.isNotEmpty,
        upgrade: () => _paywall(),
      ),
    );
    if (!mounted || result == null) return;
    final regions = await _tiles.regions();
    if (!mounted) return;
    setState(() => _regions = regions);
    _openRegion(result, keepPlan: true);
    _message('${result.name} saved for offline use.');
  }

  void _openRegion(OfflineRegion region, {bool keepPlan = false}) {
    setState(() {
      _page = 0;
      _selecting = false;
      if (!keepPlan) {
        _planning = false;
        _plan.clear();
      }
      _cacheOnly = true;
      _style = MapStyle.usgs;
      _activeRegion = region;
      _revision++;
    });
    if (_ready) {
      final zoom = region.maxZoom + 1.4;
      if (zoom < _map.camera.minZoom!) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _activeRegion == region && !_selecting) {
            _map.move(region.bounds.center, zoom);
          }
        });
      } else {
        _map.move(region.bounds.center, zoom);
      }
    }
  }

  Future<void> _deleteRegion(OfflineRegion region) async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${region.name}?'),
        content: const Text(
          'The saved map tiles for this area will be removed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (remove != true) return;
    try {
      await _tiles.delete(region.id);
      final regions = await _tiles.regions();
      if (mounted) {
        setState(() {
          _regions = regions;
          _revision++;
          if (_activeRegion?.id == region.id) {
            _activeRegion = null;
            _cacheOnly = false;
          }
        });
      }
    } catch (e) {
      _message(_error(e));
    }
  }

  Future<void> _layerSheet() async {
    final selected = await showModalBottomSheet<MapStyle>(
      context: context,
      showDragHandle: true,
      builder: (context) => LayerSheet(selected: _style, pro: _pro.enabled),
    );
    if (selected == null || !mounted) return;
    if (selected.premium && !_pro.enabled) {
      await _paywall();
    } else {
      setState(() {
        _style = selected;
        _cacheOnly = false;
        _activeRegion = null;
      });
    }
  }

  Future<void> _paywall() async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => ProSheet(pro: _pro),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final renderedStyle = _selecting
        ? MapStyle.usgs
        : _style.premium && !_pro.enabled
        ? MapStyle.topo
        : _style;
    final renderOffline = _cacheOnly && !_selecting;
    final trail = _recording
        ? _gps.snapshot('Current recording')
        : _trail ?? _pendingRecording ?? _recoveredRecording?.trail;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(19, 8, 19, 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: colors.primary,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      Icons.terrain_rounded,
                      color: colors.onPrimary,
                      size: 23,
                    ),
                  ),
                  const SizedBox(width: 11),
                  const Expanded(
                    child: Text(
                      'Trail Offline',
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -.9,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: _paywall,
                    icon: const Icon(CupertinoIcons.sparkles, size: 16),
                    label: const Text('Pro'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 37),
                      padding: const EdgeInsets.symmetric(horizontal: 13),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: IndexedStack(
                index: _page,
                children: [
                  Column(
                    children: [
                      Expanded(
                        child: Stack(
                          key: _mapKey,
                          children: [
                            TrailMap(
                              controller: _map,
                              style: renderedStyle,
                              store: _tiles,
                              revision: _revision,
                              cacheOnly: renderOffline,
                              offlineMaxZoom: _activeRegion?.maxZoom,
                              offlineMinZoom: _activeRegion?.minZoom,
                              onReady: () => _ready = true,
                              onTap: _tapMap,
                              position: _gps.position,
                              trail: trail,
                              planning: _planning && !_selecting,
                              plan: _selecting ? const [] : _plan,
                              selecting: _selecting,
                            ),
                            Positioned(
                              top: 13,
                              left: 13,
                              child: Panel(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 9,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      renderOffline
                                          ? CupertinoIcons
                                                .check_mark_circled_solid
                                          : Icons.public,
                                      size: 16,
                                      color: colors.primary,
                                    ),
                                    const SizedBox(width: 7),
                                    Text(
                                      renderOffline
                                          ? 'OFFLINE MAP'
                                          : renderedStyle.label.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        letterSpacing: 1.35,
                                        fontWeight: FontWeight.w800,
                                        color: colors.primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Positioned(
                              top: 13,
                              right: 13,
                              child: Panel(
                                padding: const EdgeInsets.all(2),
                                child: Column(
                                  children: [
                                    IconButton(
                                      tooltip: 'Map layers',
                                      onPressed: _selecting
                                          ? null
                                          : _layerSheet,
                                      icon: const Icon(
                                        CupertinoIcons.square_stack,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Center on GPS',
                                      onPressed: _locate,
                                      icon: const Icon(CupertinoIcons.location),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(13, 9, 13, 1),
                        child: _mapPanel(trail),
                      ),
                    ],
                  ),
                  _libraryPage(),
                  _downloadsPage(),
                ],
              ),
            ),
            NavigationBar(
              selectedIndex: _page,
              onDestinationSelected: (index) => setState(() => _page = index),
              backgroundColor: Theme.of(context).scaffoldBackgroundColor,
              height: 64,
              destinations: const [
                NavigationDestination(
                  icon: Icon(CupertinoIcons.map),
                  label: 'Explore',
                ),
                NavigationDestination(
                  icon: Icon(CupertinoIcons.book),
                  label: 'Trails',
                ),
                NavigationDestination(
                  icon: Icon(CupertinoIcons.arrow_down_circle),
                  label: 'Offline',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _mapPanel(Trail? trail) {
    final fix = _gps.position;
    final colors = Theme.of(context).colorScheme;
    final String? gps = fix == null
        ? null
        : '${fix.latitude.toStringAsFixed(4)}°, ${fix.longitude.toStringAsFixed(4)}°  •  ${fix.altitude.round()} m'
              '${fix.heading.isFinite && fix.heading >= 0 ? '  •  ${fix.heading.round()}°' : ''}';
    final Widget body;
    final pendingRecording = _pendingRecording;
    final recoveredRecording = _recoveredRecording;
    if (_selecting) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Frame your offline area',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const Text('Pan or zoom to fit the area inside the frame.'),
          const SizedBox(height: 9),
          Row(
            children: [
              TextButton(
                onPressed: _cancelAreaSelection,
                child: const Text('Cancel'),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _areaFromMap,
                icon: const Icon(CupertinoIcons.arrow_down_circle),
                label: const Text('Choose zoom'),
              ),
            ],
          ),
        ],
      );
    } else if (pendingRecording != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            pendingRecording.name,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          const Text('This recording has not been saved yet.'),
          Wrap(
            spacing: 7,
            children: [
              FilledButton(
                onPressed: _savingRecording ? null : _saveRecording,
                child: const Text('Retry save'),
              ),
              TextButton(
                onPressed: _savingRecording
                    ? null
                    : () => _export(pendingRecording),
                child: const Text('Export GPX'),
              ),
            ],
          ),
        ],
      );
    } else if (recoveredRecording != null) {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Recovered recording',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          Text(
            recoveredRecording.state == RecordingState.paused
                ? 'This recording was paused.'
                : recoveredRecording.trail.name,
          ),
          Wrap(
            spacing: 7,
            children: [
              if (recoveredRecording.state != RecordingState.idle)
                FilledButton(
                  onPressed: _starting
                      ? null
                      : () => _start(recovered: recoveredRecording),
                  child: const Text('Resume recording'),
                ),
              TextButton(
                onPressed: _starting
                    ? null
                    : () => _finishRecording(recoveredRecording.trail),
                child: const Text('Save recovered track'),
              ),
            ],
          ),
        ],
      );
    } else if (_planning) {
      final count = _plan.length;
      final distance = TrailStats.of(
        Trail(name: '', segments: [_plan.map(TrailPoint.new).toList()]),
      ).distance;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Plan a route',
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
          ),
          Text(
            count == 0
                ? 'Tap the map to add route points.'
                : '$count points  •  ${(distance / 1000).toStringAsFixed(2)} km',
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              IconButton(
                tooltip: 'Cancel plan',
                onPressed: _savingPlan
                    ? null
                    : () => setState(() {
                        _plan.clear();
                        _planning = false;
                      }),
                icon: const Icon(Icons.close),
              ),
              IconButton(
                tooltip: 'Undo last point',
                onPressed: count == 0 || _savingPlan
                    ? null
                    : () => setState(_plan.removeLast),
                icon: const Icon(Icons.undo),
              ),
              const Spacer(),
              FilledButton(
                onPressed: count < 2 || _savingPlan ? null : _savePlan,
                child: Text(_savingPlan ? 'Loading elevation…' : 'Save route'),
              ),
            ],
          ),
        ],
      );
    } else if (_recording && trail != null) {
      final stats = TrailStats.of(trail);
      final paused = _gps.state == RecordingState.paused;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            paused ? 'PAUSED' : '● RECORDING',
            style: const TextStyle(
              color: TrailDesign.live,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.4,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            '${(stats.distance / 1000).toStringAsFixed(2)} km  ·  ${durationLabel(stats.duration)}  ·  ↑ ${stats.ascent.round()} m',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          if (gps != null)
            Text(
              gps,
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 11),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              IconButton(
                tooltip: 'Add waypoint',
                onPressed: _waypoint,
                icon: const Icon(CupertinoIcons.flag),
              ),
              TextButton.icon(
                onPressed: () {
                  _gps.togglePause();
                  unawaited(_checkpointRecording(force: true));
                },
                icon: Icon(paused ? CupertinoIcons.play : CupertinoIcons.pause),
                label: Text(paused ? 'Resume' : 'Pause'),
              ),
              const Spacer(),
              FilledButton.icon(
                onPressed: _finishing ? null : _stop,
                icon: const Icon(CupertinoIcons.stop_fill, size: 15),
                label: const Text('Finish'),
              ),
            ],
          ),
        ],
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _cacheOnly ? 'SAVED TO THIS DEVICE' : 'FIELD MAP',
            style: TextStyle(
              color: colors.primary,
              letterSpacing: 1.6,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            _activeRegion?.name ?? _trail?.name ?? 'Explore the terrain',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 23,
              letterSpacing: -.6,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            gps ??
                (_cacheOnly
                    ? 'Tiles are loaded from your device.'
                    : 'Plan a route or start a GPS track.'),
            style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _starting ? null : _start,
                  icon: const Icon(Icons.fiber_manual_record, size: 15),
                  label: const Text('Record'),
                ),
              ),
              const SizedBox(width: 7),
              FilledButton.tonalIcon(
                onPressed: () => setState(() {
                  _plan.clear();
                  _trail = null;
                  _planning = true;
                }),
                icon: const Icon(Icons.route_rounded, size: 19),
                label: const Text('Plan'),
              ),
              IconButton(
                tooltip: 'Select offline area',
                onPressed: _selectArea,
                icon: const Icon(CupertinoIcons.arrow_down_circle),
              ),
            ],
          ),
        ],
      );
    }
    return Panel(child: body);
  }

  Widget _libraryPage() => _listPage(
    eyebrow: 'YOUR OUTDOOR HISTORY',
    title: 'Trails',
    subtitle: 'Recordings, planned routes and GPX files.',
    action: FilledButton.icon(
      onPressed: _import,
      icon: const Icon(CupertinoIcons.arrow_down_doc),
      label: const Text('Import GPX'),
    ),
    children: _trails.isEmpty
        ? [
            _empty(
              CupertinoIcons.location_circle,
              'No trails yet',
              'Record an outing or import a GPX to get started.',
            ),
          ]
        : [
            for (final trail in _trails)
              Panel(
                padding: EdgeInsets.zero,
                child: Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    leading: const Icon(Icons.route_rounded),
                    title: Text(
                      trail.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      _trailSubtitles[trail] ??=
                          '${(TrailStats.of(trail).distance / 1000).toStringAsFixed(2)} km  ·  ${trail.points.length} points',
                    ),
                    trailing: const Icon(
                      CupertinoIcons.chevron_forward,
                      size: 17,
                    ),
                    onTap: () => _details(trail),
                  ),
                ),
              ),
          ],
  );

  Widget _downloadsPage() => _listPage(
    eyebrow: 'READY WITHOUT SIGNAL',
    title: 'Offline maps',
    subtitle: 'Keep a USGS topo map on your device.',
    action: FilledButton.icon(
      onPressed: _selectArea,
      icon: const Icon(CupertinoIcons.plus_circle),
      label: const Text('Select area'),
    ),
    children: _regions.isEmpty
        ? [
            _empty(
              CupertinoIcons.arrow_down_circle,
              'No saved maps',
              'Choose an area and download it before heading out.',
            ),
          ]
        : [
            for (final region in _regions)
              Panel(
                padding: EdgeInsets.zero,
                child: Material(
                  type: MaterialType.transparency,
                  child: ListTile(
                    leading: const Icon(
                      CupertinoIcons.check_mark_circled_solid,
                    ),
                    title: Text(
                      region.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${region.tiles} tiles  ·  ${megabytes(region.bytes)} MB  ·  Zoom ${region.minZoom}–${region.maxZoom}',
                    ),
                    trailing: IconButton(
                      tooltip: 'Delete saved area',
                      icon: const Icon(CupertinoIcons.trash, size: 20),
                      onPressed: () => _deleteRegion(region),
                    ),
                    onTap: () => _openRegion(region),
                  ),
                ),
              ),
          ],
  );

  Widget _empty(IconData icon, String title, String text) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: Theme.of(context).colorScheme.primary, size: 31),
        const SizedBox(height: 9),
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        Text(text),
      ],
    ),
  );

  Widget _listPage({
    required String eyebrow,
    required String title,
    required String subtitle,
    required Widget action,
    required List<Widget> children,
  }) => ListView(
    padding: const EdgeInsets.fromLTRB(18, 24, 18, 16),
    children: [
      Text(
        eyebrow,
        style: TextStyle(
          fontSize: 11,
          letterSpacing: 1.6,
          fontWeight: FontWeight.w800,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
      Text(
        title,
        style: const TextStyle(
          fontSize: 39,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.8,
        ),
      ),
      Text(
        subtitle,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      const SizedBox(height: 17),
      Align(alignment: Alignment.centerLeft, child: action),
      const SizedBox(height: 20),
      for (final child in children) ...[child, const SizedBox(height: 9)],
    ],
  );
}
