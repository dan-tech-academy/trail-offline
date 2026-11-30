import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/trail.dart';

class TrailLibrary {
  static const _photoDirectory = 'waypoints';
  late final _prefs = SharedPreferencesAsync();

  Future<List<Trail>> load() async {
    final raw = await _prefs.getString('trails');
    if (raw == null) return [];
    return (jsonDecode(raw) as List<dynamic>)
        .map((item) => Trail.fromJson(item as Map<String, dynamic>))
        .toList();
  }

  Future<void> save(List<Trail> trails) => _prefs.setString(
    'trails',
    jsonEncode(trails.map((t) => t.toJson()).toList()),
  );

  Future<String> keepPhoto(String path) async {
    final docs = await getApplicationDocumentsDirectory();
    final directory = await Directory('${docs.path}/$_photoDirectory')
        .create(recursive: true);
    final name =
        '${DateTime.now().microsecondsSinceEpoch}-${File(path).uri.pathSegments.last}';
    await File(path).copy('${directory.path}/$name');
    return '$_photoDirectory/$name';
  }

  static Future<File> resolvePhoto(String path) async {
    final file = File(path);
    var relativePath = path;
    if (file.isAbsolute) {
      if (await file.exists()) return file;
      final segments = file.uri.pathSegments;
      if (segments.length < 2 ||
          segments[segments.length - 2] != _photoDirectory ||
          segments.last.isEmpty ||
          segments.last == '.' ||
          segments.last == '..') {
        return file;
      }
      relativePath = '$_photoDirectory/${segments.last}';
    }
    final docs = await getApplicationDocumentsDirectory();
    return File('${docs.path}/$relativePath');
  }
}

class Elevations {
  late final _prefs = SharedPreferencesAsync();

  Future<List<TrailPoint>> fill(List<LatLng> positions) async {
    final cache = <String, double>{};
    final misses = <String, LatLng>{};
    String key(LatLng p) =>
        '${p.latitude.toStringAsFixed(5)},${p.longitude.toStringAsFixed(5)}';
    for (final p in positions) {
      final stored = await _prefs.getDouble('elev:${key(p)}');
      if (stored == null) {
        misses[key(p)] = p;
      } else {
        cache[key(p)] = stored;
      }
    }
    if (misses.isNotEmpty) {
      try {
        await _fetch(misses, cache);
      } catch (_) {
        // Cached elevations remain usable when lookup or caching fails.
      }
    }
    return [for (final p in positions) TrailPoint(p, elevation: cache[key(p)])];
  }

  Future<void> _fetch(
    Map<String, LatLng> misses,
    Map<String, double> cache,
  ) async {
    final uri = Uri.https('api.opentopodata.org', '/v1/srtm90m', {
      'locations': misses.values
          .map((p) => '${p.latitude},${p.longitude}')
          .join('|'),
    });
    final response = await http.get(uri).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw StateError('Elevation service unavailable.');
    }
    final elevations =
        (jsonDecode(response.body) as Map<String, dynamic>)['results']
            as List<dynamic>;
    if (elevations.length != misses.length) {
      throw StateError('Unexpected elevation response.');
    }
    var i = 0;
    for (final k in misses.keys) {
      final height = (elevations[i++] as Map<String, dynamic>)['elevation'];
      if (height is num && height.isFinite) {
        cache[k] = height.toDouble();
        await _prefs.setDouble('elev:$k', height.toDouble());
      }
    }
  }
}

enum RecordingState { idle, recording, paused }

class GpsRecorder extends ChangeNotifier {
  GpsRecorder({GeolocatorPlatform? geolocator})
    : _geolocator = geolocator ?? GeolocatorPlatform.instance;

  final GeolocatorPlatform _geolocator;
  Position? position;
  RecordingState state = RecordingState.idle;
  String? error;
  StreamSubscription<Position>? _stream;
  final _stopwatch = Stopwatch();
  Duration _restoredElapsed = Duration.zero;
  final _segments = <List<TrailPoint>>[];
  final _waypoints = <TrailPoint>[];
  bool _disposed = false;
  int _contentRevision = 0;

  Duration get elapsed => _restoredElapsed + _stopwatch.elapsed;
  int get contentRevision => _contentRevision;

  Future<void> follow({bool requestPermission = true}) async {
    if (!await _geolocator.isLocationServiceEnabled()) {
      throw StateError('Enable location services to get a GPS fix.');
    }
    var permission = await _geolocator.checkPermission();
    if (permission == LocationPermission.denied && requestPermission) {
      permission = await _geolocator.requestPermission();
    }
    if (permission != LocationPermission.always &&
        permission != LocationPermission.whileInUse) {
      if (requestPermission) {
        throw StateError('Location permission is required to use GPS.');
      }
      return;
    }
    if (_disposed) return;
    final previous = _stream;
    _stream = null;
    await previous?.cancel();
    if (_disposed) return;
    final recording = state != RecordingState.idle;
    final settings = defaultTargetPlatform == TargetPlatform.android
        ? AndroidSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            forceLocationManager: true,
            intervalDuration: const Duration(seconds: 1),
            foregroundNotificationConfig: recording
                ? const ForegroundNotificationConfig(
                    notificationTitle: 'Trail Offline',
                    notificationText: 'GPS is active for your trail recording',
                    enableWakeLock: true,
                    setOngoing: true,
                  )
                : null,
          )
        : AppleSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            activityType: ActivityType.fitness,
            allowBackgroundLocationUpdates: recording,
            showBackgroundLocationIndicator: recording,
          );
    _stream = _geolocator
        .getPositionStream(locationSettings: settings)
        .listen(
          (sample) {
            position = sample;
            error = null;
            if (state == RecordingState.recording) {
              final point = _currentPoint()!;
              final segment = _segments.last;
              if (segment.isEmpty || segment.last.position != point.position) {
                segment.add(point);
                _contentRevision++;
              }
            }
            notifyListeners();
          },
          onError: (Object reason) {
            error = reason.toString();
            notifyListeners();
          },
        );
  }

  TrailPoint? _currentPoint({String? name, String? photoPath}) {
    final fix = position;
    return fix == null
        ? null
        : TrailPoint(
            LatLng(fix.latitude, fix.longitude),
            elevation: fix.altitude.isFinite ? fix.altitude : null,
            time: fix.timestamp,
            name: name,
            photoPath: photoPath,
          );
  }

  Future<void> start({Trail? recovered}) async {
    if (state != RecordingState.idle) return;
    _segments
      ..clear()
      ..addAll(recovered?.segments.map((segment) => List.of(segment)) ?? [])
      ..add([]);
    _waypoints
      ..clear()
      ..addAll(recovered?.waypoints ?? []);
    _restoredElapsed = recovered?.elapsed ?? Duration.zero;
    _contentRevision++;
    state = RecordingState.recording;
    try {
      await follow();
    } catch (_) {
      state = RecordingState.idle;
      rethrow;
    }
    _stopwatch
      ..reset()
      ..start();
    if (!_disposed) notifyListeners();
  }

  void togglePause() {
    if (state == RecordingState.recording) {
      _stopwatch.stop();
      state = RecordingState.paused;
    } else if (state == RecordingState.paused) {
      _segments.add([]);
      _stopwatch.start();
      state = RecordingState.recording;
    }
    notifyListeners();
  }

  void waypoint(String name, String? photoPath) {
    final point = _currentPoint(name: name, photoPath: photoPath);
    if (point == null) throw StateError('Wait for a GPS fix first.');
    _waypoints.add(point);
    _contentRevision++;
    notifyListeners();
  }

  Trail snapshot(String name) => Trail(
    name: name,
    segments: [
      for (final s in _segments)
        if (s.isNotEmpty) List.of(s),
    ],
    waypoints: List.of(_waypoints),
    elapsed: elapsed,
  );

  Future<Trail> stop(String name) async {
    state = RecordingState.idle;
    _stopwatch.stop();
    final result = snapshot(name);
    notifyListeners();
    final previous = _stream;
    _stream = null;
    await previous?.cancel();
    try {
      await follow(requestPermission: false);
    } catch (reason) {
      error = reason.toString();
      if (!_disposed) notifyListeners();
    }
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_stream?.cancel());
    super.dispose();
  }
}
