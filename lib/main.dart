import 'package:flutter/material.dart';

import 'ui/design.dart';
import 'ui/home.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
