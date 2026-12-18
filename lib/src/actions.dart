import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'engine/api.dart';

/// What can be done with a photo. None of these changes the photo itself.

void _say(BuildContext context, String text, {SnackBarAction? action}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(text),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
        action: action,
      ),
    );
}

/// Copies the photo to the clipboard, ready to paste in any app.
Future<void> copyPhoto(
  BuildContext context,
  String uri, {
  VoidCallback? more,
}) async {
  unawaited(HapticFeedback.mediumImpact());
  try {
    await bridge.invokeMethod('copy', uri);
    if (!context.mounted) return;
    _say(
      context,
      'התמונה הועתקה. אפשר להדביק אותה בכל אפליקציה',
      action: more == null
          ? null
          : SnackBarAction(label: 'עוד פעולות', onPressed: more),
    );
  } catch (_) {
    if (context.mounted) _say(context, 'לא הצלחתי להעתיק את התמונה');
  }
}

/// Opens the phone's share sheet for one photo or several.
Future<void> sharePhotos(BuildContext context, List<String> uris) async {
  if (uris.isEmpty) return;
  const limit = 100;
  try {
    if (uris.length == 1) {
      await bridge.invokeMethod('share', uris.first);
    } else {
      await bridge.invokeMethod('shareMany', uris.take(limit).toList());
      if (uris.length > limit && context.mounted) {
        _say(context, 'אפשר לשתף עד $limit תמונות בבת אחת');
      }
    }
  } catch (_) {
    if (context.mounted) _say(context, 'לא הצלחתי לשתף את התמונה');
  }
}

/// Opens the photo in the gallery or another app the person picks.
Future<void> openPhoto(BuildContext context, String uri) async {
  try {
    await bridge.invokeMethod('open', uri);
  } catch (_) {
    if (context.mounted) _say(context, 'לא הצלחתי לפתוח את התמונה');
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String formatDate(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(d.day)}.${two(d.month)}.${d.year}  ${two(d.hour)}:${two(d.minute)}';
}

/// Rows of the info sheet, in reading order. Empty values are left out.
List<(IconData, String, String)> detailRows(Map info) {
  int? n(String key) => (info[key] as num?)?.toInt();
  final rows = <(IconData, String, String)>[];
  final name = info['name'] as String?;
  if (name != null && name.isNotEmpty) {
    rows.add((Icons.image_outlined, 'שם', name));
  }
  final taken = n('taken');
  final modified = n('modified');
  if (taken != null) {
    rows.add((Icons.event_outlined, 'צולמה', formatDate(taken)));
  } else if (modified != null) {
    rows.add((Icons.event_outlined, 'עודכנה', formatDate(modified)));
  }
  final size = n('size');
  if (size != null && size > 0) {
    rows.add((Icons.sd_storage_outlined, 'גודל', formatBytes(size)));
  }
  final w = n('width'), h = n('height');
  if (w != null && h != null) {
    final mp = w * h / 1e6;
    rows.add((
      Icons.aspect_ratio,
      'מידות',
      '$w×$h${mp >= 0.95 ? ' · ${mp.toStringAsFixed(1)}MP' : ''}',
    ));
  }
  final folder = info['folder'] as String?;
  if (folder != null && folder.isNotEmpty) {
    rows.add((Icons.folder_outlined, 'תיקייה', folder));
  }
  return rows;
}

/// A sheet with the photo's name, date, size, dimensions and folder.
Future<void> showDetails(BuildContext context, String uri) async {
  Map? info;
  try {
    info = await bridge.invokeMapMethod('details', uri);
  } catch (_) {}
  if (!context.mounted) return;
  if (info == null) {
    _say(context, 'לא הצלחתי לקרוא את פרטי התמונה');
    return;
  }
  final rows = detailRows(info);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (icon, label, value) in rows)
                ListTile(
                  leading: Icon(icon),
                  title: Text(label),
                  subtitle: Text(
                    value,
                    textDirection: label == 'שם' || label == 'תיקייה'
                        ? TextDirection.ltr
                        : null,
                    textAlign: TextAlign.start,
                  ),
                ),
              if (rows.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('אין פרטים להצגה'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Everything that can be done with one photo, from a long press or the
/// viewer's menu.
Future<void> showPhotoActions(
  BuildContext context,
  String uri, {
  VoidCallback? onSimilar,
  VoidCallback? onSelect,
}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) {
      void run(void Function() action) {
        Navigator.of(sheet).pop();
        action();
      }

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('העתקה'),
                onTap: () => run(() => copyPhoto(context, uri)),
              ),
              ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('שיתוף'),
                onTap: () => run(() => sharePhotos(context, [uri])),
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new_rounded),
                title: const Text('פתיחה בגלריה'),
                onTap: () => run(() => openPhoto(context, uri)),
              ),
              if (onSimilar != null)
                ListTile(
                  leading: const Icon(Icons.auto_awesome_mosaic_outlined),
                  title: const Text('מצא תמונות דומות'),
                  onTap: () => run(onSimilar),
                ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('פרטי התמונה'),
                onTap: () => run(() => showDetails(context, uri)),
              ),
              if (onSelect != null)
                ListTile(
                  leading: const Icon(Icons.checklist_rounded),
                  title: const Text('בחירת כמה תמונות'),
                  onTap: () => run(onSelect),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      );
    },
  );
}
