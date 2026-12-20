// Long press on a photo: it pops up big over a blurred background, with a
// few actions under it, without leaving the grid.

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'format.dart';
import 'grid.dart';
import 'learning.dart';
import 'model.dart';
import 'native.dart';
import 'thumbs.dart';
import 'when_where.dart';

Future<void> showPeek(BuildContext context, List<int> ids, int index) {
  HapticFeedback.mediumImpact();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'סגור',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (_, _, _) => _Peek(ids: ids, index: index, parent: context),
    transitionBuilder: (_, a, _, child) {
      final c = CurvedAnimation(parent: a, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn);
      return BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16 * a.value, sigmaY: 16 * a.value),
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.45 * a.value),
          child: FadeTransition(
            opacity: a,
            child: ScaleTransition(scale: Tween(begin: 0.86, end: 1.0).animate(c), child: child),
          ),
        ),
      );
    },
  );
}

class _Peek extends StatefulWidget {
  const _Peek({required this.ids, required this.index, required this.parent});
  final List<int> ids;
  final int index;
  final BuildContext parent;

  @override
  State<_Peek> createState() => _PeekState();
}

class _PeekState extends State<_Peek> {
  Uint8List? _full;
  String? _place;
  double _ratio = 1;

  int get _id => widget.ids[widget.index];

  @override
  void initState() {
    super.initState();
    Native.image(_id, 1200)
        .then((b) async {
          if (b == null || !mounted) return;
          final img = await decodeImageFromList(b);
          if (!mounted) return;
          setState(() {
            _full = b;
            _ratio = img.width / img.height;
          });
        })
        .catchError((_) {});
    Native.places([_id])
        .then((p) {
          if (p.length == 2 && mounted) setState(() => _place = placeName(p[0], p[1]));
        })
        .catchError((_) {});
  }

  void _close() => Navigator.of(context).pop();

  void _run(Future<void> Function() f) {
    _close();
    f();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final d = model.dateOf(_id);
    final maxW = size.width - 40;
    final maxH = size.height * 0.56;
    var w = maxW, h = maxW / _ratio;
    if (h > maxH) {
      h = maxH;
      w = h * _ratio;
    }
    final parent = widget.parent;
    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _close,
        child: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (d != null || _place != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      [if (d != null) '${dayLabel(d)} · ${timeLabel(d)}', ?_place].join(' · '),
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 15),
                    ),
                  ),
                GestureDetector(
                  onTap: () => _run(() async => openPhotos(parent, widget.ids, widget.index)),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOut,
                    width: w,
                    height: h,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: const [BoxShadow(color: Color(0x88000000), blurRadius: 30, offset: Offset(0, 12))],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          PhotoThumb(_id),
                          if (_full != null) Image.memory(_full!, fit: BoxFit.cover, gaplessPlayback: true),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Material(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(22),
                  clipBehavior: Clip.antiAlias,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _act(
                          Icons.open_in_full_rounded,
                          'פתח',
                          () => _run(() async => openPhotos(parent, widget.ids, widget.index)),
                        ),
                        _act(Icons.share_outlined, 'שתף', () => _run(() => sharePhotos(parent, [_id]))),
                        _act(Icons.auto_awesome_outlined, 'דומות', () => _run(() => model.findSimilar(_id))),
                        if (model.mode == Mode.search && model.searchWords.isNotEmpty)
                          _act(Icons.thumb_down_alt_outlined, 'לא זה', () => _run(() => askCorrection(parent, _id)))
                        else
                          _act(
                            Icons.check_circle_outline_rounded,
                            'בחר',
                            () => _run(() async => model.startSelecting(_id)),
                          ),
                        _act(
                          Icons.delete_outline_rounded,
                          'מחק',
                          () => _run(() async => deletePhotos(parent, [_id])),
                          danger: true,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _act(IconData icon, String label, VoidCallback onTap, {bool danger = false}) {
    final cs = Theme.of(context).colorScheme;
    final color = danger ? cs.error : cs.onSurface;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: SizedBox(
        width: 62,
        height: 60,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
