// The cleanup tab: how much space can be freed, and one row per kind of
// photo to review. Nothing is deleted from here.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'cleanup.dart';
import 'cleanup_logic.dart';
import 'format.dart';
import 'glass.dart';
import 'layout.dart';
import 'model.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'quiet.dart';

class CleanupHub extends StatelessWidget {
  const CleanupHub({super.key, this.controller});
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) => ModelBuilder(builder: _build);

  Widget _build(BuildContext context) {
    final m = model;
    final s = m.suggestions;
    final a = m.analysis;
    final t = Theme.of(context).textTheme;
    int bytes(Iterable<int> ids) => a == null ? 0 : ids.fold(0, (n, id) => n + a.size(id));
    final rows = s == null
        ? const <(IconData, Color, String, List<int>, int)>[]
        : [
            (Icons.filter_none_rounded, Colors.indigo, 'כפולות ודומות', [for (final g in s.duplicates) ...g.extra], 0),
            (Icons.blur_on_rounded, Colors.orange, 'לא מוצלחות', [for (final l in s.bad.values) ...l], 1),
            (Icons.screenshot_outlined, Colors.teal, 'צילומי מסך', s.screenshots, 2),
            (Icons.chat_outlined, Colors.green, 'וואטסאפ', [for (final l in s.whatsapp.values) ...l], 3),
          ];
    final total = bytes({for (final r in rows) ...r.$4});
    final all = a == null ? 0 : bytes(a.ids);
    final share = all == 0 ? 0.0 : (total / all).clamp(0.0, 1.0);
    void open(int tab) =>
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CleanupPage(initialTab: tab)));
    // The rows zigzag down the screen, joined by glowing lines.
    double centerOf(int i) => i.isEven ? 0.62 : 0.38;
    final wide = isLandscape(context);
    final Widget hero = SizedBox(
      height: 150,
      child: Glass(
        shape: const FeatureShape.storage(),
        glow: 0.25,
        rim: .7,
        padding: const EdgeInsetsDirectional.fromSTEB(26, 10, 18, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('אפשר לפנות עד', style: t.titleSmall?.copyWith(color: Aurora.muted)),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Text(
                      bytesText(total),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        fontFamily: 'Heebo',
                        fontSize: 36,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        color: Aurora.text,
                        shadows: [Shadow(color: Color(0x888E6BFF), blurRadius: 18)],
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      const Icon(Icons.check_rounded, size: 16, color: Aurora.lilac),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          m.freedBytes > 0
                              ? 'פינית עד היום \u2066${bytesText(m.freedBytes)}\u2069'
                              : 'שום דבר לא נמחק בלי אישור שלך',
                          style: t.bodySmall?.copyWith(color: Aurora.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: Gap.s),
            _Gauge(share: share),
          ],
        ),
      ),
    );
    Widget row(int i) {
      final (icon, color, title, ids, tab) = rows[i];
      return _Row(
        seed: i,
        icon: icon,
        color: color,
        title: title,
        subtitle: ids.isEmpty ? 'אין מה לנקות' : '${count(ids.length)} תמונות · \u2066${bytesText(bytes(ids))}\u2069',
        ids: ids,
        onTap: () => open(tab),
      );
    }

    return CustomScrollView(
      controller: controller,
      slivers: [
        SliverToBoxAdapter(
          child: ScreenTitle(
            'ניקוי',
            actions: [
              IconButton(
                tooltip: 'בדוק שוב',
                icon: const Icon(Icons.sync_rounded, color: Aurora.lilac),
                onPressed: m.analyzing ? null : () => m.analyze(force: true),
              ),
            ],
          ),
        ),
        if (s == null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: m.analyzeError != null
                ? EmptyState(
                    icon: Icons.error_outline_rounded,
                    title: 'הבדיקה נכשלה',
                    subtitle: m.analyzeError,
                    action: FilledButton(onPressed: () => m.analyze(force: true), child: const Text('נסה שוב')),
                  )
                : const EmptyState(
                    icon: Icons.auto_awesome_rounded,
                    title: 'בודק את התמונות…',
                    subtitle: 'מחפש כפולות, תמונות לא מוצלחות וצילומי מסך',
                    action: SizedBox(width: 160, child: LinearProgressIndicator()),
                  ),
          )
        else if (wide) ...[
          // On its side: the space to free on the right, the four kinds of
          // photos beside it, two by two.
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 8, 22, 0),
              child: Row(
                children: [
                  Expanded(flex: 4, child: hero),
                  const SizedBox(width: 22),
                  Expanded(
                    flex: 7,
                    child: Column(
                      children: [
                        for (var r = 0; r < rows.length; r += 2) ...[
                          if (r > 0) const SizedBox(height: 10),
                          Row(
                            children: [
                              for (var i = r; i < r + 2; i++) ...[
                                if (i > r) const SizedBox(width: 12),
                                Expanded(child: i < rows.length ? row(i) : const SizedBox.shrink()),
                              ],
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24)),
        ] else ...[
          SliverToBoxAdapter(
            child: Padding(padding: const EdgeInsets.fromLTRB(22, 8, 22, 0), child: hero),
          ),
          SliverToBoxAdapter(child: LinkGap(from: 0.55, to: centerOf(0), height: 36, inset: 10)),
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (context, i) {
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 22),
                    child: Align(
                      alignment: i.isEven ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                      child: FractionallySizedBox(widthFactor: const [.69, .72, .66, .65][i], child: row(i)),
                    ),
                  ),
                  if (i < rows.length - 1) LinkGap(from: centerOf(i), to: centerOf(i + 1), height: 25),
                ],
              );
            },
          ),
          SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24)),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.seed,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.ids,
    required this.onTap,
  });

  final int seed;
  final IconData icon;
  final Color color;
  final String title, subtitle;
  final List<int> ids;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final shown = ids.take(3).toList();
    return SizedBox(
      height: 72,
      child: Glass(
        shape: GlassCapsule(mirror: seed.isOdd, waist: .085),
        glow: .12,
        rim: .48,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          textDirection: seed.isEven ? TextDirection.rtl : TextDirection.ltr,
          children: [
            if (shown.isNotEmpty)
              Icon(
                seed.isEven ? Icons.chevron_right_rounded : Icons.chevron_left_rounded,
                color: Aurora.muted,
                size: 18,
              ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'Heebo',
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Aurora.text,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: 'Heebo', fontSize: 10, color: Aurora.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 9),
            if (shown.isNotEmpty)
              SizedBox(
                width: 37.0 + 7 * (shown.length - 1),
                height: 42,
                child: Stack(
                  children: [
                    for (var k = shown.length - 1; k >= 0; k--)
                      PositionedDirectional(
                        start: 7.0 * k,
                        top: k * 2.0,
                        child: Transform.rotate(
                          angle: (k - 1) * 0.19,
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(9),
                              border: Border.all(color: const Color(0xCCFFFFFF), width: 1.5),
                              boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 6)],
                            ),
                            child: ClipRRect(borderRadius: BorderRadius.circular(8), child: PhotoThumb(shown[k])),
                          ),
                        ),
                      ),
                  ],
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(icon, color: Aurora.lilac.withValues(alpha: 0.8), size: 26),
              ),
          ],
        ),
      ),
    );
  }
}

/// How much of the gallery the suggestions take, as a glowing ring that
/// fills up inside a glass bubble.
class _Gauge extends StatelessWidget {
  const _Gauge({required this.share});
  final double share;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: share),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox.square(
        dimension: 108,
        child: Glass(
          shape: const BlobShape.round(9),
          glow: 0.16,
          rim: .36,
          child: CustomPaint(
            painter: _Ring(v),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${(v * 100).round()}%',
                    style: const TextStyle(
                      fontFamily: 'Heebo',
                      fontSize: 21,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                      color: Aurora.text,
                    ),
                  ),
                  const Text(
                    'מהגלריה',
                    style: TextStyle(fontFamily: 'Heebo', fontSize: 12, color: Aurora.muted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  _Ring(this.v);
  final double v;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 9;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..color = Aurora.lilac.withValues(alpha: 0.12),
    );
    for (final phase in [0.0, math.pi * .65]) {
      final strand = Path();
      for (var i = 0; i <= 96; i++) {
        final a = i * math.pi / 48;
        final point = c + Offset.fromDirection(a, r + 3.5 * math.sin(5 * a + phase));
        if (i == 0) {
          strand.moveTo(point.dx, point.dy);
        } else {
          strand.lineTo(point.dx, point.dy);
        }
      }
      canvas.drawPath(
        strand,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..color = const Color(0x55C4AFFB),
      );
    }
    if (v <= 0) return;
    final sweep = 2 * math.pi * v;
    final shader = SweepGradient(
      startAngle: 0,
      endAngle: math.max(sweep, 0.01),
      colors: const [Aurora.lilac, Color(0xFFEDD7FF), Aurora.violet],
      transform: const GradientRotation(-math.pi / 2),
    ).createShader(rect);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12
        ..strokeCap = StrokeCap.round
        ..color = Aurora.violet.withValues(alpha: 0.6)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 9
        ..strokeCap = StrokeCap.round
        ..shader = shader,
    );
  }

  @override
  bool shouldRepaint(_Ring old) => old.v != v;
}
