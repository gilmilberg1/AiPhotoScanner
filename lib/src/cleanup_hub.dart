// The cleanup tab: how much space can be freed, and one row per kind of
// photo to review. Nothing is deleted from here.

import 'package:flutter/material.dart';

import 'cleanup.dart';
import 'cleanup_logic.dart';
import 'format.dart';
import 'model.dart';
import 'quick_clean.dart';
import 'thumbs.dart';
import 'ui.dart';

class CleanupHub extends StatelessWidget {
  const CleanupHub({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: model, builder: (context, _) => _build(context));

  Widget _build(BuildContext context) {
    final m = model;
    final s = m.suggestions;
    final a = m.analysis;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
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
    return CustomScrollView(
      slivers: [
        SliverAppBar(
          toolbarHeight: 64,
          title: const TabTitle('ניקוי'),
          actions: [
            IconButton(
              tooltip: 'בדוק שוב',
              icon: const Icon(Icons.refresh_rounded),
              onPressed: m.analyzing ? null : () => m.analyze(force: true),
            ),
          ],
        ),
        if (s == null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: m.analyzeError != null
                ? EmptyState(
                    icon: Icons.error_outline_rounded,
                    title: 'הבדיקה נכשלה',
                    subtitle: m.analyzeError,
                    action: FilledButton.tonal(onPressed: () => m.analyze(force: true), child: const Text('נסה שוב')),
                  )
                : const EmptyState(
                    icon: Icons.auto_awesome_rounded,
                    title: 'בודק את התמונות…',
                    subtitle: 'מחפש כפולות, תמונות לא מוצלחות וצילומי מסך',
                    action: SizedBox(width: 160, child: LinearProgressIndicator()),
                  ),
          )
        else ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.m),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(24),
                  gradient: LinearGradient(
                    begin: AlignmentDirectional.topStart,
                    end: AlignmentDirectional.bottomEnd,
                    colors: [cs.primaryContainer, cs.tertiaryContainer],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(Gap.xl),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('אפשר לפנות עד', style: t.titleSmall?.copyWith(color: cs.onPrimaryContainer)),
                            const SizedBox(height: 4),
                            Text(
                              bytesText(total),
                              style: t.displaySmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: cs.onPrimaryContainer,
                              ),
                            ),
                            const SizedBox(height: Gap.s),
                            Row(
                              children: [
                                Icon(Icons.verified_user_outlined, size: 16, color: cs.onPrimaryContainer),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    m.freedBytes > 0
                                        ? 'פינית עד היום ${bytesText(m.freedBytes)}'
                                        : 'שום דבר לא נמחק בלי אישור שלך',
                                    style: t.bodySmall?.copyWith(color: cs.onPrimaryContainer),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Gap.m),
                      _Gauge(share: share),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: QuickCleanCard()),
          SliverList.separated(
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: Gap.s),
            itemBuilder: (context, i) {
              final (icon, color, title, ids, tab) = rows[i];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: Gap.l),
                child: _Row(
                  icon: icon,
                  color: color,
                  title: title,
                  subtitle: ids.isEmpty ? 'אין מה לנקות' : '${count(ids.length)} תמונות · ${bytesText(bytes(ids))}',
                  ids: ids,
                  onTap: () => open(tab),
                ),
              );
            },
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.ids,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final String title, subtitle;
  final List<int> ids;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final shown = ids.take(3).toList();
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.m, Gap.m),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: color.withValues(alpha: 0.18),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(width: Gap.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: t.titleMedium),
                    const SizedBox(height: 2),
                    Text(subtitle, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
              if (shown.isNotEmpty)
                SizedBox(
                  width: 44.0 + 22 * (shown.length - 1),
                  height: 44,
                  child: Stack(
                    children: [
                      for (var k = shown.length - 1; k >= 0; k--)
                        PositionedDirectional(
                          start: 22.0 * k,
                          child: Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: cs.surfaceContainerLow, width: 2),
                            ),
                            child: ClipRRect(borderRadius: BorderRadius.circular(8), child: PhotoThumb(shown[k])),
                          ),
                        ),
                    ],
                  ),
                ),
              const SizedBox(width: Gap.s),
              Icon(Icons.chevron_left_rounded, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// How much of the gallery the suggestions take, as a ring that fills up.
class _Gauge extends StatelessWidget {
  const _Gauge({required this.share});
  final double share;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: share),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => SizedBox(
        width: 92,
        height: 92,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: v,
                strokeWidth: 10,
                strokeCap: StrokeCap.round,
                backgroundColor: cs.onPrimaryContainer.withValues(alpha: 0.12),
                color: cs.primary,
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${(v * 100).round()}%',
                  style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: cs.onPrimaryContainer),
                ),
                Text('מהגלריה', style: t.labelSmall?.copyWith(color: cs.onPrimaryContainer)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
