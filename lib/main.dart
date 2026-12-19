import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'src/home.dart';
import 'src/model.dart';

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
  };
  for (final e in files.entries) {
    try {
      final text = await rootBundle.loadString(e.value);
      yield LicenseEntryWithLineBreaks([e.key], text);
    } catch (_) {}
  }
  yield const LicenseEntryWithLineBreaks(
    ['Google ML Kit Translation'],
    'Used under the ML Kit Terms of Service: https://developers.google.com/ml-kit/terms',
  );
}

ThemeData _theme(Brightness b) {
  final cs = ColorScheme.fromSeed(
    seedColor: const Color(0xFF3D6BB3),
    brightness: b,
    surface: b == Brightness.dark ? const Color(0xFF111418) : null,
  );
  return ThemeData(
    colorScheme: cs,
    useMaterial3: true,
    scaffoldBackgroundColor: cs.surface,
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: PredictiveBackPageTransitionsBuilder()},
    ),
  );
}

class PhotoSearchApp extends StatelessWidget {
  const PhotoSearchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) => MaterialApp(
        title: 'חיפוש תמונות',
        debugShowCheckedModeBanner: false,
        locale: const Locale('he'),
        supportedLocales: const [Locale('he'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        themeMode: model.themeMode,
        home: const HomePage(),
      ),
    );
  }
}
