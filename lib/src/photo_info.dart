// Swipe up on a photo: when and where it was taken, who is in it, similar
// photos, the file details and what you can do with it.

import 'assign_person.dart';
import 'package:flutter/material.dart';

import 'actions.dart';
import 'cleanup_logic.dart';
import 'format.dart';
import 'grid.dart';
import 'model.dart';
import 'native.dart';
import 'people.dart';
import 'people_page.dart';
import 'profile_photo.dart';
import 'thumbs.dart';
import 'when_where.dart';

Future<void> showPhotoInfo(BuildContext context, int id, {ValueChanged<int>? onDeleted, VoidCallback? onSimilar}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.62,
      minChildSize: 0.3,
      maxChildSize: 0.95,
      builder: (context, scroll) => _Info(id: id, scroll: scroll, onDeleted: onDeleted, onSimilar: onSimilar),
    ),
  );
}

class _Info extends StatefulWidget {
  const _Info({required this.id, required this.scroll, this.onDeleted, this.onSimilar});
  final int id;
  final ScrollController scroll;
  final ValueChanged<int>? onDeleted;
  final VoidCallback? onSimilar;

  @override
  State<_Info> createState() => _InfoState();
}

class _InfoState extends State<_Info> {
  Map _file = const {};
  String? _place;
  bool _placeKnown = false;
  List<Map> _faces = const [];
  List<int> _similar = const [];

  @override
  void initState() {
    super.initState();
    final id = widget.id;
    Native.info(id).then((v) => mounted ? setState(() => _file = v) : null).catchError((_) => null);
    Native.places([id])
        .then((p) {
          if (!mounted) return;
          setState(() {
            _placeKnown = true;
            if (p.length == 2) _place = placeName(p[0], p[1]);
          });
        })
        .catchError((_) {});
    Native.photoFaces(id).then((f) => mounted ? setState(() => _faces = f) : null).catchError((_) => null);
    Native.similar(id)
        .then((r) {
          if (mounted) setState(() => _similar = r.ids.where((x) => x != id).take(12).toList());
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final d = model.dateOf(widget.id);
    final people = <(String, String, FaceRef)>[];
    final seen = <String>{};
    for (final f in _faces) {
      final pid = f['id'] as String? ?? '';
      if (pid.isEmpty || !seen.add(pid)) continue;
      final box = [for (final v in (f['box'] as List)) (v as num).toDouble()];
      people.add((pid, f['name'] as String? ?? '', FaceRef(widget.id, box)));
    }
    people.sort((a, b) => (a.$2.isEmpty ? 1 : 0).compareTo(b.$2.isEmpty ? 1 : 0));
    final size = _file['size'] as num?;
    final w = _file['width'] as num?, h = _file['height'] as num?;
    final mp = w != null && h != null && w > 0 ? (w * h / 1e6) : null;
    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Text(d == null ? 'תאריך לא ידוע' : _longDate(d), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
        if (d != null) Text(timeLabel(d), style: t.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 16),
        _Line(
          icon: Icons.place_outlined,
          color: Colors.redAccent,
          title: _place ?? (_placeKnown ? 'אין מיקום שמור' : '…'),
          subtitle: _place == null && _placeKnown
              ? (model.scan.location ? 'בתמונה הזו לא נשמר מיקום' : 'אפשר לאפשר קריאת מיקום בחיפוש לפי מקום')
              : null,
        ),
        if (people.isNotEmpty) ...[
          const SizedBox(height: 18),
          Text('מי בתמונה', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          SizedBox(
            height: 92,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: people.length,
              separatorBuilder: (_, _) => const SizedBox(width: 14),
              itemBuilder: (context, i) {
                final (pid, name, face) = people[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(36),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PersonPage(id: pid))),
                  child: SizedBox(
                    width: 68,
                    child: Column(
                      children: [
                        FaceAvatar(face, size: 60),
                        const SizedBox(height: 6),
                        Text(
                          name.isEmpty ? 'מי זה?' : name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.labelMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: name.isEmpty ? cs.onSurfaceVariant : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          for (final (pid, name, face) in people.where((x) => x.$2.isNotEmpty).take(3))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                icon: const Icon(Icons.account_circle_outlined, size: 18),
                label: Text('לקבוע כתמונת הפרופיל של $name'),
                onPressed: () async {
                  final person = model.people.byId(pid);
                  if (person == null) return;
                  await model.setCover(pid, face);
                  if (!context.mounted) return;
                  toast(
                    context,
                    'זו עכשיו תמונת הפרופיל של $name',
                    action: SnackBarAction(
                      label: 'כיוון',
                      onPressed: () => editProfilePhoto(context, person, photo: widget.id),
                    ),
                  );
                },
              ),
            ),
        ],
        if (_faces.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('assign-face'),
              style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
              icon: const Icon(Icons.person_add_alt_1_rounded, size: 18),
              label: Text(people.isEmpty ? 'לשייך לאדם' : 'מישהו לא זוהה? לשייך לאדם'),
              onPressed: () async {
                await assignFace(context, widget.id, _faces);
                if (!mounted) return;
                final f = await Native.photoFaces(widget.id).catchError((_) => <Map>[]);
                if (mounted) setState(() => _faces = f);
              },
            ),
          ),
        if (_similar.isNotEmpty) ...[
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: Text('דומות', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              ),
              TextButton(
                onPressed: () {
                  Navigator.pop(context);
                  widget.onSimilar?.call();
                },
                child: const Text('הצג הכל'),
              ),
            ],
          ),
          SizedBox(
            height: 84,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _similar.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, i) => GestureDetector(
                onTap: () => openPhotos(context, _similar, i),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox.square(dimension: 84, child: PhotoThumb(_similar[i])),
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        Text('הקובץ', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (size != null) _Chip(Icons.sd_storage_outlined, bytesText(size.toInt())),
            if (mp != null) _Chip(Icons.photo_size_select_large_rounded, '${mp.toStringAsFixed(1)} MP · $w×$h'),
            if (_file['folder'] != null) _Chip(Icons.folder_outlined, '${_file['folder']}'),
          ],
        ),
        if (_file['name'] != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${_file['name']}',
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.right,
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        const SizedBox(height: 22),
        Row(
          children: [
            _Action(Icons.share_outlined, 'שתף', () => sharePhotos(context, [widget.id])),
            _Action(Icons.copy_rounded, 'העתק', () => copyPhoto(context, widget.id)),
            _Action(Icons.open_in_new_rounded, 'בגלריה', () => openPhoto(context, widget.id)),
            _Action(Icons.delete_outline_rounded, 'מחק', () async {
              final gone = await deletePhotos(context, [widget.id]);
              if (gone.isNotEmpty) {
                widget.onDeleted?.call(widget.id);
                if (context.mounted) Navigator.pop(context);
              }
            }, danger: true),
          ],
        ),
      ],
    );
  }

  static String _longDate(DateTime d) =>
      '${hebrewDays[d.weekday - 1]}, ${d.day} ב${hebrewMonths[d.month - 1]} ${d.year}';
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.color, required this.title, this.subtitle});
  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: color.withValues(alpha: 0.16),
          child: Icon(icon, color: color),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              if (subtitle != null) Text(subtitle!, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 6),
          Flexible(child: Text(text, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.label, this.onTap, {this.danger = false});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final color = danger ? cs.error : cs.primary;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: color.withValues(alpha: 0.14),
                child: Icon(icon, color: color),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
