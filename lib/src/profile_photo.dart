import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'glass.dart';
import 'model.dart';
import 'native.dart';
import 'people.dart';

/// The face of [person] in [photo]: where the face finder saw them, or the
/// middle of the photo when it did not.
Future<FaceRef> faceIn(String person, int photo) async {
  try {
    for (final f in await Native.photoFaces(photo)) {
      if (f['id'] == person) return FaceRef(photo, [for (final v in (f['box'] as List)) (v as num).toDouble()]);
    }
    for (final f in await Native.personFaces(person)) {
      if ((f['photo'] as num).toInt() == photo) {
        return FaceRef(photo, [for (final v in (f['box'] as List)) (v as num).toDouble()]);
      }
    }
  } catch (_) {}
  return FaceRef(photo, const [0.3, 0.25, 0.7, 0.65]);
}

/// Makes [photo] the profile photo of [person] at once, with a way to adjust it.
Future<void> setProfilePhoto(BuildContext context, PersonInfo person, int photo) async {
  HapticFeedback.mediumImpact();
  final face = await faceIn(person.id, photo);
  await model.setCover(person.id, face);
  if (!context.mounted) return;
  toast(
    context,
    'זו עכשיו תמונת הפרופיל של ${person.name}',
    action: SnackBarAction(
      label: 'כיוון',
      onPressed: () => editProfilePhoto(context, person, photo: photo),
    ),
  );
}

/// Opens the profile photo screen of [person], on [photo] if given.
Future<void> editProfilePhoto(BuildContext context, PersonInfo person, {int? photo}) async {
  final start = photo == null ? person.cover : await faceIn(person.id, photo);
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ProfilePhotoPage(person: person, start: start),
    ),
  );
}

/// Chooses a person's profile photo: any of their photos, moved and sized
/// with two fingers inside the circle, or back to the automatic choice.
class ProfilePhotoPage extends StatefulWidget {
  const ProfilePhotoPage({super.key, required this.person, required this.start});
  final PersonInfo person;
  final FaceRef start;

  @override
  State<ProfilePhotoPage> createState() => _ProfilePhotoPageState();
}

class _ProfilePhotoPageState extends State<ProfilePhotoPage> {
  late FaceRef _face = widget.start;
  ui.Image? _image;
  int _loading = -1;

  /// Middle and side of the square that shows, in the photo's own pixels.
  Offset _c = Offset.zero;
  double _side = 0;
  double _side0 = 0;

  List<FaceRef> _options = const [];

  @override
  void initState() {
    super.initState();
    _open(_face);
    Native.personFaces(widget.person.id)
        .then((list) {
          final faces = [
            for (final f in list)
              (
                FaceRef((f['photo'] as num).toInt(), [for (final v in (f['box'] as List)) (v as num).toDouble()]),
                ((f['q'] as num?)?.toDouble() ?? 0) * 1000 + ((f['px'] as num?)?.toDouble() ?? 0),
              ),
          ]..sort((a, b) => b.$2.compareTo(a.$2));
          if (mounted) setState(() => _options = [for (final f in faces.take(80)) f.$1]);
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _open(FaceRef face) async {
    _face = face;
    _loading = face.photo;
    setState(() {});
    final bytes = await Native.image(face.photo, 1600);
    if (bytes == null || !mounted || _loading != face.photo) return;
    final codec = await ui.instantiateImageCodec(bytes);
    final img = (await codec.getNextFrame()).image;
    if (!mounted || _loading != face.photo) {
      img.dispose();
      return;
    }
    final w = img.width.toDouble(), h = img.height.toDouble();
    final b = face.box.length < 4 ? const [0.3, 0.25, 0.7, 0.65] : face.box;
    // The same square the circles everywhere else show (see faceCrop).
    final side = math.min(math.max((b[2] - b[0]) * w, (b[3] - b[1]) * h) * 1.3, math.min(w, h));
    setState(() {
      _image?.dispose();
      _image = img;
      _loading = -1;
      _side = side;
      _c = Offset((b[0] + b[2]) / 2 * w, (b[1] + b[3]) / 2 * h);
      _clamp();
    });
  }

  void _clamp() {
    final img = _image;
    if (img == null) return;
    final w = img.width.toDouble(), h = img.height.toDouble();
    _side = _side.clamp(math.min(48.0, math.min(w, h)), math.min(w, h));
    _c = Offset(_c.dx.clamp(_side / 2, w - _side / 2), _c.dy.clamp(_side / 2, h - _side / 2));
  }

  /// The square as a face box, the way the rest of the app reads it.
  FaceRef _result() {
    final img = _image!;
    final w = img.width.toDouble(), h = img.height.toDouble();
    final half = _side / 1.3 / 2;
    return FaceRef(_face.photo, [(_c.dx - half) / w, (_c.dy - half) / h, (_c.dx + half) / w, (_c.dy + half) / h]);
  }

  Future<void> _save() async {
    await model.setCover(widget.person.id, _result());
    if (!mounted) return;
    HapticFeedback.lightImpact();
    Navigator.of(context).pop();
  }

  Future<void> _automatic() async {
    await model.setCover(widget.person.id, null);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final size = MediaQuery.sizeOf(context);
    final d = math.min(size.width - 80, 300.0);
    final own = model.hasOwnCover(widget.person.id);
    return Scaffold(
      backgroundColor: Aurora.night,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Aurora.text,
        title: Text('תמונת הפרופיל של ${widget.person.name}', style: const TextStyle(fontSize: 18)),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            const SizedBox(height: 18),
            Center(
              child: Container(
                width: d + 12,
                height: d + 12,
                padding: const EdgeInsets.all(5),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: SweepGradient(colors: [Aurora.lilac, Aurora.violet, Color(0xFF6E8BFF), Aurora.lilac]),
                  boxShadow: [BoxShadow(color: Color(0x668E6BFF), blurRadius: 28)],
                ),
                child: ClipOval(
                  child: ColoredBox(
                    color: Aurora.sheet,
                    child: GestureDetector(
                      onScaleStart: (_) => _side0 = _side,
                      onScaleUpdate: (e) {
                        if (_image == null) return;
                        setState(() {
                          final perPx = _side / d;
                          _c -= e.focalPointDelta * perPx;
                          if (e.pointerCount > 1) _side = _side0 / e.scale;
                          _clamp();
                        });
                      },
                      child: SizedBox.square(
                        dimension: d,
                        child: _image == null
                            ? const Center(child: CircularProgressIndicator(strokeWidth: 2, color: Aurora.lilac))
                            : CustomPaint(painter: _Crop(_image!, _c, _side)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text('הזז ושנה גודל בשתי אצבעות', style: t.bodyMedium?.copyWith(color: Aurora.muted)),
            const SizedBox(height: 22),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  'תמונות של ${widget.person.name}',
                  style: t.titleSmall?.copyWith(color: Aurora.text, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 76,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: _options.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  final f = _options[i];
                  final on = f.photo == _face.photo;
                  return GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      _open(f);
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: on ? Aurora.lilac : Colors.transparent, width: 2),
                      ),
                      child: FaceAvatar(f, size: 64),
                    ),
                  );
                },
              ),
            ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Row(
                children: [
                  if (own)
                    Expanded(
                      child: TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Aurora.muted),
                        onPressed: _automatic,
                        icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                        label: const Text('בחירה אוטומטית'),
                      ),
                    ),
                  if (own) const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Aurora.lilac,
                        foregroundColor: Aurora.night,
                        minimumSize: const Size.fromHeight(50),
                      ),
                      onPressed: _image == null ? null : _save,
                      icon: const Icon(Icons.check_rounded),
                      label: const Text('שמירה', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Crop extends CustomPainter {
  const _Crop(this.image, this.c, this.side);
  final ui.Image image;
  final Offset c;
  final double side;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromCenter(center: c, width: side, height: side);
    canvas.drawImageRect(image, src, Offset.zero & size, Paint()..filterQuality = FilterQuality.medium);
  }

  @override
  bool shouldRepaint(_Crop old) => old.image != image || old.c != c || old.side != side;
}
