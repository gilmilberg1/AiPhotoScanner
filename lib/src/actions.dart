import 'shortcuts.dart';

import 'package:flutter/material.dart';

import 'learning.dart';
import 'assign_person.dart';
import 'model.dart';
import 'native.dart';
import 'thumbs.dart';
import 'undo_bar.dart';

void toast(BuildContext context, String text, {SnackBarAction? action}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  // Every undo gets the same five seconds and the ring that counts them.
  if (action != null && action.label == 'ביטול') {
    m.showSnackBar(undoBar(text, action.onPressed));
    return;
  }
  m.showSnackBar(
    SnackBar(
      content: Text(text),
      action: action,
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      persist: false,
    ),
  );
}

Future<void> copyPhoto(BuildContext context, int id, {bool offerMore = true}) async {
  try {
    await Native.copy(id);
    if (!context.mounted) return;
    toast(
      context,
      'התמונה הועתקה. אפשר להדביק אותה בכל אפליקציה',
      action: offerMore ? SnackBarAction(label: 'עוד', onPressed: () => showPhotoActions(context, id)) : null,
    );
  } catch (e) {
    if (context.mounted) toast(context, 'ההעתקה נכשלה');
  }
}

Future<void> sharePhotos(BuildContext context, List<int> ids) async {
  if (ids.length > 100) {
    toast(context, 'אפשר לשתף עד 100 תמונות בכל פעם');
    return;
  }
  try {
    await Native.share(ids);
  } catch (_) {
    if (context.mounted) toast(context, 'השיתוף נכשל');
  }
}

Future<void> openPhoto(BuildContext context, int id) async {
  final ok = await Native.open(id);
  if (!ok && context.mounted) toast(context, 'לא נמצאה אפליקציה שפותחת תמונות');
}

String _bytes(num b) {
  if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  return '${(b / 1024).round()} KB';
}

String _date(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year}  ${two(d.hour)}:${two(d.minute)}';
}

Future<void> showInfo(BuildContext context, int id) async {
  final info = await Native.info(id);
  if (!context.mounted) return;
  final rows = <(IconData, String, String)>[
    if (info['name'] != null) (Icons.image_outlined, 'שם', '${info['name']}'),
    if (info['date'] != null) (Icons.event_outlined, 'צולם', _date((info['date'] as num).toInt())),
    if (info['size'] != null) (Icons.sd_storage_outlined, 'גודל', _bytes(info['size'] as num)),
    if (info['width'] != null && info['height'] != null)
      (Icons.aspect_ratio, 'מידות', '${info['width']} × ${info['height']}'),
    if (info['folder'] != null) (Icons.folder_outlined, 'תיקייה', '${info['folder']}'),
    if (info['path'] != null) (Icons.route_outlined, 'מיקום', '${info['path']}'),
  ];
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (icon, label, value) in rows)
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                subtitle: Text(value, textDirection: TextDirection.ltr, textAlign: TextAlign.right),
                dense: true,
              ),
            if (rows.isEmpty) const ListTile(title: Text('אין פרטים לתמונה הזו')),
          ],
        ),
      ),
    ),
  );
}

/// Asks Android to delete the photos (Android shows its own confirmation).
/// Returns the ids that are really gone.
Future<List<int>> deletePhotos(BuildContext context, List<int> ids) async {
  try {
    if (ids.length > AppModel.deleteBatch) toast(context, 'אנדרואיד יבקש אישור לכל קבוצה של עד 2,000 תמונות');
    final d = await model.deletePhotos(ids);
    if (context.mounted && d.ids.isNotEmpty) {
      toast(
        context,
        d.ids.length < ids.length
            ? 'נמחקו ${d.ids.length} מתוך ${ids.length}'
            : d.ids.length == 1
            ? 'התמונה נמחקה'
            : 'נמחקו ${d.ids.length} תמונות',
      );
    }
    return d.ids;
  } catch (e) {
    if (context.mounted) toast(context, 'המחיקה נכשלה');
    return const [];
  }
}

/// Everything you can do with one photo. Deleting goes through Android's own
/// confirmation.
Future<void> showPhotoActions(
  BuildContext context,
  int id, {
  VoidCallback? afterSimilar,
  ValueChanged<int>? onDeleted,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) {
      void run(Future<void> Function() f) {
        Navigator.pop(sheet);
        f();
      }

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(height: 120, width: double.infinity, child: PhotoThumb(id)),
                ),
              ),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.favorite_outline),
                title: Text(model.favorites.contains(id) ? 'הסרה מהמועדפים' : 'הוספה למועדפים'),
                onTap: () => run(() async => model.toggleFavorites([id])),
              ),
              ListTile(
                leading: const Icon(Icons.photo_album_outlined),
                title: const Text('הוספה לאלבום'),
                onTap: () => run(() => addAlbum(context, [id])),
              ),
              if (model.people.people.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('שיוך לאדם'),
                  onTap: () => run(() async {
                    await assignPhotos(context, [id]);
                  }),
                ),
              if (model.dateOf(id) case final date?)
                ListTile(
                  leading: const Icon(Icons.today),
                  title: const Text('עוד מהיום הזה'),
                  onTap: () => run(() async => openDay(context, date)),
                ),
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('העתק תמונה'),
                onTap: () => run(() => copyPhoto(context, id, offerMore: false)),
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('שתף'),
                onTap: () => run(() => sharePhotos(context, [id])),
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: const Text('פתח בגלריה'),
                onTap: () => run(() => openPhoto(context, id)),
              ),
              ListTile(
                leading: const Icon(Icons.auto_awesome_outlined),
                title: const Text('חפש תמונות דומות'),
                onTap: () => run(() async {
                  await model.findSimilar(id);
                  afterSimilar?.call();
                }),
              ),
              if (model.mode == Mode.search && model.searchWords.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.thumb_down_alt_outlined),
                  title: Text('זה לא "${model.searchWords}"'),
                  subtitle: const Text('החיפוש ילמד מזה'),
                  onTap: () => run(() => askCorrection(context, [id])),
                ),
              ListTile(
                leading: const Icon(Icons.checklist_rounded),
                title: const Text('בחר כמה תמונות'),
                onTap: () => run(() async => model.startSelecting(id)),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('פרטים'),
                onTap: () => run(() => showInfo(context, id)),
              ),
              ListTile(
                leading: Icon(Icons.delete_outline_rounded, color: Theme.of(context).colorScheme.error),
                title: const Text('מחק'),
                onTap: () => run(() async {
                  final gone = await deletePhotos(context, [id]);
                  if (gone.isNotEmpty) onDeleted?.call(id);
                }),
              ),
            ],
          ),
        ),
      );
    },
  );
}
