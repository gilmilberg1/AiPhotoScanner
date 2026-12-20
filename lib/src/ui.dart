// The app's look: one theme and a few building blocks used on every screen,
// so spacing, type and buttons are the same everywhere.

import 'package:flutter/material.dart';

import 'glass.dart';
import 'native.dart';

class Gap {
  static const xs = 4.0, s = 8.0, m = 12.0, l = 16.0, xl = 24.0;
}

const brand = Aurora.violet;

/// One dark look everywhere: the night background, lilac light and glass.
ThemeData appTheme(Brightness _) {
  final cs = ColorScheme.fromSeed(seedColor: Aurora.violet, brightness: Brightness.dark).copyWith(
    surface: Aurora.night,
    onSurface: Aurora.text,
    onSurfaceVariant: Aurora.muted,
    primary: const Color(0xFFBBA7FF),
    onPrimary: const Color(0xFF1B1238),
    primaryContainer: const Color(0xFF3A2C6E),
    onPrimaryContainer: Aurora.lilac,
    secondaryContainer: const Color(0xFF2C2547),
    onSecondaryContainer: Aurora.text,
    tertiaryContainer: const Color(0xFF2A2350),
    surfaceContainerLowest: const Color(0xFF0E0C15),
    surfaceContainerLow: const Color(0xFF14111D),
    surfaceContainer: const Color(0xFF191524),
    surfaceContainerHigh: const Color(0xFF201B2E),
    surfaceContainerHighest: const Color(0xFF29233A),
    outline: const Color(0x66CDBDFF),
    outlineVariant: const Color(0x33CDBDFF),
    error: const Color(0xFFFF8A9A),
  );
  final base = ThemeData(colorScheme: cs, useMaterial3: true, fontFamily: 'Heebo', brightness: Brightness.dark);
  final t = base.textTheme.apply(bodyColor: Aurora.text, displayColor: Aurora.text);
  const glassSide = BorderSide(color: Color(0x40CDBDFF));
  return base.copyWith(
    scaffoldBackgroundColor: Aurora.night,
    canvasColor: Aurora.sheet,
    textTheme: t.copyWith(
      headlineSmall: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.2),
      headlineMedium: t.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.3),
      titleLarge: t.titleLarge?.copyWith(fontWeight: FontWeight.w800),
      titleMedium: t.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      titleSmall: t.titleSmall?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Aurora.night,
      foregroundColor: Aurora.text,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: t.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: Aurora.text, fontFamily: 'Heebo'),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: const Color(0x14FFFFFF),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: glassSide),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: const Color(0x12FFFFFF),
      selectedColor: const Color(0xFF3A2C6E),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      side: glassSide,
      labelStyle: t.labelLarge?.copyWith(fontFamily: 'Heebo', color: Aurora.text),
    ),
    tabBarTheme: TabBarThemeData(
      dividerColor: Colors.transparent,
      indicatorSize: TabBarIndicatorSize.label,
      labelColor: Aurora.text,
      unselectedLabelColor: Aurora.muted,
      indicatorColor: Aurora.lilac,
      labelStyle: t.titleSmall?.copyWith(fontWeight: FontWeight.w700, fontFamily: 'Heebo'),
      unselectedLabelStyle: t.titleSmall?.copyWith(fontFamily: 'Heebo'),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        backgroundColor: const Color(0x10FFFFFF),
        selectedBackgroundColor: const Color(0xFF3A2C6E),
        selectedForegroundColor: Aurora.lilac,
        foregroundColor: Aurora.muted,
        side: glassSide,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF2A2440),
      contentTextStyle: t.bodyMedium?.copyWith(color: Aurora.text, fontFamily: 'Heebo'),
      actionTextColor: Aurora.lilac,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: glassSide),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      showDragHandle: true,
      backgroundColor: Aurora.sheet,
      dragHandleColor: Color(0x66CDBDFF),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        side: glassSide,
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Aurora.sheet,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28), side: glassSide),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: const Color(0xFF1C1829),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: glassSide),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Aurora.lilac,
        foregroundColor: const Color(0xFF1B1238),
        minimumSize: const Size(48, 48),
        shape: const StadiumBorder(),
        textStyle: t.labelLarge?.copyWith(fontWeight: FontWeight.w700, fontFamily: 'Heebo', fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Aurora.text,
        minimumSize: const Size(48, 48),
        side: const BorderSide(color: Color(0x66CDBDFF)),
        shape: const StadiumBorder(),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: Aurora.lilac)),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: Aurora.text)),
    inputDecorationTheme: const InputDecorationTheme(hintStyle: TextStyle(color: Aurora.muted)),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Aurora.lilac, linearTrackColor: Color(0x22CDBDFF)),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Aurora.night : Aurora.muted,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Aurora.lilac : const Color(0x22FFFFFF),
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
            SizedBox.square(
              dimension: 96,
              child: Glass(
                shape: const BlobShape.round(5),
                glow: 0.4,
                child: Center(child: Icon(icon, size: 38, color: Aurora.lilac)),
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
                color: const Color(0x1ACDBDFF),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: const BorderSide(color: Color(0x40CDBDFF)),
                ),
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
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontFamily: 'Heebo',
      fontSize: 28,
      fontWeight: FontWeight.w800,
      color: Aurora.text,
      shadows: [Shadow(color: Color(0x888E6BFF), blurRadius: 16)],
    ),
  );
}
