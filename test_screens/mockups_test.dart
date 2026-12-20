// Design mockups of proposed features, drawn with made-up pictures.
// Run: flutter test test_screens/mockups_test.dart --update-goldens
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/ui.dart';

const dir = 'build/screen_images';
Uint8List bytes(String n) => File('$dir/$n.jpg').readAsBytesSync();
Widget pic(String n, {BoxFit fit = BoxFit.cover}) => Image.memory(bytes(n), fit: fit, gaplessPlayback: true);

Future<void> loadFonts() async {
  final heebo = FontLoader('Heebo');
  for (final w in ['Regular', 'Medium', 'Bold']) {
    heebo.addFont(Future.value(ByteData.sublistView(File('assets/fonts/Heebo-$w.ttf').readAsBytesSync())));
  }
  await heebo.load();
  final root = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      Future.value(
        ByteData.sublistView(File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf').readAsBytesSync()),
      ),
    );
  await icons.load();
}

final images = <String, ui.Image>{};

Widget app(Widget home) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: appTheme(Brightness.dark),
  home: Directionality(textDirection: TextDirection.rtl, child: home),
);

Widget nav(int sel) => Builder(
  builder: (context) => NavigationBar(
    selectedIndex: sel,
    destinations: const [
      NavigationDestination(icon: Icon(Icons.photo_library_outlined), label: 'תמונות'),
      NavigationDestination(icon: Icon(Icons.search_rounded), label: 'חיפוש'),
      NavigationDestination(icon: Icon(Icons.face_outlined), label: 'אנשים'),
      NavigationDestination(icon: Icon(Icons.auto_awesome_outlined), label: 'ניקוי'),
    ],
  ),
);

TextStyle ts(BuildContext c, double size, {FontWeight w = FontWeight.w600, Color? color}) =>
    TextStyle(fontFamily: 'Heebo', fontSize: size, fontWeight: w, color: color ?? Theme.of(c).colorScheme.onSurface);

// 1. Memories: big colourful cards, the photo cut into the number of years.
class Memories extends StatelessWidget {
  const Memories({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget yearCard(String n, String img, Color bg, String label) => Container(
      width: 150,
      margin: const EdgeInsetsDirectional.only(end: 10),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(28)),
      child: Stack(
        children: [
          Positioned.fill(
            child: ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (r) => ImageShader(
                images[img]!,
                TileMode.clamp,
                TileMode.clamp,
                (Matrix4.identity()..scaleByDouble(r.width / 600 * 1.3, r.height / 600, 1, 1)).storage,
              ),
              child: Center(
                child: Text(n, style: const TextStyle(fontFamily: 'Heebo', fontSize: 190, fontWeight: FontWeight.w700, height: 1)),
              ),
            ),
          ),
          PositionedDirectional(
            start: 14,
            bottom: 14,
            child: Text(label, style: ts(context, 15, w: FontWeight.w700, color: Colors.black87)),
          ),
        ],
      ),
    );
    Widget blob(String img, String label) => Container(
      width: 150,
      margin: const EdgeInsetsDirectional.only(end: 10),
      decoration: BoxDecoration(color: const Color(0xFFFFD8E4), borderRadius: BorderRadius.circular(28)),
      child: Stack(
        children: [
          Positioned(
            top: 18,
            left: 18,
            right: 18,
            height: 150,
            child: ClipPath(clipper: _Flower(), child: pic(img)),
          ),
          PositionedDirectional(start: 14, bottom: 14, child: Text(label, style: ts(context, 15, w: FontWeight.w700, color: Colors.black87))),
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.zero,
          children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 8), child: Text('תמונות', style: ts(context, 24, w: FontWeight.w700))),
            SizedBox(
              height: 230,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  yearCard('3', '1', const Color(0xFFFFE08A), 'לפני 3 שנים'),
                  blob('11', 'נועה גדלה'),
                  yearCard('1', '5', const Color(0xFFB9E6C9), 'לפני שנה'),
                ],
              ),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 10), child: Text('היום', style: ts(context, 15, w: FontWeight.w700))),
            GridView.count(
              crossAxisCount: 3,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: [for (final n in ['2', '3', '4', '6', '7', '9']) pic(n)],
            ),
            const SizedBox(height: 8),
            Center(child: Text('לחיצה על כרטיס פותחת סיפור מלא מסך', style: ts(context, 12, color: cs.onSurfaceVariant))),
          ],
        ),
      ),
      bottomNavigationBar: nav(0),
    );
  }
}

class _Flower extends CustomClipper<Path> {
  @override
  Path getClip(Size s) {
    final p = Path();
    final c = Offset(s.width / 2, s.height / 2);
    final r = math.min(s.width, s.height) / 2;
    for (var i = 0; i <= 360; i += 3) {
      final a = i * math.pi / 180;
      final rr = r * (0.82 + 0.18 * math.cos(8 * a));
      final pt = c + Offset(math.cos(a) * rr, math.sin(a) * rr);
      i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
    }
    return p..close();
  }

  @override
  bool shouldReclip(_) => false;
}

// 2. The story player: full screen, slow zoom, bars on top, tap to go on.
class Story extends StatelessWidget {
  const Story({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Transform.scale(scale: 1.18, child: pic('29')),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x99000000), Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
                stops: [0, 0.2, 0.6, 1],
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      for (var i = 0; i < 6; i++)
                        Expanded(
                          child: Container(
                            height: 3,
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            decoration: BoxDecoration(
                              color: i < 2 ? Colors.white : Colors.white30,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text('לפני 3 שנים', style: ts(context, 16, w: FontWeight.w700, color: Colors.white)),
                      const Spacer(),
                      const Icon(Icons.pause_rounded, color: Colors.white),
                      const SizedBox(width: 12),
                      const Icon(Icons.arrow_downward_rounded, color: Colors.white),
                    ],
                  ),
                  const Spacer(),
                  Text('חופשה בים', style: ts(context, 34, w: FontWeight.w700, color: Colors.white)),
                  Text('20 בדצמבר 2023 · 14 תמונות', style: ts(context, 15, w: FontWeight.w400, color: Colors.white70)),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      _pill(context, Icons.share_outlined, 'שתף'),
                      const SizedBox(width: 8),
                      _pill(context, Icons.favorite_border_rounded, 'אהבתי'),
                      const SizedBox(width: 8),
                      _pill(context, Icons.collections_outlined, 'כל התמונות'),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _pill(BuildContext c, IconData i, String t) => ClipRRect(
  borderRadius: BorderRadius.circular(22),
  child: BackdropFilter(
    filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
    child: Container(
      color: Colors.white24,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(children: [Icon(i, color: Colors.white, size: 18), const SizedBox(width: 6), Text(t, style: ts(c, 13, color: Colors.white))]),
    ),
  ),
);

// 3. Cleanup as a swipe game.
class SwipeClean extends StatelessWidget {
  const SwipeClean({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget card(String img, double angle, double dy, double scale) => Transform.translate(
      offset: Offset(0, dy),
      child: Transform.rotate(
        angle: angle,
        child: Transform.scale(
          scale: scale,
          child: Container(
            width: 290,
            height: 400,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(28),
              boxShadow: const [BoxShadow(blurRadius: 24, color: Colors.black54, offset: Offset(0, 10))],
            ),
            child: ClipRRect(borderRadius: BorderRadius.circular(28), child: pic(img)),
          ),
        ),
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Row(
                children: [
                  Text('ניקוי מהיר', style: ts(context, 22, w: FontWeight.w700)),
                  const Spacer(),
                  const Icon(Icons.local_fire_department_rounded, color: Colors.orange),
                  Text(' 4 ימים ברצף', style: ts(context, 13, color: Colors.orange)),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: 0.4, minHeight: 8, color: cs.primary, backgroundColor: cs.surfaceContainerHighest),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('8 מתוך 20 · פינית 214 MB', style: ts(context, 13, color: cs.onSurfaceVariant)),
            ),
            Expanded(
              child: Stack(
                alignment: Alignment.center,
                children: [
                  card('20', 0, 26, 0.9),
                  card('21', 0, 13, 0.95),
                  Transform.translate(
                    offset: const Offset(-20, -60),
                    child: Stack(
                      alignment: Alignment.topCenter,
                      children: [
                        card('22', -0.08, 0, 1),
                        Positioned(
                          top: 30,
                          child: Transform.rotate(
                            angle: -0.15,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                              decoration: BoxDecoration(
                                border: Border.all(color: Colors.redAccent, width: 4),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text('למחיקה', style: ts(context, 30, w: FontWeight.w700, color: Colors.redAccent)),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _round(Icons.favorite_rounded, Colors.green, 'לשמור'),
                  _round(Icons.undo_rounded, Colors.grey, 'חזרה', small: true),
                  _round(Icons.delete_rounded, Colors.redAccent, 'למחוק'),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _round(IconData i, Color c, String l, {bool small = false}) => Builder(
  builder: (context) => Column(
    children: [
      Container(
        width: small ? 52 : 68,
        height: small ? 52 : 68,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: c.withValues(alpha: 0.16),
          border: Border.all(color: c, width: 2),
        ),
        child: Icon(i, color: c, size: small ? 24 : 32),
      ),
      const SizedBox(height: 6),
      Text(l, style: ts(context, 12)),
    ],
  ),
);

// 4. Years view: pinch out from the grid to see years and months.
class Years extends StatelessWidget {
  const Years({super.key});

  @override
  Widget build(BuildContext context) {
    Widget year(String y, List<String> imgs, String sub) => Container(
      height: 180,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Row(
              children: [
                Expanded(flex: 2, child: pic(imgs[0])),
                const SizedBox(width: 2),
                Expanded(child: Column(children: [Expanded(child: pic(imgs[1])), const SizedBox(height: 2), Expanded(child: pic(imgs[2]))])),
              ],
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.center, colors: [Color(0xB0000000), Color(0x00000000)]),
              ),
            ),
            PositionedDirectional(
              start: 16,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(y, style: ts(context, 34, w: FontWeight.w700, color: Colors.white)),
                  Text(sub, style: ts(context, 13, w: FontWeight.w400, color: Colors.white70)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('שנים')),
                  ButtonSegment(value: 1, label: Text('חודשים')),
                  ButtonSegment(value: 2, label: Text('ימים')),
                  ButtonSegment(value: 3, label: Text('הכל')),
                ],
                selected: const {0},
                onSelectionChanged: (_) {},
                showSelectedIcon: false,
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  year('2026', ['1', '11', '5'], '1,240 תמונות · ים, יום הולדת, טיול'),
                  year('2025', ['3', '14', '6'], '1,870 תמונות · חנוכה, שלג, גן'),
                  year('2024', ['8', '17', '7'], '1,195 תמונות'),
                ],
              ),
            ),
            Text('צביטה ברשת עוברת בין ימים, חודשים ושנים', style: ts(context, 12, color: cs.onSurfaceVariant)),
            const SizedBox(height: 6),
          ],
        ),
      ),
      bottomNavigationBar: nav(0),
    );
  }
}

// 5. Person page as a profile, with "growing up" faces by year.
class Profile extends StatelessWidget {
  const Profile({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          SizedBox(
            height: 300,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 30, sigmaY: 30), child: pic('11')),
                Container(color: Colors.black38),
                SafeArea(
                  child: Column(
                    children: [
                      const Align(alignment: AlignmentDirectional.centerStart, child: Padding(padding: EdgeInsets.all(8), child: Icon(Icons.arrow_back_rounded, color: Colors.white))),
                      Container(
                        width: 120,
                        height: 120,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 4)),
                        child: ClipOval(child: pic('f11')),
                      ),
                      const SizedBox(height: 10),
                      Text('נועה', style: ts(context, 30, w: FontWeight.w700, color: Colors.white)),
                      Text('412 תמונות · מ-2021', style: ts(context, 14, w: FontWeight.w400, color: Colors.white70)),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: Text('נועה לאורך השנים', style: ts(context, 17, w: FontWeight.w700))),
          SizedBox(
            height: 112,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final (y, f) in [('2026', 'f11'), ('2025', 'f12'), ('2024', 'f13'), ('2023', 'f11'), ('2022', 'f12')])
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Column(
                      children: [
                        ClipRRect(borderRadius: BorderRadius.circular(18), child: SizedBox(width: 76, height: 76, child: pic(f))),
                        const SizedBox(height: 6),
                        Text(y, style: ts(context, 13, color: cs.onSurfaceVariant)),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Wrap(
              spacing: 8,
              children: [
                for (final c in ['עם איתי', 'בים', 'ימי הולדת', 'השנה'])
                  Chip(label: Text(c), visualDensity: VisualDensity.compact),
              ],
            ),
          ),
          GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [for (final n in ['11', '12', '13', '1', '5', '11']) pic(n)],
          ),
        ],
      ),
    );
  }
}

// 6. Long-press peek: the photo pops up big over a blurred grid, with actions.
class Peek extends StatelessWidget {
  const Peek({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 2,
            crossAxisSpacing: 2,
            children: [for (var i = 1; i <= 15; i++) pic('$i')],
          ),
          BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 16, sigmaY: 16), child: Container(color: Colors.black45)),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 300,
                  height: 360,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    boxShadow: const [BoxShadow(blurRadius: 30, color: Colors.black87)],
                  ),
                  child: ClipRRect(borderRadius: BorderRadius.circular(28), child: pic('3')),
                ),
                const SizedBox(height: 16),
                Container(
                  width: 260,
                  decoration: BoxDecoration(color: const Color(0xEE2A2D36), borderRadius: BorderRadius.circular(22)),
                  child: Column(
                    children: [
                      for (final (i, t) in [
                        (Icons.share_outlined, 'שתף'),
                        (Icons.auto_awesome_outlined, 'מצא דומות'),
                        (Icons.check_circle_outline_rounded, 'בחר'),
                        (Icons.delete_outline_rounded, 'מחק'),
                      ])
                        ListTile(
                          dense: true,
                          leading: Icon(i, color: t == 'מחק' ? Colors.redAccent : Colors.white),
                          title: Text(t, style: ts(context, 15, color: t == 'מחק' ? Colors.redAccent : Colors.white)),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// 7. Viewer with a swipe-up info sheet: when, who, similar.
class ViewerInfo extends StatelessWidget {
  const ViewerInfo({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(
        children: [
          SizedBox(height: 360, width: double.infinity, child: pic('29')),
          Expanded(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(color: cs.surfaceContainer, borderRadius: const BorderRadius.vertical(top: Radius.circular(28))),
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(child: Container(width: 36, height: 4, decoration: BoxDecoration(color: cs.outline, borderRadius: BorderRadius.circular(2)))),
                  const SizedBox(height: 14),
                  Text('שבת, 14 בדצמבר 2024', style: ts(context, 20, w: FontWeight.w700)),
                  Text('16:42 · חוף הים, תל אביב', style: ts(context, 14, w: FontWeight.w400, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 16),
                  Text('מי בתמונה', style: ts(context, 14, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      for (final (f, n) in [('f11', 'נועה'), ('f14', 'איתי')])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 14),
                          child: Column(children: [ClipOval(child: SizedBox(width: 48, height: 48, child: pic(f))), Text(n, style: ts(context, 12))]),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('תמונות דומות', style: ts(context, 14, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 72,
                    child: Row(
                      children: [
                        for (final n in ['1', '2', '10', '9'])
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 72, height: 72, child: pic(n))),
                          ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final (i, t) in [
                        (Icons.share_outlined, 'שתף'),
                        (Icons.favorite_border_rounded, 'מועדף'),
                        (Icons.copy_rounded, 'העתק'),
                        (Icons.delete_outline_rounded, 'מחק'),
                      ])
                        Column(children: [Icon(i), const SizedBox(height: 4), Text(t, style: ts(context, 12))]),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// 8. Search that refines: tap chips to narrow, results grouped by event.
class Refine extends StatelessWidget {
  const Refine({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget event(String title, String sub, List<String> imgs) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: ts(context, 16, w: FontWeight.w700)),
                    Text(sub, style: ts(context, 12, w: FontWeight.w400, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              Icon(Icons.chevron_left_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
        SizedBox(
          height: 120,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            children: [
              for (final n in imgs)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: ClipRRect(borderRadius: BorderRadius.circular(16), child: SizedBox(width: 120, height: 120, child: pic(n))),
                ),
            ],
          ),
        ),
      ],
    );
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                    child: Text('ים', style: ts(context, 24, w: FontWeight.w700)),
                  ),
                  SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      children: [
                        for (final (c, on) in [('עם נועה', true), ('בקיץ', false), ('השנה', false), ('שקיעה', false), ('בלי אנשים', false)])
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: FilterChip(label: Text(c), selected: on, onSelected: (_) {}),
                          ),
                      ],
                    ),
                  ),
                  event('חופשה בים', 'אוגוסט 2025 · 23 תמונות', ['1', '2', '10', '29']),
                  event('יום כיף בחוף', 'יוני 2025 · 9 תמונות', ['9', '3', '1']),
                  event('שקיעה בטיילת', 'מרץ 2025 · 4 תמונות', ['8', '3']),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Material(
                color: cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(28),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  child: Row(children: [Icon(Icons.search_rounded), SizedBox(width: 10), Expanded(child: Text('ים עם נועה')), Icon(Icons.mic_none_rounded)]),
                ),
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: nav(1),
    );
  }
}

void main() {
  testWidgets('mockups', (tester) async {
    await tester.runAsync(() async {
      await loadFonts();
      for (final n in ['1', '5']) {
        final c = await ui.instantiateImageCodec(bytes(n));
        images[n] = (await c.getNextFrame()).image;
      }
    });
    tester.view.physicalSize = const Size(720, 1600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final screens = {
      '1-memories': const Memories(),
      '2-story': const Story(),
      '3-swipe-clean': const SwipeClean(),
      '4-years': const Years(),
      '5-profile': const Profile(),
      '6-peek': const Peek(),
      '7-viewer-info': const ViewerInfo(),
      '8-refine': const Refine(),
    };
    for (final e in screens.entries) {
      await tester.pumpWidget(app(e.value));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('mock/${e.key}.png'));
    }
  });
}
