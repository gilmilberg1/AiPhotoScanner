import 'shortcuts.dart';

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'assign_person.dart';
import 'people_page.dart';
import 'format.dart';
import 'grid.dart';
import 'model.dart';
import 'native.dart';
import 'photo_info.dart';
import 'thumbs.dart';

/// Full-screen photos. Swipe sideways between them, down to close, up for the
/// details (when, where, who, similar); pinch or double-tap to zoom.
class Viewer extends StatefulWidget {
  const Viewer({super.key, required this.ids, required this.index, this.action});
  final List<int> ids;
  final int index;

  /// What belongs to where the photo came from, like "not this" in a search.
  final PhotoAction? action;

  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> with SingleTickerProviderStateMixin {
  late final List<int> _ids = List.of(widget.ids);
  late final PageController _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;
  bool _bars = true;
  bool _zoomed = false;

  /// How small the photo is pinched (1 is full size); the black fades with it.
  double _shrink = 1;

  // Vertical swipe: down closes, up opens the actions.
  int? _pointer;
  Offset _start = Offset.zero;
  double _dy = 0;
  bool _vertical = false;
  late final AnimationController _back = AnimationController(vsync: this, duration: const Duration(milliseconds: 180))
    ..addListener(() => setState(() => _dy = _backFrom * (1 - _back.value)));
  double _backFrom = 0;

  List<Map> _faces = const [];
  Future<void> _showFaces() async {
    if (_faces.isNotEmpty) {
      setState(() => _faces = []);
      return;
    }
    final id = _id;
    final faces = await Native.photoFaces(id).catchError((_) => <Map>[]);
    if (!mounted || id != _id) return;
    if (faces.isEmpty) {
      toast(context, 'לא נמצאו פנים בתמונה הזאת');
      return;
    }
    setState(() => _faces = faces);
  }

  int get _id => _ids[_index];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _pages.dispose();
    _back.dispose();
    super.dispose();
  }

  void _down(PointerDownEvent e) {
    if (_pointer != null) {
      // A second finger: a pinch, not a swipe.
      _pointer = -1;
      _settle();
      return;
    }
    _pointer = e.pointer;
    _start = e.position;
    _vertical = false;
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer || _zoomed) return;
    final d = e.position - _start;
    if (!_vertical) {
      if (d.dy.abs() > 18 && d.dy.abs() > d.dx.abs() * 1.6) {
        _vertical = true;
        _back.stop();
      } else {
        return;
      }
    }
    setState(() => _dy = d.dy);
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer && _pointer != -1) return;
    final wasVertical = _vertical;
    final dy = _dy;
    _pointer = null;
    _vertical = false;
    if (!wasVertical) return;
    if (e is PointerCancelEvent) {
      _settle();
      return;
    }
    if (dy > 120) {
      HapticFeedback.lightImpact();
      Navigator.pop(context);
      return;
    }
    if (dy < -80) {
      HapticFeedback.selectionClick();
      _settle();
      _info();
      return;
    }
    _settle();
  }

  void _settle() {
    _backFrom = _dy;
    _back.forward(from: 0);
  }

  void _removed(int id) {
    _faces = [];
    final i = _ids.indexOf(id);
    if (i < 0) return;
    setState(() {
      _ids.removeAt(i);
      if (_ids.isEmpty) return;
      _index = _index.clamp(0, _ids.length - 1);
    });
    if (_ids.isEmpty) Navigator.pop(context);
  }

  Future<void> _actions() async {
    await showPhotoActions(
      context,
      _id,
      afterSimilar: () {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
      },
      onDeleted: _removed,
    );
    if (!mounted) return;
    if (model.selecting) {
      Navigator.pop(context);
    } else {
      setState(() {});
    }
  }

  Future<void> _info() => showPhotoInfo(
    context,
    _id,
    onDeleted: _removed,
    onSimilar: () async {
      final id = _id;
      if (mounted) Navigator.pop(context);
      await model.findSimilar(id);
    },
  );

  Future<void> _delete() async {
    final id = _id;
    final gone = await deletePhotos(context, [id]);
    if (gone.isNotEmpty) _removed(id);
  }

  @override
  Widget build(BuildContext context) {
    if (_ids.isEmpty) return const Scaffold(backgroundColor: Colors.black);
    final count = _ids.length;
    final fade = math.min((1 - (_dy.abs() / 400)).clamp(0.3, 1.0), ((_shrink - .35) / .65).clamp(0.15, 1.0));
    return Scaffold(
      backgroundColor: Colors.black.withValues(alpha: fade),
      body: Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: _up,
        child: Stack(
          children: [
            Transform.translate(
              offset: Offset(0, _dy),
              child: Transform.scale(
                scale: _dy > 0 ? (1 - _dy / 1600).clamp(0.8, 1.0) : 1,
                // A sideways swipe waits for a clearer move before it turns
                // the page, so a finger that slides a little as a pinch
                // begins still leaves room for the pinch.
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 32)),
                  child: PageView.builder(
                    controller: _pages,
                    physics: _zoomed || _vertical ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
                    itemCount: count,
                    onPageChanged: (i) => setState(() {
                      _faces = [];
                      _index = i;
                      _zoomed = false;
                    }),
                    itemBuilder: (_, i) {
                      final id = _ids[i];
                      final photo = _FullPhoto(
                        key: ValueKey(id),
                        faces: i == _index ? _faces : const [],
                        refresh: () async {
                          if (!mounted || id != _id) return;
                          _faces = [];
                          await _showFaces();
                        },
                        id: id,
                        onTap: () => setState(() => _bars = !_bars),
                        onZoom: (z) {
                          if (z != _zoomed) setState(() => _zoomed = z);
                        },
                        onShrink: (v) {
                          if (v != _shrink) setState(() => _shrink = v);
                        },
                        onClose: () {
                          HapticFeedback.lightImpact();
                          Navigator.pop(context);
                        },
                      );
                      if (!model.isVideo(id)) return photo;
                      // A video: its picture, and a big play button that starts it at the moment found.
                      return Stack(
                        fit: StackFit.expand,
                        children: [
                          photo,
                          Center(
                            child: Material(
                              color: Colors.black.withValues(alpha: 0.45),
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => Native.playVideo(id, model.videoMs[id] ?? 0),
                                child: const Padding(
                                  padding: EdgeInsets.all(18),
                                  child: Icon(Icons.play_arrow_rounded, color: Colors.white, size: 52),
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
            AnimatedOpacity(
              opacity: _bars && _dy.abs() < 20 && _shrink > .97 ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: IgnorePointer(
                ignoring: !_bars,
                child: Column(
                  children: [
                    _bar(
                      top: true,
                      child: Row(
                        children: [
                          IconButton(
                            icon: const Icon(Icons.arrow_back_rounded),
                            color: Colors.white,
                            onPressed: () => Navigator.pop(context),
                          ),
                          Expanded(
                            child: InkWell(
                              onTap: model.dateOf(_id) == null ? null : () => openDay(context, model.dateOf(_id)!),
                              child: _title(count),
                            ),
                          ),
                          if (!model.isVideo(_id))
                            IconButton(
                              tooltip: 'זיהוי פנים',
                              onPressed: _showFaces,
                              icon: Icon(Icons.face_outlined, color: _faces.isEmpty ? Colors.white : Colors.amber),
                            ),
                          IconButton(
                            tooltip: 'מועדפים',
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              model.toggleFavorites([_id]);
                              setState(() {});
                            },
                            icon: Icon(
                              model.favorites.contains(_id) ? Icons.favorite : Icons.favorite_border,
                              color: Colors.white,
                            ),
                          ),
                          if (count > 1)
                            IconButton(
                              tooltip: 'השוואה',
                              icon: const Icon(Icons.compare, color: Colors.white),
                              onPressed: () => compare(context, [_id, ..._ids.where((x) => x != _id)]),
                            ),
                          IconButton(
                            icon: const Icon(Icons.info_outline_rounded),
                            color: Colors.white,
                            tooltip: 'פרטים',
                            onPressed: _info,
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    _bar(
                      top: false,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (count > 1) _Filmstrip(ids: _ids, index: _index, onPick: _jump),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(32),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                              child: Container(
                                color: Colors.white.withValues(alpha: 0.12),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    _action(Icons.share_outlined, 'שתף', () => sharePhotos(context, [_id])),
                                    _action(Icons.auto_awesome_outlined, 'דומות', () async {
                                      final id = _id;
                                      Navigator.pop(context);
                                      await model.findSimilar(id);
                                    }),
                                    _action(Icons.more_horiz_rounded, 'עוד', _actions),
                                    if (widget.action case final a?)
                                      _action(a.icon, a.label, () async {
                                        final id = _id;
                                        if (await a.run(context, [id]) && mounted) _removed(id);
                                      }),
                                    _action(Icons.delete_outline_rounded, 'מחק', _delete),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The day and time the photo was taken, and where it is in the list.
  Widget _title(int count) {
    final d = model.dateOf(_id);
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          d == null ? '${_index + 1} מתוך $count' : dayLabel(d),
          style: t.titleMedium?.copyWith(color: Colors.white),
          overflow: TextOverflow.ellipsis,
        ),
        if (d != null)
          Text('${timeLabel(d)} · ${_index + 1} מתוך $count', style: t.bodySmall?.copyWith(color: Colors.white70)),
      ],
    );
  }

  Widget _bar({required bool top, required Widget child}) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: top ? Alignment.topCenter : Alignment.bottomCenter,
        end: top ? Alignment.bottomCenter : Alignment.topCenter,
        colors: [Colors.black.withValues(alpha: 0.7), Colors.transparent],
      ),
    ),
    child: SafeArea(
      top: top,
      bottom: !top,
      child: Padding(padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4), child: child),
    ),
  );

  void _jump(int i) {
    HapticFeedback.selectionClick();
    _pages.jumpToPage(i);
  }

  Widget _action(IconData icon, String label, VoidCallback onTap) => InkResponse(
    onTap: onTap,
    radius: 32,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white),
          const SizedBox(height: 4),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
      ),
    ),
  );
}

class _FullPhoto extends StatefulWidget {
  const _FullPhoto({
    super.key,
    required this.id,
    required this.onTap,
    required this.onZoom,
    required this.faces,
    required this.refresh,
    required this.onShrink,
    required this.onClose,
  });
  final List<Map> faces;

  /// While pinched smaller than the screen: how small (1 is full size).
  final ValueChanged<double> onShrink;

  /// Pinched small enough and let go: close the photo.
  final VoidCallback onClose;
  final VoidCallback refresh;
  final int id;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoom;

  @override
  State<_FullPhoto> createState() => _FullPhotoState();
}

class _FullPhotoState extends State<_FullPhoto> with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final AnimationController _zoomAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  Animation<Matrix4>? _zoomTween;
  Offset _tap = Offset.zero;
  Uint8List? _full;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(() {
      final z = _transform.value.getMaxScaleOnAxis() > 1.01;
      if (z != _zoomed) setState(() => _zoomed = z);
      widget.onZoom(z);
    });
    _zoomAnim.addListener(() {
      final t = _zoomTween;
      if (t != null) _transform.value = t.value;
    });
    _load();
  }

  Future<void> _load() async {
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final side = (view.physicalSize.longestSide * 1.25).clamp(1280, 3072).round();
    final b = await Native.image(widget.id, side).catchError((_) => null);
    if (mounted && b != null) setState(() => _full = b);
  }

  @override
  void dispose() {
    _zoomAnim.dispose();
    _transform.dispose();
    super.dispose();
  }

  Widget _target(BuildContext c, BoxConstraints box, Map f) {
    final b = List<double>.from((f['box'] as List).map((x) => (x as num).toDouble()));
    final name = f['name'] as String? ?? '';
    final pid = f['id'] as String? ?? '';
    return Positioned.fromRect(
      rect: Rect.fromLTRB(b[0] * box.maxWidth, b[1] * box.maxHeight, b[2] * box.maxWidth, b[3] * box.maxHeight),
      child: Semantics(
        label: name.isEmpty ? 'פנים ללא שם' : name,
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => shortcuts(c, name.isEmpty ? 'ללא שם' : name, [
            if (model.people.byId(pid) != null)
              (
                Icons.person,
                'לכל התמונות',
                () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => PersonPage(id: pid))),
              ),
            (
              Icons.how_to_reg,
              'שיוך הפנים לאדם',
              () async {
                await assignFace(c, widget.id, [f]);
                if (mounted) widget.refresh();
              },
            ),
          ]),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: box.maxWidth * .005),
              borderRadius: BorderRadius.circular(box.maxWidth * .025),
              color: Colors.white10,
            ),
          ),
        ),
      ),
    );
  }

  Size _box = Size.zero;
  Matrix4 _from = Matrix4.identity();
  Offset _focal = Offset.zero;
  bool _pinched = false;

  // The photo is only ever scaled evenly and moved, so the first entry is its scale.
  double get _scale => _transform.value.storage[0];
  Offset get _shift => Offset(_transform.value.getTranslation().x, _transform.value.getTranslation().y);

  Matrix4 _matrix(double scale, Offset shift) => Matrix4.identity()
    ..translateByDouble(shift.dx, shift.dy, 0, 1)
    ..scaleByDouble(scale, scale, 1, 1);

  /// Keeps a zoomed photo covering the screen: no empty edges.
  Offset _clamp(double scale, Offset shift) {
    if (scale <= 1) return Offset(_box.width * (1 - scale) / 2, _box.height * (1 - scale) / 2);
    return Offset(shift.dx.clamp(_box.width * (1 - scale), 0), shift.dy.clamp(_box.height * (1 - scale), 0));
  }

  void _scaleStart(ScaleStartDetails d) {
    _zoomAnim.stop();
    _from = _transform.value.clone();
    _focal = d.localFocalPoint;
    _pinched = false;
  }

  void _scaleUpdate(ScaleUpdateDetails d) {
    final s0 = _from.storage[0];
    final t0 = Offset(_from.getTranslation().x, _from.getTranslation().y);
    if (d.pointerCount >= 2) {
      _pinched = true;
      // Below full size the photo follows the fingers and shrinks, ready to close.
      final scale = (s0 * d.scale).clamp(.35, 6.0);
      // The point of the photo under the fingers stays under the fingers.
      var shift = d.localFocalPoint - (_focal - t0) * (scale / s0);
      if (scale >= 1) shift = _clamp(scale, shift);
      _transform.value = _matrix(scale, shift);
      widget.onShrink(math.min(1, scale));
    } else if (s0 > 1.01 && !_pinched) {
      // One finger on a zoomed photo moves it around.
      _transform.value = _matrix(s0, _clamp(s0, t0 + d.localFocalPoint - _focal));
    }
  }

  void _scaleEnd(ScaleEndDetails d) {
    final scale = _scale;
    if (scale < .8) {
      // Pinched small and let go: the photo flies back into its place.
      widget.onClose();
      return;
    }
    final end = scale < 1 ? Matrix4.identity() : _matrix(scale, _clamp(scale, _shift));
    widget.onShrink(1);
    _animateTo(end);
  }

  void _animateTo(Matrix4 end) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _transform.value = end;
      return;
    }
    _zoomTween = Matrix4Tween(
      begin: _transform.value,
      end: end,
    ).animate(CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOutCubic));
    _zoomAnim.forward(from: 0);
  }

  /// Double tap: zoom in around the finger, or back out.
  void _doubleTap() {
    final end = _transform.value.getMaxScaleOnAxis() > 1.01
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(-_tap.dx * 1.5, -_tap.dy * 1.5, 0, 1)
            ..scaleByDouble(2.5, 2.5, 1, 1));
    _animateTo(end);
  }

  @override
  Widget build(BuildContext context) {
    final full = _full;
    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTapDown: (d) => _tap = d.localPosition,
      onDoubleTap: _doubleTap,
      child: RawGestureDetector(
        gestures: {
          _PinchRecognizer: GestureRecognizerFactoryWithHandlers<_PinchRecognizer>(_PinchRecognizer.new, (r) {
            r
              ..canPan = (() => _scale > 1.01)
              ..onStart = _scaleStart
              ..onUpdate = _scaleUpdate
              ..onEnd = _scaleEnd;
          }),
        },
        child: LayoutBuilder(
          builder: (context, box) {
            _box = box.biggest;
            return ClipRect(
              child: ValueListenableBuilder<Matrix4>(
                valueListenable: _transform,
                builder: (context, m, child) =>
                    Transform(key: ValueKey('zoom-${widget.id}'), transform: m, child: child),
                child: Hero(
                  tag: 'photo-${widget.id}',
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PhotoThumb(widget.id, fit: BoxFit.contain, background: false),
                      if (full != null)
                        FittedBox(
                          fit: BoxFit.contain,
                          child: Stack(
                            children: [
                              Image.memory(full, gaplessPlayback: true),
                              if (widget.faces.isNotEmpty)
                                Positioned.fill(
                                  child: LayoutBuilder(
                                    builder: (c, box) =>
                                        Stack(children: [for (final f in widget.faces) _target(c, box, f)]),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A pinch claims the touch the moment a second finger lands, before the
/// sideways swipe between photos can take it. One finger is left to the swipe
/// (and, when zoomed in, moves the photo around).
class _PinchRecognizer extends ScaleGestureRecognizer {
  final _down = <int>{};

  /// Whether one finger may move the photo (it is zoomed in).
  bool Function() canPan = () => false;

  @override
  void resolve(GestureDisposition disposition) {
    // One finger on a photo at full size belongs to the swipes, never to us.
    if (disposition == GestureDisposition.accepted && _down.length < 2 && !canPan()) return;
    super.resolve(disposition);
  }

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    _down.add(event.pointer);
    if (_down.length >= 2) resolve(GestureDisposition.accepted);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _down.clear();
    super.didStopTrackingLastPointer(pointer);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) _down.remove(event.pointer);
    super.handleEvent(event);
  }
}

/// Small photos under the big one: where you are, and a tap to jump.
class _Filmstrip extends StatefulWidget {
  const _Filmstrip({required this.ids, required this.index, required this.onPick});
  final List<int> ids;
  final int index;
  final ValueChanged<int> onPick;

  @override
  State<_Filmstrip> createState() => _FilmstripState();
}

class _FilmstripState extends State<_Filmstrip> {
  static const _w = 40.0, _sel = 56.0, _gap = 3.0;
  late final ScrollController _scroll = ScrollController(initialScrollOffset: _offset(widget.index));

  double _offset(int i) => i * (_w + _gap);

  @override
  void didUpdateWidget(_Filmstrip old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index && _scroll.hasClients) {
      _scroll.animateTo(
        _offset(widget.index).clamp(0, _scroll.position.maxScrollExtent),
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: _sel,
      child: LayoutBuilder(
        builder: (context, c) {
          final side = (c.maxWidth - _sel) / 2;
          return ListView.builder(
            controller: _scroll,
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: side),
            itemCount: widget.ids.length,
            itemExtent: _w + _gap,
            itemBuilder: (context, i) {
              final on = i == widget.index;
              return GestureDetector(
                onTap: () => widget.onPick(i),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutBack,
                    width: _w,
                    height: on ? _sel : _w + 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(on ? 8 : 4),
                      border: on ? Border.all(color: Colors.white, width: 2) : null,
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(on ? 6 : 4),
                      child: Opacity(opacity: on ? 1 : 0.7, child: PhotoThumb(widget.ids[i])),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
