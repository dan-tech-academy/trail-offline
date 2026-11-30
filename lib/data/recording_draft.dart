import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/trail.dart';
import 'trails.dart';

class RecordingDraft {
  const RecordingDraft(this.trail, this.state);

  final Trail trail;
  final RecordingState state;

  factory RecordingDraft.fromJson(Map<String, dynamic> json) => RecordingDraft(
    Trail.fromJson(json['trail'] as Map<String, dynamic>),
    RecordingState.values.byName(json['state'] as String),
  );

  Map<String, Object?> toJson() => {
    'trail': trail.toJson(),
    'state': state.name,
  };
}

class RecordingDraftStore {
  RecordingDraftStore({Future<Directory> Function()? documentsDirectory})
    : _documentsDirectory =
          documentsDirectory ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _documentsDirectory;
  late final Future<File> _file = _documentsDirectory().then(
    (directory) => File('${directory.path}/recording-draft.json'),
  );
  Future<void> _tail = Future.value();

  Future<T> _ordered<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<RecordingDraft?> load() => _ordered(() async {
    final file = await _file;
    if (!await file.exists()) return null;
    return RecordingDraft.fromJson(
      jsonDecode(await file.readAsString()) as Map<String, dynamic>,
    );
  });

  Future<void> save(RecordingDraft draft) => _ordered(() async {
    final file = await _file;
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(draft.toJson()), flush: true);
    await temporary.rename(file.path);
  });

  Future<void> clear() => _ordered(() async {
    final file = await _file;
    if (await file.exists()) await file.delete();
  });
}
