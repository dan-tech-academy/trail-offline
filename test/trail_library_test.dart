import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trail_offline/data/trails.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'photos resolve after the application documents directory moves',
    () async {
      final root = await Directory.systemTemp.createTemp('trail_photos');
      addTearDown(() => root.delete(recursive: true));
      final oldDocs = await Directory('${root.path}/old').create();
      var docs = oldDocs;
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => docs.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      final source = await File('${root.path}/mountain pass.jpg')
          .writeAsString('photo');
      final relative = await TrailLibrary().keepPhoto(source.path);
      final absolute = '${oldDocs.path}/$relative';
      expect(File(relative).isAbsolute, isFalse);
      expect((await TrailLibrary.resolvePhoto(absolute)).path, absolute);

      docs = await oldDocs.rename('${root.path}/new');
      expect(await File(absolute).exists(), isFalse);
      for (final saved in [relative, absolute]) {
        final resolved = await TrailLibrary.resolvePhoto(saved);
        expect(resolved.path, '${docs.path}/$relative');
        expect(await resolved.readAsString(), 'photo');
      }
    },
  );
}
