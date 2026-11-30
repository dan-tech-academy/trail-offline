import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:trail_offline/core/trail.dart';
import 'package:trail_offline/data/recording_draft.dart';
import 'package:trail_offline/data/trails.dart';

class _OfflineRecorder extends GpsRecorder {
  @override
  Future<void> follow({bool requestPermission = true}) async {}
}

void main() {
  test('a new process can recover and finish a paused checkpoint', () async {
    final docs = await Directory.systemTemp.createTemp('trail_recording');
    addTearDown(() => docs.delete(recursive: true));
    RecordingDraftStore open() =>
        RecordingDraftStore(documentsDirectory: () async => docs);

    const first = TrailPoint(LatLng(46.85, -121.75), elevation: 1000);
    final second = TrailPoint(
      const LatLng(46.86, -121.75),
      elevation: 1030,
      time: DateTime.utc(2026, 5, 8),
    );
    const waypoint = TrailPoint(
      LatLng(46.86, -121.75),
      name: 'Camp',
      photoPath: 'waypoints/camp.jpg',
    );
    final active = open();
    expect(await active.load(), isNull);
    await active.save(
      const RecordingDraft(
        Trail(
          name: 'Hike',
          segments: [
            [first],
          ],
        ),
        RecordingState.recording,
      ),
    );
    final paused = Trail(
      name: 'Hike',
      segments: [
        [first, second],
      ],
      waypoints: [waypoint],
      elapsed: const Duration(seconds: 42),
    );
    await active.save(RecordingDraft(paused, RecordingState.paused));
    await File('${docs.path}/recording-draft.json.tmp').writeAsString('{');

    final reopened = open();
    final recovered = (await reopened.load())!;
    expect(recovered.state, RecordingState.paused);
    expect(recovered.trail.toJson(), paused.toJson());

    final recorder = _OfflineRecorder();
    addTearDown(recorder.dispose);
    await recorder.start(recovered: recovered.trail);
    expect(recorder.state, RecordingState.recording);
    expect(recorder.elapsed, greaterThanOrEqualTo(const Duration(seconds: 42)));
    final finished = await recorder.stop(recovered.trail.name);
    expect(finished.toJson()['segments'], paused.toJson()['segments']);
    expect(finished.toJson()['waypoints'], paused.toJson()['waypoints']);
    await reopened.clear();
    expect(await open().load(), isNull);
  });
}
