// A day, a year or a person played as a full-screen story: one photo after
// another with a slow zoom, soft music, bars on top. Tap to go on or back,
// hold to pause, swipe down to close.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'grid.dart';
import 'native.dart';
import 'thumbs.dart';

/// Opens [ids] as a story. [title] and [subtitle] show on top.
Future<void> openStory(BuildContext context, List<int> ids, {required String title, String subtitle = ''}) {
  if (ids.isEmpty) return Future.value();
  HapticFeedback.lightImpact();
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      opaque: false,
      transitionDuration: const Duration(milliseconds: 320),
      reverseTransitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (_, _, _) => StoryPage(ids: ids, title: title, subtitle: subtitle),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: a,
        child: ScaleTransition(
          scale: Tween(begin: 0.94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    ),
  );
}

/// Whether stories play music (remembered).
class StoryPrefs {
  static bool? _music;
  static Future<bool> music() async => _music ??= (await Native.getPref('storyMusic').catchError((_) => null)) != 'off';
  static Future<void> setMusic(bool on) async {
    _music = on;
    await Native.setPref('storyMusic', on ? 'on' : 'off').catchError((_) {});
  }
}

class StoryPage extends StatefulWidget {
  const StoryPage({super.key, required this.ids, required this.title, this.subtitle = ''});
  final List<int> ids;
  final String title, subtitle;

  static const perPhoto = Duration(milliseconds: 4200);

  @override
  State<StoryPage> createState() => _StoryPageState();
}

class _StoryPageState extends State<StoryPage> with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this, duration: StoryPage.perPhoto)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _next();
    });
  final _full = <int, Uint8List>{};
  int _i = 0;
  bool _held = false;
  bool _music = false;
  double _dy = 0;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _load(0);
    _load(1);
    _clock.forward();
    StoryPrefs.music().then((on) {
      if (!mounted) return;
      setState(() => _music = on);
      if (on) Native.music(true);
    });
  }

  @override
  void dispose() {
    Native.music(false);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _clock.dispose();
    super.dispose();
  }

  void _load(int i) {
    if (i < 0 || i >= widget.ids.length) return;
    final id = widget.ids[i];
    if (_full.containsKey(id)) return;
    Native.image(id, 1600)
        .then((b) {
          if (b == null || !mounted) return;
          setState(() => _full[id] = b);
          precacheImage(MemoryImage(b), context).catchError((_) {});
        })
        .catchError((_) {});
  }

  void _go(int i) {
    if (i < 0) {
      _clock.forward(from: 0);
      return;
    }
    if (i >= widget.ids.length) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() => _i = i);
    _load(i + 1);
    _load(i + 2);
    _clock.forward(from: 0);
  }

  void _next() => _go(_i + 1);
  void _back() => _go(_i - 1);

  void _hold(bool on) {
    setState(() => _held = on);
    if (on) {
      _clock.stop();
      if (_music) Native.music(false);
    } else {
      _clock.forward();
      if (_music) Native.music(true);
    }
  }

  void _toggleMusic() {
    HapticFeedback.selectionClick();
    final on = !_music;
    setState(() => _music = on);
    StoryPrefs.setMusic(on);
    Native.music(on);
  }

  void _openPhoto() {
    _hold(true);
    openPhotos(context, widget.ids, _i);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.ids[_i];
    final full = _full[id];
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final h = MediaQuery.sizeOf(context).height;
    final fade = (1 - (_dy / (h * 0.6))).clamp(0.0, 1.0);
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: fade),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) {
          final w = MediaQuery.sizeOf(context).width;
          final x = d.localPosition.dx / w;
          // The side words start from goes back; the rest goes on.
          final backSide = rtl ? x > 0.7 : x < 0.3;
          backSide ? _back() : _next();
        },
        onLongPressStart: (_) => _hold(true),
        onLongPressEnd: (_) => _hold(false),
        onVerticalDragStart: (_) => _clock.stop(),
        onVerticalDragUpdate: (d) => setState(() => _dy = (_dy + d.delta.dy).clamp(0, h)),
        onVerticalDragEnd: (d) {
          if (_dy > 120 || (d.primaryVelocity ?? 0) > 700) {
            Navigator.of(context).maybePop();
          } else {
            setState(() => _dy = 0);
            if (!_held) _clock.forward();
          }
        },
        child: Transform.translate(
          offset: Offset(0, _dy),
          child: Transform.scale(
            scale: 1 - (_dy / h) * 0.25,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(_dy > 0 ? 28 : 0),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // The photo with a slow zoom, cross-fading to the next.
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 650),
                    layoutBuilder: (current, previous) =>
                        Stack(fit: StackFit.expand, children: [...previous, ?current]),
                    child: AnimatedBuilder(
                      key: ValueKey(id),
                      animation: _clock,
                      builder: (context, child) {
                        final v = Curves.easeInOut.transform(_clock.value);
                        final out = _i.isEven;
                        final s = out ? 1.04 + 0.12 * v : 1.16 - 0.12 * v;
                        final dx = (_i % 3 - 1) * 14.0 * (out ? v : 1 - v);
                        return Transform.translate(
                          offset: Offset(dx, 0),
                          child: Transform.scale(scale: s, child: child),
                        );
                      },
                      child: full == null
                          ? PhotoThumb(id, background: false)
                          : Image.memory(full, fit: BoxFit.cover, gaplessPlayback: true),
                    ),
                  ),
                  const IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xA6000000), Color(0x00000000), Color(0x00000000), Color(0xB3000000)],
                          stops: [0, 0.22, 0.62, 1],
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: AnimatedOpacity(
                      opacity: _held ? 0 : 1,
                      duration: const Duration(milliseconds: 180),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Bars(count: widget.ids.length, index: _i, clock: _clock),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (widget.subtitle.isNotEmpty)
                                        Text(
                                          widget.subtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(color: Colors.white70, fontSize: 13),
                                        ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: _music ? 'בלי מוזיקה' : 'עם מוזיקה',
                                  onPressed: _toggleMusic,
                                  color: Colors.white,
                                  icon: Icon(_music ? Icons.volume_up_rounded : Icons.volume_mute_rounded),
                                ),
                                IconButton(
                                  tooltip: 'סגור',
                                  onPressed: () => Navigator.of(context).maybePop(),
                                  color: Colors.white,
                                  icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30),
                                ),
                              ],
                            ),
                            const Spacer(),
                            Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: _Pill(icon: Icons.open_in_full_rounded, label: 'פתח את התמונה', onTap: _openPhoto),
                            ),
                          ],
                        ),
                      ),
                    ),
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

/// The thin bars on top: done, filling, waiting.
class _Bars extends StatelessWidget {
  const _Bars({required this.count, required this.index, required this.clock});
  final int count, index;
  final Animation<double> clock;

  @override
  Widget build(BuildContext context) {
    // Many photos: one bar for the story and a counter, so the bars stay readable.
    if (count > 24) {
      return AnimatedBuilder(
        animation: clock,
        builder: (context, _) => ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(
            value: (index + clock.value) / count,
            minHeight: 3,
            color: Colors.white,
            backgroundColor: Colors.white24,
          ),
        ),
      );
    }
    return Row(
      children: [
        for (var k = 0; k < count; k++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: k == index
                    ? AnimatedBuilder(
                        animation: clock,
                        builder: (context, _) => LinearProgressIndicator(
                          value: clock.value,
                          minHeight: 3,
                          color: Colors.white,
                          backgroundColor: Colors.white30,
                        ),
                      )
                    : Container(height: 3, color: k < index ? Colors.white : Colors.white30),
              ),
            ),
          ),
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white.withValues(alpha: 0.18),
    shape: const StadiumBorder(),
    child: InkWell(
      customBorder: const StadiumBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 17, color: Colors.white),
            const SizedBox(width: 8),
            Text(
              label,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Picks up to [max] photos spread evenly over [ids] (kept in order).
List<int> spread(List<int> ids, int max) {
  if (ids.length <= max) return ids;
  return [for (var k = 0; k < max; k++) ids[(k * (ids.length - 1) / (max - 1)).round()]];
}
