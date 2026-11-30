import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import '../core/tile_math.dart';

enum MapStyle {
  topo(
    'Topographic',
    '© OpenStreetMap contributors · SRTM · OpenTopoMap (CC BY-SA)',
  ),
  usgs('USGS Offline Topo', 'USGS The National Map'),
  streets('OpenStreetMap', '© OpenStreetMap contributors'),
  hillshade(
    'Hillshade',
    'Esri, Vantor, Airbus DS, USGS, NGA, NASA, CGIAR, N Robinson, NCEAS, NLS, OS, NMA, Geodatastyrelsen, Rijkswaterstaat, GSA, Geoland, FEMA, Intermap, and the GIS User Community',
  ),
  satellite(
    'Satellite',
    'Esri, Vantor, Earthstar Geographics, and the GIS User Community',
  );

  const MapStyle(this.label, this.credit);
  final String label;
  final String credit;

  bool get premium => this == hillshade || this == satellite;

  String get template => switch (this) {
    topo => 'https://tile.opentopomap.org/{z}/{x}/{y}.png',
    usgs => 'https://basemap.nationalmap.gov/arcgis/rest/services/USGSTopo/MapServer/tile/{z}/{y}/{x}',
    streets => 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    hillshade => 'https://services.arcgisonline.com/arcgis/rest/services/Elevation/World_Hillshade/MapServer/tile/{z}/{y}/{x}',
    satellite => 'https://services.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}',
  };

  Uri tileUri(TileId tile) => Uri.parse(
    template
        .replaceAll('{z}', '${tile.z}')
        .replaceAll('{x}', '${tile.x}')
        .replaceAll('{y}', '${tile.y}'),
  );
}

class OfflineRegion {
  const OfflineRegion({
    required this.id,
    required this.name,
    required this.bounds,
    required this.minZoom,
    required this.maxZoom,
    required this.tiles,
    required this.bytes,
  });

  final int id;
  final String name;
  final TileBounds bounds;
  final int minZoom;
  final int maxZoom;
  final int tiles;
  final int bytes;

  factory OfflineRegion.fromRow(Map<String, Object?> row) => OfflineRegion(
    id: row['id'] as int,
    name: row['name'] as String,
    bounds: TileBounds(
      row['south'] as double,
      row['west'] as double,
      row['north'] as double,
      row['east'] as double,
    ),
    minZoom: row['min_zoom'] as int,
    maxZoom: row['max_zoom'] as int,
    tiles: row['tiles'] as int,
    bytes: row['bytes'] as int,
  );
}

class TileStore {
  TileStore();

  static const userAgent =
      'TrailOffline/1.0 (+https://github.com/dan-tech-academy/trail-offline)';
  static const freeTiles = 120;
  static const maxTiles = 1200;
  static const estimatedTileBytes = 40000;
  final _client = http.Client();
  late final Future<Database> _db = _open();
  bool _downloading = false;

  Future<Database> _open() async => openDatabase(
    '${await getDatabasesPath()}/trail_tiles.db',
    version: 1,
    onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
    onCreate: (db, _) async {
      await db.execute('''
        CREATE TABLE regions(
          id INTEGER PRIMARY KEY, name TEXT NOT NULL,
          south REAL NOT NULL, west REAL NOT NULL,
          north REAL NOT NULL, east REAL NOT NULL,
          min_zoom INTEGER NOT NULL, max_zoom INTEGER NOT NULL,
          tiles INTEGER NOT NULL, bytes INTEGER NOT NULL,
          complete INTEGER NOT NULL DEFAULT 0
        )
      ''');
      await db.execute('''
        CREATE TABLE tiles(
          region INTEGER NOT NULL REFERENCES regions(id) ON DELETE CASCADE,
          z INTEGER NOT NULL, x INTEGER NOT NULL, y INTEGER NOT NULL,
          image BLOB NOT NULL, PRIMARY KEY(region, z, x, y)
        )
      ''');
      await db.execute('CREATE INDEX tiles_xyz ON tiles(z, x, y)');
    },
    onOpen: (db) async {
      await db.delete('regions', where: 'complete = 0');
    },
  );

  Future<List<OfflineRegion>> regions() async => [
    for (final row in await (await _db).query(
      'regions',
      where: 'complete = 1',
      orderBy: 'id DESC',
    ))
      OfflineRegion.fromRow(row),
  ];

  Future<void> delete(int id) async {
    await (await _db).delete('regions', where: 'id = ?', whereArgs: [id]);
  }

  Future<Uint8List?> read(TileId tile) async {
    final rows = await (await _db).rawQuery(
      '''
      SELECT image FROM tiles JOIN regions ON regions.id = tiles.region
      WHERE complete = 1 AND z = ? AND x = ? AND y = ? LIMIT 1
    ''',
      [tile.z, tile.x, tile.y],
    );
    return rows.firstOrNull?['image'] as Uint8List?;
  }

  Future<Uint8List> _fetch(TileId tile) async {
    final result = await _client
        .get(MapStyle.usgs.tileUri(tile), headers: {'User-Agent': userAgent})
        .timeout(const Duration(seconds: 15));
    if (result.statusCode != 200 ||
        !(result.headers['content-type']?.startsWith('image/') ?? false)) {
      throw StateError('USGS tile unavailable (HTTP ${result.statusCode}).');
    }
    return result.bodyBytes;
  }

  Future<void> download({
    required String name,
    required TileBounds bounds,
    required int minZoom,
    required int maxZoom,
    required bool pro,
    required void Function(int done, int total) onProgress,
  }) async {
    final count = bounds.count(minZoom, maxZoom);
    if (_downloading || count < 1 || count > maxTiles) {
      throw StateError('Select an area with 1–$maxTiles tiles.');
    }
    _downloading = true;
    Database? db;
    int? region;
    try {
      db = await _db;
      if (!pro && (count > freeTiles || (await regions()).isNotEmpty)) {
        throw StateError(
          'Your free plan includes one area of up to $freeTiles tiles.',
        );
      }
      region = await db.insert('regions', {
        'name': name,
        'south': bounds.south,
        'west': bounds.west,
        'north': bounds.north,
        'east': bounds.east,
        'min_zoom': minZoom,
        'max_zoom': maxZoom,
        'tiles': count,
        'bytes': 0,
      });
      var done = 0;
      var bytes = 0;
      for (final tile in bounds.tiles(minZoom, maxZoom)) {
        final data = await read(tile) ?? await _fetch(tile);
        await db.insert('tiles', {
          'region': region,
          'z': tile.z,
          'x': tile.x,
          'y': tile.y,
          'image': data,
        });
        bytes += data.lengthInBytes;
        onProgress(++done, count);
      }
      await db.update(
        'regions',
        {'complete': 1, 'bytes': bytes},
        where: 'id = ?',
        whereArgs: [region],
      );
    } catch (_) {
      if (db != null && region != null) await delete(region);
      rethrow;
    } finally {
      _downloading = false;
    }
  }
}

class OfflineTileProvider extends TileProvider {
  OfflineTileProvider(this.store, this.revision);

  final TileStore store;
  final int revision;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      _OfflineImage(store, (
        x: coordinates.x,
        y: coordinates.y,
        z: coordinates.z,
      ), revision);
}

class _OfflineImage extends ImageProvider<_OfflineImage> {
  const _OfflineImage(this.store, this.tile, this.revision);
  final TileStore store;
  final TileId tile;
  final int revision;

  @override
  Future<_OfflineImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _OfflineImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    final bytes = await store.read(tile) ?? TileProvider.transparentImage;
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) =>
      other is _OfflineImage &&
      identical(store, other.store) &&
      tile == other.tile &&
      revision == other.revision;

  @override
  int get hashCode => Object.hash(store, tile, revision);
}
