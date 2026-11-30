import 'dart:convert';

import 'package:latlong2/latlong.dart';
import 'package:xml/xml.dart';

import 'trail.dart';

class Gpx {
  static Trail parseBytes(
    List<int> bytes, {
    String fallbackName = 'Imported GPX',
  }) {
    String text;
    if (bytes.length >= 2 &&
        ((bytes[0] == 0xFF && bytes[1] == 0xFE) ||
            (bytes[0] == 0xFE && bytes[1] == 0xFF))) {
      if (bytes.length.isOdd) {
        throw const FormatException('Incomplete UTF-16 GPX file.');
      }
      final littleEndian = bytes[0] == 0xFF;
      text = String.fromCharCodes([
        for (var i = 2; i < bytes.length; i += 2)
          littleEndian
              ? bytes[i] | (bytes[i + 1] << 8)
              : (bytes[i] << 8) | bytes[i + 1],
      ]);
    } else {
      text = utf8.decode(bytes);
    }
    return parse(text, fallbackName: fallbackName);
  }

  static Trail parse(String source, {String fallbackName = 'Imported GPX'}) {
    final root = XmlDocument.parse(source).rootElement;
    if (root.name.local != 'gpx') {
      throw const FormatException('This file is not a GPX document.');
    }
    String? name;
    final segments = <List<TrailPoint>>[];
    final waypoints = <TrailPoint>[];
    for (final element in root.childElements) {
      switch (element.name.local) {
        case 'metadata':
          name ??= _childText(element, 'name');
        case 'trk':
          name ??= _childText(element, 'name');
          for (final segment in _children(element, 'trkseg')) {
            segments.add(_children(segment, 'trkpt').map(_point).toList());
          }
        case 'rte':
          name ??= _childText(element, 'name');
          segments.add(_children(element, 'rtept').map(_point).toList());
        case 'wpt':
          waypoints.add(_point(element));
      }
    }
    segments.removeWhere((segment) => segment.isEmpty);
    if (segments.isEmpty && waypoints.isEmpty) {
      throw const FormatException('The GPX file has no points.');
    }
    return Trail(
      name: name ?? fallbackName,
      segments: segments,
      waypoints: waypoints,
    );
  }

  static TrailPoint _point(XmlElement element) {
    final lat = double.tryParse(element.getAttribute('lat') ?? '');
    final lon = double.tryParse(element.getAttribute('lon') ?? '');
    if (lat == null ||
        lon == null ||
        !lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 90 ||
        lon.abs() > 180) {
      throw const FormatException('A GPX point has invalid coordinates.');
    }
    final elevation = double.tryParse(_childText(element, 'ele') ?? '');
    return TrailPoint(
      LatLng(lat, lon),
      elevation: elevation?.isFinite == true ? elevation : null,
      time: DateTime.tryParse(_childText(element, 'time') ?? ''),
      name: _childText(element, 'name'),
    );
  }

  static Iterable<XmlElement> _children(XmlElement element, String name) =>
      element.childElements.where((child) => child.name.local == name);

  static String? _childText(XmlElement element, String name) {
    final value = _children(element, name).firstOrNull?.innerText.trim();
    return value == null || value.isEmpty ? null : value;
  }

  static String write(Trail trail) {
    final builder = XmlBuilder();
    void point(String tag, TrailPoint value) {
      builder.element(
        tag,
        attributes: {
          'lat': value.position.latitude.toString(),
          'lon': value.position.longitude.toString(),
        },
        nest: () {
          if (value.elevation case final elevation?) {
            builder.element('ele', nest: elevation.toString());
          }
          if (value.time case final time?) {
            builder.element('time', nest: time.toUtc().toIso8601String());
          }
          if (value.name case final name?) {
            builder.element('name', nest: name);
          }
        },
      );
    }

    builder
      ..processing('xml', 'version="1.0" encoding="UTF-8"')
      ..element(
        'gpx',
        attributes: {
          'xmlns': 'http://www.topografix.com/GPX/1/1',
          'version': '1.1',
          'creator': 'Trail Offline',
        },
        nest: () {
          builder.element(
            'metadata',
            nest: () {
              builder.element('name', nest: trail.name);
            },
          );
          for (final waypoint in trail.waypoints) {
            point('wpt', waypoint);
          }
          if (trail.segments.isNotEmpty) {
            builder.element(
              'trk',
              nest: () {
                builder.element('name', nest: trail.name);
                for (final segment in trail.segments) {
                  builder.element(
                    'trkseg',
                    nest: () {
                      for (final sample in segment) {
                        point('trkpt', sample);
                      }
                    },
                  );
                }
              },
            );
          }
        },
      );
    return builder.buildDocument().toXmlString(pretty: true);
  }
}
