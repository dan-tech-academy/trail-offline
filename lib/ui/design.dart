import 'package:flutter/cupertino.dart'
    show CupertinoTextThemeData, CupertinoThemeData;
import 'package:flutter/material.dart';

class TrailDesign {
  static const radius = 22.0;
  static const gap = 12.0;
  static const canvas = Color(0xFFF4F5F0);
  static const ink = Color(0xFF16241C);
  static const pine = Color(0xFF234C38);
  static const mint = Color(0xFFDDEACC);
  static const muted = Color(0xFF5A665F);
  static const live = Color(0xFFC6383F);
  static const gps = Color(0xFF007AFF);
  static const fontFamily = 'Be Vietnam Pro';

  static ThemeData theme(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors = ColorScheme.fromSeed(seedColor: pine, brightness: brightness)
        .copyWith(
          surface: dark ? const Color(0xFF1C1C1E) : Colors.white,
          onSurface: dark ? const Color(0xFFF2F2F7) : ink,
          onSurfaceVariant: dark ? const Color(0xFFAEAEB2) : muted,
          primary: dark ? mint : pine,
          onPrimary: dark ? ink : Colors.white,
          secondaryContainer: dark ? const Color(0xFF2C4437) : mint,
          onSecondaryContainer: dark ? mint : pine,
        );
    final iosText = CupertinoThemeData(
      brightness: brightness,
      primaryColor: colors.primary,
    ).textTheme;
    TextStyle appFont(TextStyle style) =>
        style.copyWith(fontFamily: fontFamily);
    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      colorScheme: colors,
      cupertinoOverrideTheme: CupertinoThemeData(
        textTheme: CupertinoTextThemeData(
          textStyle: appFont(iosText.textStyle),
          actionTextStyle: appFont(iosText.actionTextStyle),
          actionSmallTextStyle: appFont(iosText.actionSmallTextStyle),
          tabLabelTextStyle: appFont(iosText.tabLabelTextStyle),
          navTitleTextStyle: appFont(iosText.navTitleTextStyle),
          navLargeTitleTextStyle: appFont(iosText.navLargeTitleTextStyle),
          navActionTextStyle: appFont(iosText.navActionTextStyle),
          pickerTextStyle: appFont(iosText.pickerTextStyle),
          dateTimePickerTextStyle: appFont(iosText.dateTimePickerTextStyle),
        ),
      ),
      scaffoldBackgroundColor: dark ? const Color(0xFF121212) : canvas,
      dividerTheme: const DividerThemeData(color: Colors.transparent),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      navigationBarTheme: const NavigationBarThemeData(elevation: 0),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        elevation: 0,
        modalElevation: 0,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: dark ? const Color(0xFF2C2C2E) : canvas,
        border: InputBorder.none,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 47),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}

class Metrics extends StatelessWidget {
  const Metrics(this.items, {super.key});

  final List<(String, String)> items;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 5,
    children: [
      for (final (label, value) in items)
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: Theme.of(context).textTheme.labelSmall),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
    ],
  );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(TrailDesign.radius),
      boxShadow: const [
        BoxShadow(
          color: Color(0x200C2113),
          blurRadius: 22,
          offset: Offset(0, 7),
        ),
      ],
    ),
    child: Padding(padding: padding, child: child),
  );
}
