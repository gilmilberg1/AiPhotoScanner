import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show LicenseRegistry, LicenseEntryWithLineBreaks;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'src/engine/api.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 16 << 20;
  LicenseRegistry.addLicense(() async* {
    for (final name in ['CLIP', 'PicQuery']) {
      yield LicenseEntryWithLineBreaks([
        name,
      ], await rootBundle.loadString('assets/$name-LICENSE'));
    }
  });
  runApp(const PhotoSearch());
}

class PhotoSearch extends StatelessWidget {
  const PhotoSearch({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PhotoSearch',
    debugShowCheckedModeBanner: false,
    locale: const Locale('he'),
    supportedLocales: const [Locale('he')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff006961)),
      scaffoldBackgroundColor: const Color(0xfff6f8f7),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(18)),
      ),
    ),
    home: const Home(),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final query = TextEditingController();
  String? folder;
  String status = '', message = '';
  bool busy = false, ready = false, downloading = false, pending = false;
  bool gallery = false, partial = false;
  Scan? scan;
  void source(List data) {
    folder = data[0];
    gallery = data[3];
    partial = data[4];
  }

  Future<void> openGallery() => guard(() async {
    if (await bridge.invokeMethod('gallery', false) != true) {
      message = 'לא ניתנה גישה. אפשר לאשר בהגדרות האפליקציה או לבחור תיקייה.';
      return;
    }
    source(await local<List>('info'));
    await index();
  });
  List<String> hits = [];
  int visible = 0, strong = 0, revision = 0;
  void refresh() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    init();
  }

  Future<void> init() async {
    await guard(() async {
      final approved = await bridge.invokeMethod('gallery', true) == true;
      final info = await bridge.invokeListMethod('info');
      if (info != null) {
        source(info);
        if (approved || partial) {
          await index();
          return;
        }
        status = info[1];
        pending = info[2];
        if (pending) status = 'סריקה חלקית · לחצו להמשך';
      }
    });
    try {
      ready = await local<bool>('ready');
    } catch (_) {
      ready = false;
    }
    refresh();
  }

  void clear() {
    hits = [];
    visible = strong = 0;
    message = '';
  }

  Future<void> guard(Future<void> Function() task) async {
    if (busy) return;
    busy = true;
    message = '';
    refresh();
    try {
      await task();
    } catch (e) {
      final code = e is PlatformException ? e.code : '';
      if (code == 'permission') {
        folder = null;
        clear();
        status = 'הגישה לתמונות נשללה. אשרו גישה או בחרו תיקייה.';
      } else if (code == 'local') {
        message = 'בחרו תיקייה באחסון המקומי של המכשיר.';
      } else if (code == 'model') {
        ready = false;
        message = 'מודל התרגום לעברית אינו זמין. אפשר לחפש באנגלית.';
      } else {
        message =
            'הפעולה נכשלה. בדקו את הגישה לתיקייה ואת המקום הפנוי ונסו שוב.';
      }
    } finally {
      busy = false;
      scan = null;
      refresh();
    }
  }

  Future<void> index() async {
    clear();
    revision++;
    pending = true;
    final current = scan = Scan();
    status = 'סופרים תמונות…';
    refresh();
    try {
      await current.run((text) {
        status = text;
        refresh();
      });
      pending = current.stopped;
    } catch (_) {
      status = 'הסריקה נקטעה';
      rethrow;
    }
  }

  Future<void> choose() => guard(() async {
    if (await bridge.invokeMethod('pick') != true) return;
    clear();
    source(await local<List>('info'));
    await index();
  });
  Future<void> download() async {
    downloading = true;
    message = '';
    refresh();
    try {
      ready = await local<bool>('download');
    } catch (_) {
      message = 'ההורדה נכשלה. בדקו את החיבור ונסו שוב. אפשר לחפש באנגלית.';
    } finally {
      downloading = false;
      refresh();
    }
  }

  Future<void> find() => guard(() async {
    clear();
    FocusScope.of(context).unfocus();
    final q = query.text.trim();
    if (q.isEmpty) {
      message = 'כתבו תיאור קצר של התמונה';
      return;
    }
    message = 'מחפשים בתמונות…';
    refresh();
    final result = await searchLocal(q);
    strong = result[0];
    hits = (result[1] as List).cast<String>();
    visible = strong.clamp(0, 24);
    message = strong == 0
        ? 'שקלול החיפוש לא מצא התאמות חזקות. נסו לשנות את התיאור.'
        : 'התאמות חזקות';
  });
  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final go = busy || folder == null ? null : find;
    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.photo_library_outlined,
                          color: Color(0xff006961),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'PhotoSearch',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 23,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'מידע ופרטיות',
                          icon: const Icon(Icons.info_outline),
                          onPressed: () => showAboutDialog(
                            context: context,
                            applicationVersion: '0.1.1',
                            children: [
                              const Text(
                                'החיפוש והתרגום מתבצעים במכשיר. Google ML Kit עשוי לפנות לרשת לעדכונים ולשלוח מדדי שימוש וביצועים. התמונות והשאילתות נשארות במכשיר. מבוסס על PicQuery ועל OpenAI CLIP. תרגום באמצעות Google Translate.',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (folder == null) ...[
                      const Text(
                        'חיפוש לפי מה שרואים',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'אשרו גישה לתמונות או בחרו תיקייה מקומית. התמונות יישארו במכשיר ולא ישתנו.',
                      ),
                      const SizedBox(height: 18),
                      FilledButton.icon(
                        onPressed: busy ? null : openGallery,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('גישה לתמונות'),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => bridge.invokeMethod('settings'),
                        child: const Text('הגדרות הרשאה'),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy ? null : choose,
                        icon: const Icon(Icons.folder_open),
                        label: const Text('בחר תיקייה'),
                      ),
                    ] else ...[
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              folder!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: busy ? null : choose,
                            child: const Text('בחר תיקייה'),
                          ),
                        ],
                      ),
                      if (!gallery || partial)
                        TextButton(
                          onPressed: busy ? null : openGallery,
                          child: Text(
                            partial ? 'שינוי בחירת התמונות' : 'גישה לתמונות',
                          ),
                        ),
                      Row(
                        children: [
                          Expanded(child: Text(status)),
                          if (scan != null)
                            TextButton(
                              onPressed: () {
                                scan?.cancel();
                                status = 'עוצרים…';
                                refresh();
                              },
                              child: const Text('ביטול'),
                            )
                          else
                            TextButton(
                              onPressed: busy ? null : () => guard(index),
                              child: Text(
                                pending
                                    ? 'המשך סריקה'
                                    : gallery
                                    ? 'עדכן תמונות'
                                    : 'עדכן תיקייה',
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (folder == null && status.isNotEmpty) Text(status),
                    if (busy) const LinearProgressIndicator(),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: query,
                            enableSuggestions: false,
                            autocorrect: false,
                            enableIMEPersonalizedLearning: false,
                            textInputAction: TextInputAction.search,
                            onSubmitted: (_) => go?.call(),
                            decoration: const InputDecoration(
                              labelText: 'מה מחפשים?',
                              hintText: 'למשל חתול על ספה',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(onPressed: go, child: const Text('חיפוש')),
                      ],
                    ),
                    if (!ready) ...[
                      const SizedBox(height: 12),
                      const Text(
                        'לחיפוש בעברית נדרש מודל תרגום של Google. החיפוש באנגלית זמין בלעדיו. ML Kit שולח מדדי שימוש וביצועים לגוגל.',
                      ),
                      if (downloading) ...[
                        const LinearProgressIndicator(),
                        const Text('מורידים מודל תרגום…'),
                      ] else
                        Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton.icon(
                            onPressed: busy ? null : download,
                            icon: const Icon(Icons.download),
                            label: const Text('הורדת מודל לעברית'),
                          ),
                        ),
                    ] else
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('תרגום מקומי באמצעות Google Translate'),
                      ),
                    if (message.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          message,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 5,
                  mainAxisSpacing: 5,
                ),
                itemCount: visible,
                itemBuilder: (_, i) {
                  final uri = hits[i];
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      onTap: () => showDialog(
                        context: context,
                        builder: (ctx) => Dialog.fullscreen(
                          backgroundColor: Colors.black,
                          child: SafeArea(
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: InteractiveViewer(
                                    child: Preview(uri, 1600),
                                  ),
                                ),
                                const CloseButton(color: Colors.white),
                              ],
                            ),
                          ),
                        ),
                      ),
                      child: Preview(uri, 320, key: ValueKey('$revision:$uri')),
                    ),
                  );
                },
              ),
            ),
            if (visible < hits.length)
              SliverToBoxAdapter(
                child: TextButton(
                  onPressed: () => setState(() {
                    visible = (visible + 24).clamp(
                      0,
                      visible < strong ? strong : hits.length,
                    );
                    if (visible > strong) message = 'כולל התאמות חלשות יותר';
                  }),
                  child: const Text('הצג עוד התאמות'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class Preview extends StatefulWidget {
  const Preview(this.uri, this.size, {super.key});
  final String uri;
  final int size;
  @override
  State<Preview> createState() => _PreviewState();
}

class _PreviewState extends State<Preview> {
  late final future = local<Uint8List>('preview', {
    'uri': widget.uri,
    'size': widget.size,
  });
  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: future,
    builder: (_, s) {
      if (s.hasError) {
        return const Icon(Icons.broken_image_outlined, color: Colors.grey);
      }
      if (!s.hasData) return const ColoredBox(color: Color(0xffe3ece9));
      return Image.memory(
        s.data!,
        fit: widget.size > 320 ? BoxFit.contain : BoxFit.cover,
      );
    },
  );
}
