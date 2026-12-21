import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'album.dart';
import 'model.dart';
import 'thumbs.dart';
import 'native.dart';

typedef ShortcutItem = (IconData, String, VoidCallback);

Future<void> shortcuts(BuildContext context, String title, List<ShortcutItem> items, {Widget? preview}) async {
  HapticFeedback.selectionClick();
  final picked = await showModalBottomSheet<int>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * .76),
        child: ListView(
          shrinkWrap: true,
          children: [
            ?preview,
            ListTile(title: Text(title, style: Theme.of(c).textTheme.titleMedium)),
            for (final (i, item) in items.indexed)
              ListTile(
                leading: Icon(item.$1, color: item.$1 == Icons.delete_outline ? Theme.of(c).colorScheme.error : null),
                title: Text(item.$2),
                onTap: () => Navigator.pop(c, i),
              ),
          ],
        ),
      ),
    ),
  );
  if (context.mounted && picked != null) items[picked].$3();
}

void openAlbum(BuildContext c, String name, Iterable<int> ids, {String? album, bool preview = false}) {
  final list = ids.toList();
  list.sort(
    (a, b) => (model.dateOf(b)?.millisecondsSinceEpoch ?? 0).compareTo(model.dateOf(a)?.millisecondsSinceEpoch ?? 0),
  );
  Navigator.push(
    c,
    MaterialPageRoute<void>(
      builder: (_) => AlbumPage(title: name, ids: list, album: album, preview: preview),
    ),
  );
}

void removeFromAlbum(BuildContext c, String name, List<int> ids) {
  final album = model.albums[name];
  if (album == null) return;
  final removed = album.intersection(ids.toSet());
  album.removeAll(removed);
  model.endSelecting();
  model.saveCollections();
  toast(
    c,
    'הוסרו מהאלבום בלבד',
    action: SnackBarAction(
      label: 'ביטול',
      onPressed: () {
        album.addAll(removed);
        model.saveCollections();
      },
    ),
  );
}

Future<void> collections(BuildContext c) async {
  await showModalBottomSheet<void>(
    context: c,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: ListenableBuilder(
        listenable: model,
        builder: (_, _) => ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('האלבומים שלי'), subtitle: Text('החליקו על אלבום לשינוי שם או להסרה')),
            ListTile(
              leading: const Icon(Icons.favorite_outline),
              title: Text('מועדפים · ${model.favorites.length}'),
              onTap: () {
                Navigator.pop(sheet);
                openAlbum(c, 'מועדפים', model.favorites);
              },
            ),
            for (final e in model.albums.entries.toList().reversed)
              Dismissible(
                key: ValueKey(e.key),
                background: const Align(alignment: Alignment.centerRight, child: Icon(Icons.edit)),
                secondaryBackground: const Align(
                  alignment: Alignment.centerLeft,
                  child: Icon(Icons.folder_delete_outlined),
                ),
                confirmDismiss: (direction) async {
                  if (direction == DismissDirection.endToStart) return true;
                  var value = e.key;
                  final name = await showDialog<String>(
                    context: sheet,
                    builder: (d) => AlertDialog(
                      title: const Text('שינוי שם'),
                      content: TextFormField(
                        initialValue: value,
                        autofocus: true,
                        onChanged: (v) => value = v.trim(),
                        onFieldSubmitted: (v) => Navigator.pop(d, v.trim()),
                      ),
                      actions: [TextButton(onPressed: () => Navigator.pop(d, value), child: const Text('שמירה'))],
                    ),
                  );
                  if (name != null && name.isNotEmpty && name != e.key && sheet.mounted) {
                    if (model.albums.containsKey(name)) {
                      toast(c, 'השם כבר קיים');
                      return false;
                    }
                    model.albums.remove(e.key);
                    model.albums[name] = e.value;
                    model.saveCollections();
                  }
                  return false;
                },
                onDismissed: (_) {
                  model.albums.remove(e.key);
                  model.saveCollections();
                  Navigator.pop(sheet);
                  toast(
                    c,
                    'האלבום הוסר. התמונות נשמרו',
                    action: SnackBarAction(
                      label: 'ביטול',
                      onPressed: () {
                        model.albums.putIfAbsent(e.key, () => {}).addAll(e.value);
                        model.saveCollections();
                      },
                    ),
                  );
                },
                child: ListTile(
                  leading: const Icon(Icons.photo_album_outlined),
                  title: Text('${e.key} · ${e.value.length}'),
                  onTap: () {
                    Navigator.pop(sheet);
                    openAlbum(c, e.key, e.value, album: e.key);
                  },
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<void> addAlbum(BuildContext c, List<int> ids) async {
  void add(String name) => saveToAlbum(c, ids, name);
  await shortcuts(c, 'הוספה לאלבום', [
    for (final name in model.albums.keys.toList().reversed) (Icons.photo_album_outlined, name, () => add(name)),
    (
      Icons.folder_outlined,
      'אלבום חדש',
      () async {
        String value = '';
        final name = await showDialog<String>(
          context: c,
          builder: (d) => AlertDialog(
            title: const Text('אלבום חדש'),
            content: TextField(
              autofocus: true,
              decoration: const InputDecoration(labelText: 'שם האלבום'),
              onChanged: (v) => value = v.trim(),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d), child: const Text('ביטול')),
              FilledButton(
                onPressed: () {
                  if (value.isNotEmpty) Navigator.pop(d, value);
                },
                child: const Text('שמירה'),
              ),
            ],
          ),
        );
        if (name != null && c.mounted) add(name);
      },
    ),
  ]);
}

void openDay(BuildContext c, DateTime day) {
  final ids = model.gallery.where((id) => DateUtils.isSameDay(day, model.dateOf(id))).toList();
  if (ids.isEmpty) {
    toast(c, 'אין תמונות בתאריך הזה');
    return;
  }
  openAlbum(c, '${day.day}.${day.month}.${day.year}', ids);
}

Future<void> calendar(BuildContext c, {DateTime? initial}) async {
  final days = {
    for (final id in model.gallery)
      if (model.dateOf(id) case final d?) DateUtils.dateOnly(d),
  };
  if (days.isEmpty) {
    toast(c, 'אין עדיין תמונות עם תאריך');
    return;
  }
  final sorted = days.toList()..sort();
  final day = await showDatePicker(
    context: c,
    firstDate: sorted.first,
    lastDate: sorted.last,
    initialDate: days.contains(initial) ? initial : sorted.last,
    selectableDayPredicate: days.contains,
    helpText: 'בחירת יום בגלריה',
  );
  if (day != null && c.mounted) openDay(c, day);
}

void compare(BuildContext c, List<int> ids) {
  if (ids.length < 2) return;
  Navigator.push(c, MaterialPageRoute<void>(builder: (_) => _Compare(ids)));
}

class _Compare extends StatefulWidget {
  const _Compare(this.ids);
  final List<int> ids;
  @override
  State<_Compare> createState() => _CompareState();
}

class _CompareState extends State<_Compare> {
  final controller = TransformationController();
  int second = 1;
  late final firstImage = Native.image(widget.ids.first, 1800);
  late Future<Uint8List?> secondImage = Native.image(widget.ids[second], 1800);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Widget panel(int id) => Expanded(
    child: InteractiveViewer(
      transformationController: controller,
      maxScale: 6,
      child: SizedBox.expand(
        child: FutureBuilder<Uint8List?>(
          key: ValueKey(id),
          future: id == widget.ids.first ? firstImage : secondImage,
          builder: (_, s) => s.data == null ? PhotoThumb(id) : Image.memory(s.data!, fit: BoxFit.contain),
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('השוואה'),
      actions: [
        IconButton(
          tooltip: 'איפוס הגדלה',
          icon: const Icon(Icons.fit_screen),
          onPressed: () => controller.value = Matrix4.identity(),
        ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          const Text('צביטה וגרירה מזיזות את שתי התמונות יחד'),
          Expanded(
            child: Flex(
              direction: MediaQuery.orientationOf(context) == Orientation.portrait ? Axis.vertical : Axis.horizontal,
              children: [panel(widget.ids.first), const SizedBox(width: 4, height: 4), panel(widget.ids[second])],
            ),
          ),
          if (widget.ids.length > 2)
            SizedBox(
              height: 68,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemCount: widget.ids.length - 1,
                itemBuilder: (_, i) => InkWell(
                  onTap: () => setState(() {
                    second = i + 1;
                    secondImage = Native.image(widget.ids[second], 1800);
                  }),
                  child: Container(
                    width: 68,
                    padding: const EdgeInsets.all(3),
                    color: second == i + 1 ? Theme.of(context).colorScheme.primary : null,
                    child: PhotoThumb(widget.ids[i + 1]),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

void gestureHelp(BuildContext c) {
  showModalBottomSheet<void>(
    context: c,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          ListTile(title: Text('מדריך מחוות', style: Theme.of(context).textTheme.titleLarge)),
          for (final (icon, title, detail) in const [
            (Icons.touch_app, 'קיצורי דרך', 'לחיצה ארוכה על לשונית פותחת תפריט. לחיצה חוזרת מחזירה לראש הרשימה.'),
            (
              Icons.photo_library_outlined,
              'בחירה מהירה',
              'לחיצה ארוכה על תמונה מציגה תצוגה מקדימה. ממשיכים לגרור לבחירת רצף או משחררים לפעולות.',
            ),
            (
              Icons.calendar_month,
              'ניווט בזמן',
              'לחיצה על תאריך פותחת לוח שנה. הסימון לידו בוחר את כל היום והחץ מקפל אותו.',
            ),
            (Icons.pinch, 'צפייה', 'צביטה משנה את הגודל. בתמונה פתוחה החליקו למעלה לפרטים או למטה לסגירה.'),
            (
              Icons.face,
              'אנשים',
              'גררו בועה אל בועה לאיחוד. בפרופיל החליקו על הכותרת למעבר בין אנשים ולחצו ארוכות על שנה לתמונות שלה.',
            ),
            (Icons.push_pin_outlined, 'חיפושים אחרונים', 'לחיצה ארוכה נועצת או משחררת חיפוש. החליקו ימינה להסרה.'),
            (
              Icons.cleaning_services_outlined,
              'ניקוי',
              'בסקירה אחת־אחת החליקו ימינה לשמירה או שמאלה לסימון. המחיקה דורשת אישור נוסף.',
            ),
          ])
            ListTile(leading: Icon(icon), title: Text(title), subtitle: Text(detail)),
        ],
      ),
    ),
  );
}

void saveToAlbum(BuildContext c, List<int> ids, String name) {
  final album = model.albums.remove(name) ?? <int>{};
  model.albums[name] = album;
  final added = ids.toSet().difference(album);
  album.addAll(added);
  model.saveCollections();
  toast(
    c,
    'נוספו ${added.length} ל־$name',
    action: SnackBarAction(
      label: 'ביטול',
      onPressed: () {
        album.removeAll(added);
        if (album.isEmpty) model.albums.remove(name);
        model.saveCollections();
      },
    ),
  );
}
