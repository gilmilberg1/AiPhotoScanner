// "This is ...": gives a photo (or many) to a person who already has a name,
// for faces the app did not match by itself, like the same person years
// younger. Each photo given by hand also teaches the matching: photos like
// it are then found for that person too.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'glass.dart';
import 'model.dart';
import 'people.dart';

/// Lets the user choose one of the named people.
Future<PersonInfo?> pickPerson(
  BuildContext context, {
  String title = 'מי בתמונה?',
  String? except,
  List<PersonInfo>? among,
}) {
  final people = [
    for (final p in among ?? model.people.people)
      if (p.id != except) p,
  ];
  if (people.isEmpty) {
    toast(context, 'עוד אין אנשים עם שם. אפשר לתת שם במסך אנשים.');
    return Future.value();
  }
  return showModalBottomSheet<PersonInfo>(
    context: context,
    useRootNavigator: true,
    constraints: const BoxConstraints(maxWidth: 640),
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Aurora.sheet,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Aurora.text),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: GridView.builder(
                shrinkWrap: true,
                itemCount: people.length,
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 96,
                  mainAxisExtent: 104,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemBuilder: (ctx, i) {
                  final p = people[i];
                  return InkWell(
                    key: ValueKey('assign-${p.id}'),
                    borderRadius: BorderRadius.circular(40),
                    onTap: () => Navigator.pop(ctx, p),
                    child: Column(
                      children: [
                        FaceAvatar(p.cover, size: 68),
                        const SizedBox(height: 6),
                        Text(
                          p.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: Aurora.text, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Gives these photos to a person the user picks.
Future<bool> assignPhotos(BuildContext context, List<int> ids) async {
  if (ids.isEmpty) return false;
  final p = await pickPerson(context, title: ids.length == 1 ? 'מי בתמונה?' : 'מי בתמונות?');
  if (p == null || !context.mounted) return false;
  final n = await model.assignToPerson(p.id, ids);
  if (!context.mounted) return n > 0;
  HapticFeedback.lightImpact();
  _report(context, p.name, n, ids.length);
  return n > 0;
}

/// Gives one face of [photo] to a person: first which face, if there are
/// several, then who.
Future<void> assignFace(BuildContext context, int photo, List<Map> faces) async {
  if (faces.isEmpty) {
    toast(context, 'לא נמצאו פנים בתמונה הזו, אז אין מה לשייך');
    return;
  }
  var box = [for (final v in (faces.first['box'] as List)) (v as num).toDouble()];
  if (faces.length > 1) {
    final picked = await showModalBottomSheet<List<double>>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      showDragHandle: true,
      backgroundColor: Aurora.sheet,
      builder: (ctx) => SafeArea(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'על מי מדובר?',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: Aurora.text),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final f in faces)
                    Builder(
                      builder: (_) {
                        final b = [for (final v in (f['box'] as List)) (v as num).toDouble()];
                        final name = f['name'] as String? ?? '';
                        return InkWell(
                          borderRadius: BorderRadius.circular(40),
                          onTap: () => Navigator.pop(ctx, b),
                          child: SizedBox(
                            width: 76,
                            child: Column(
                              children: [
                                FaceAvatar(FaceRef(photo, b), size: 64),
                                const SizedBox(height: 4),
                                Text(
                                  name.isEmpty ? 'לא ידוע' : name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(color: Aurora.muted, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null) return;
    box = picked;
  }
  if (!context.mounted) return;
  final p = await pickPerson(context);
  if (p == null || !context.mounted) return;
  final n = await model.assignToPerson(p.id, [photo], box: box);
  if (!context.mounted) return;
  HapticFeedback.lightImpact();
  _report(context, p.name, n, 1);
}

void _report(BuildContext context, String name, int done, int asked) {
  final missing = asked - done;
  if (done == 0) {
    toast(context, asked == 1 ? 'לא נמצאו פנים בתמונה הזו' : 'לא נמצאו פנים בתמונות האלה');
  } else if (missing > 0) {
    toast(context, 'שויכו ל$name ${done == 1 ? 'תמונה אחת' : '$done תמונות'}. ב-$missing לא נמצאו פנים.');
  } else {
    toast(context, done == 1 ? 'התמונה שויכה ל$name' : '$done תמונות שויכו ל$name');
  }
}
