import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui/design.dart';
import 'ui/home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks([TrailDesign.fontFamily], text);
  });
  runApp(const TrailApp());
}

class TrailApp extends StatelessWidget {
  const TrailApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Trail Offline',
    debugShowCheckedModeBanner: false,
    theme: TrailDesign.theme(Brightness.light),
    darkTheme: TrailDesign.theme(Brightness.dark),
    home: const TrailHome(),
  );
}
