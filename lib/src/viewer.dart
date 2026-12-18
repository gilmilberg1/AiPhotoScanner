
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'model.dart';
import 'native.dart';
import 'thumbs.dart';

/// Full-screen photos; swipe sideways between them, pinch to zoom.
class Viewer extends StatefulWidget {
  const Viewer({super.key, required this.ids, required this.index});
  final List<int> ids;
  final int index;

  @override
  State<Viewer> createState() => _ViewerState();
}

class _ViewerState extends State<Viewer> {
  late final PageController _pages = PageController(initialPage: widget.index);
  late int _index = widget.index;
  bool _bars = true;
  bool _zoomed = false;

  int get _id => widget.ids[_index];

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.ids.length;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          PageView.builder(
            controller: _pages,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
            itemCount: count,
            onPageChanged: (i) => setState(() {
              _index = i;
              _zoomed = false;
            }),
            itemBuilder: (_, i) => _FullPhoto(
              id: widget.ids[i],
              onTap: () => setState(() => _bars = !_bars),
              onZoom: (z) {
                if (z != _zoomed) setState(() => _zoomed = z);
              },
            ),
          ),
          AnimatedOpacity(
            opacity: _bars ? 1 : 0,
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
                        Text(
                          '${_index + 1} מתוך $count',
                          style: const TextStyle(color: Colors.white, fontSize: 16),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.info_outline_rounded),
                          color: Colors.white,
                          tooltip: 'פרטים',
                          onPressed: () => showInfo(context, _id),
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  _bar(
                    top: false,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _action(Icons.copy_rounded, 'העתק', () => copyPhoto(context, _id, offerMore: false)),
                        _action(Icons.share_outlined, 'שתף', () => sharePhotos(context, [_id])),
                        _action(Icons.open_in_new_rounded, 'פתח', () => openPhoto(context, _id)),
                        _action(Icons.auto_awesome_outlined, 'דומות', () async {
                          final id = _id;
                          Navigator.pop(context);
                          await model.findSimilar(id);
                        }),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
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

  Widget _action(IconData icon, String label, VoidCallback onTap) => InkResponse(
    onTap: onTap,
    radius: 36,
    child: Padding(
      padding: const EdgeInsets.all(8),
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
  const _FullPhoto({required this.id, required this.onTap, required this.onZoom});
  final int id;
  final VoidCallback onTap;
  final ValueChanged<bool> onZoom;

  @override
  State<_FullPhoto> createState() => _FullPhotoState();
}

class _FullPhotoState extends State<_FullPhoto> {
  final _transform = TransformationController();
  Uint8List? _full;

  @override
  void initState() {
    super.initState();
    _transform.addListener(() => widget.onZoom(_transform.value.getMaxScaleOnAxis() > 1.01));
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
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final full = _full;
    return GestureDetector(
      onTap: widget.onTap,
      onDoubleTap: () {
        _transform.value = _transform.value.getMaxScaleOnAxis() > 1.01
            ? Matrix4.identity()
            : Matrix4.diagonal3Values(2.5, 2.5, 1);
      },
      child: InteractiveViewer(
        transformationController: _transform,
        maxScale: 6,
        child: Hero(
          tag: 'photo-${widget.id}',
          child: Stack(
            fit: StackFit.expand,
            children: [
              PhotoThumb(widget.id, fit: BoxFit.contain, background: false),
              if (full != null)
                Image.memory(full, fit: BoxFit.contain, gaplessPlayback: true),
            ],
          ),
        ),
      ),
    );
  }
}
