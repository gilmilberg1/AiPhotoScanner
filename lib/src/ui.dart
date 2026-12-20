// The app's look: one theme and a few building blocks used on every screen,
// so spacing, type and buttons are the same everywhere.

import 'package:flutter/material.dart';

import 'native.dart';

class Gap {
  static const xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0;
}

const brand = Color(0xFF5B6CFF);

ThemeData appTheme(Brightness b) {
  final dark = b == Brightness.dark;
  final cs = ColorScheme.fromSeed(
    seedColor: brand,
    brightness: b,
    surface: dark ? const Color(0xFF0F1115) : const Color(0xFFFBFBFE),
  );
  final base = ThemeData(colorScheme: cs, useMaterial3: true, fontFamily: 'Heebo');
  final t = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: cs.surface,
    textTheme: t.copyWith(
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: cs.surface,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: t.titleLarge?.copyWith(fontWeight: FontWeight.w700, color: cs.onSurface, fontFamily: 'Heebo'),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: cs.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      side: BorderSide(color: cs.outlineVariant),
      labelStyle: t.labelLarge?.copyWith(fontFamily: 'Heebo'),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.label,
      labelStyle: t.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontFamily: 'Heebo'),
      unselectedLabelStyle: t.titleSmall?.copyWith(fontFamily: 'Heebo'),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: cs.surfaceContainer,
      indicatorColor: cs.secondaryContainer,
      labelTextStyle: WidgetStatePropertyAll(t.labelMedium?.copyWith(fontFamily: 'Heebo', fontWeight: FontWeight.w600)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      showDragHandle: true,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w600, fontFamily: 'Heebo', fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: PredictiveBackPageTransitionsBuilder()},
    ),
  );
}

/// A screen section title with an optional action on the other side.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction, this.padding});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: padding ?? const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.s, Gap.s),
      child: Row(
        children: [
          Expanded(child: Text(title, style: t.titleMedium)),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

/// A small round icon button with a short label under it, for rows of actions.
class ActionIcon extends StatelessWidget {
  const ActionIcon({super.key, required this.icon, required this.label, this.onTap, this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = onTap == null ? cs.onSurface.withValues(alpha: 0.38) : (danger ? cs.error : cs.onSurfaceVariant);
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Gap.s, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: fg),
              const SizedBox(width: 6),
              Text(label, style: Theme.of(context).textTheme.labelLarge?.copyWith(color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A big friendly message for empty screens.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.subtitle, this.action});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(color: cs.primaryContainer, shape: BoxShape.circle),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Icon(icon, size: 36, color: cs.onPrimaryContainer),
              ),
            ),
            const SizedBox(height: Gap.l),
            Text(title, style: t.titleMedium, textAlign: TextAlign.center),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(
                subtitle!,
                style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: Gap.l), action!],
          ],
        ),
      ),
    );
  }
}

/// A short tip shown until the user closes it once.
class HintCard extends StatefulWidget {
  const HintCard({super.key, required this.id, required this.icon, required this.text});
  final String id;
  final IconData icon;
  final String text;

  @override
  State<HintCard> createState() => _HintCardState();
}

class _HintCardState extends State<HintCard> {
  static final _closed = <String>{};
  bool _hidden = true;

  @override
  void initState() {
    super.initState();
    if (_closed.contains(widget.id)) return;
    Native.getPref('hint_${widget.id}')
        .then((v) {
          if (mounted && v != 'closed') setState(() => _hidden = false);
        })
        .catchError((_) {});
  }

  void _close() {
    _closed.add(widget.id);
    setState(() => _hidden = true);
    Native.setPref('hint_${widget.id}', 'closed').catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: _hidden
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.s),
              child: Material(
                color: cs.secondaryContainer,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Gap.m, Gap.s, Gap.xs, Gap.s),
                  child: Row(
                    children: [
                      Icon(widget.icon, color: cs.onSecondaryContainer, size: 20),
                      const SizedBox(width: Gap.m),
                      Expanded(
                        child: Text(
                          widget.text,
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: cs.onSecondaryContainer),
                        ),
                      ),
                      IconButton(
                        tooltip: 'הבנתי',
                        visualDensity: VisualDensity.compact,
                        onPressed: _close,
                        icon: Icon(Icons.check_rounded, color: cs.onSecondaryContainer, size: 20),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

/// A rounded card with a leading icon, used for status lines (scanning, access).
class StatusCard extends StatelessWidget {
  const StatusCard({super.key, required this.icon, required this.title, this.subtitle, this.progress, this.action});
  final IconData icon;
  final String title;
  final String? subtitle;
  final double? progress;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.xs, Gap.l, Gap.s),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.m, Gap.s, Gap.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: cs.primary),
                  const SizedBox(width: Gap.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: t.titleSmall),
                        if (subtitle != null) Text(subtitle!, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  ?action,
                ],
              ),
              if (progress != null) ...[
                const SizedBox(height: Gap.s),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: Gap.s),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(value: progress! < 0 ? null : progress, minHeight: 6),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The big bold title at the top of each tab.
class TabTitle extends StatelessWidget {
  const TabTitle(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text, style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800));
}
