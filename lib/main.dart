import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'src/native.dart';
import 'src/shell.dart';
import 'src/ui.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(_licenses);
  runApp(const PhotoSearchApp());
}

Stream<LicenseEntry> _licenses() async* {
  const files = {
    'Apple MobileCLIP (model weights)': 'assets/licenses/MobileCLIP-LICENSE',
    'PicQuery (ideas and tokenizer data layout)': 'assets/licenses/PicQuery-LICENSE',
    'ONNX Runtime': 'assets/licenses/onnxruntime-LICENSE',
    'InsightFace MobileFaceNet (face model) and ML Kit Face Detection': 'assets/licenses/InsightFace-NOTICE',
    'Heebo font': 'assets/licenses/Heebo-OFL.txt',
    'Gveret Levin font': 'assets/licenses/GveretLevin-OFL.txt',
  };
  for (final e in files.entries) {
    try {
      final text = await rootBundle.loadString(e.value);
      yield LicenseEntryWithLineBreaks([e.key], text);
    } catch (_) {}
  }
  yield const LicenseEntryWithLineBreaks([
    'Google ML Kit Translation',
  ], 'Used under the ML Kit Terms of Service: https://developers.google.com/ml-kit/terms');
}

class PhotoSearchApp extends StatelessWidget {
  const PhotoSearchApp({super.key});

  static final _light = appTheme(Brightness.light);
  static final _dark = appTheme(Brightness.dark);

  @override
  Widget build(BuildContext context) {
    // Made once: a new theme on every change would make the whole app fade
    // between two identical themes, rebuilding every screen on each frame.
    return MaterialApp(
      title: 'חיפוש תמונות',
      debugShowCheckedModeBanner: false,
      locale: const Locale('he'),
      supportedLocales: const [Locale('he'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: _light,
      darkTheme: _dark,
      themeMode: ThemeMode.dark,
      home: const AppShell(),
      // Every touch and scroll, on any screen, lets background work wait.
      builder: (context, child) => Listener(
        onPointerDown: (_) => Native.touched(),
        onPointerMove: (_) => Native.touched(),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (_) {
            Native.touched();
            return false;
          },
          child: child!,
        ),
      ),
    );
  }
}
