part of 'people_page.dart';

const _channel = MethodChannel('photosearch');

Future<bool> _edit(
  BuildContext context,
  List<String> sources, {
  String? target,
  String? name,
  List<int> photos = const [],
  bool reject = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final revision = await _channel.invokeMethod<int>('editPeople', {
      'sources': sources,
      'target': target,
      'name': name,
      'ids': photos,
      'reject': reject,
    });
    await model.refreshEdits();
    if (messenger.mounted) {
      messenger.clearSnackBars();
      messenger.showSnackBar(
        undoBar(
          reject
              ? 'ההצעה הוסרה'
              : photos.isEmpty
              ? 'הקבוצות אוחדו'
              : 'השיוך עודכן',
          () async {
            try {
              final ok = await _channel.invokeMethod<bool>('undoPeople', {'revision': revision});
              if (ok != true) throw StateError('expired');
              await model.refreshEdits();
            } catch (_) {
              if (messenger.mounted) messenger.showSnackBar(const SnackBar(content: Text('לא ניתן לבטל את השינוי')));
            }
          },
        ),
      );
    }
    return true;
  } catch (_) {
    if (context.mounted) toast(context, 'השינוי לא נשמר. יש לבדוק את הבחירה ולנסות שוב');
    return false;
  }
}

Future<String?> _ask(BuildContext context, String title) async {
  var value = '';
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: TextField(
        autofocus: true,
        onChanged: (v) => value = v.trim(),
        decoration: const InputDecoration(labelText: 'שם'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('ביטול')),
        FilledButton(
          onPressed: () {
            if (value.isNotEmpty) Navigator.pop(c, value);
          },
          child: const Text('שמירה'),
        ),
      ],
    ),
  );
}

Future<String?> _destination(
  BuildContext context,
  String title,
  Iterable<PersonInfo> people, {
  bool remove = false,
  bool create = true,
}) => showModalBottomSheet<String>(
  context: context,
  useSafeArea: true,
  builder: (c) => ListView(
    shrinkWrap: true,
    children: [
      ListTile(title: Text(title, style: Theme.of(c).textTheme.titleMedium)),
      if (remove)
        ListTile(
          leading: const Icon(Icons.person_remove_outlined),
          title: const Text('הסרה מהקבוצה בלבד'),
          onTap: () => Navigator.pop(c, 'remove'),
        ),
      if (create)
        ListTile(
          leading: const Icon(Icons.person_outline_rounded),
          title: Text(remove ? 'פיצול לאדם חדש' : 'איחוד תחת שם חדש'),
          onTap: () => Navigator.pop(c, 'new'),
        ),
      for (final p in people)
        ListTile(
          leading: FaceAvatar(p.cover, size: 44),
          title: Text(p.name),
          subtitle: Text('${count(p.count)} תמונות'),
          onTap: () => Navigator.pop(c, p.id),
        ),
    ],
  ),
);

Future<bool> _correct(BuildContext context, PersonInfo person, List<int> picked) async {
  final to = await _destination(
    context,
    'תיקון שיוך · ${picked.length} תמונות',
    model.people.people.where((p) => p.id != person.id),
    remove: true,
  );
  if (to == null || !context.mounted) return false;
  String? name;
  if (to == 'new') {
    name = await _ask(context, 'שם האדם החדש');
    if (name == null || !context.mounted) return false;
    if (model.people.people.any((p) => p.name == name)) {
      toast(context, 'השם קיים. בחרו את האדם מהרשימה');
      return false;
    }
  }
  return _edit(context, [person.id], photos: picked, target: to == 'remove' || to == 'new' ? null : to, name: name);
}

mixin _PeopleTools on State<PeoplePage> {
  static const pref = 'people.tools.v1';
  Set<String> stars = {}, hidden = {}, relatives = {}, chosen = {};
  Map<String, PeopleQuery> albums = {};
  bool dense = false, review = false, ready = false;
  int filter = 0, sort = 0;
  String query = '';
  final search = TextEditingController();

  /// Moves to a tab of the people screen (2 is the family).
  void jump(int i);
  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _loadTools() async {
    try {
      final f = Family.decode(await Native.getPref(Family.key));
      final special = await Native.getPref(nasiKey);
      final data = jsonDecode(await Native.getPref(pref) ?? '{}') as Map;
      if (!mounted) return;
      setState(() {
        relatives = {
          ?f.me,
          ?special,
          for (final t in f.ties) ...[t.from, t.to],
        };
        stars = Set<String>.from(data['stars'] ?? []);
        hidden = Set<String>.from(data['hidden'] ?? []);
        dense = data['dense'] == true;
        sort = data['sort'] ?? 0;
        albums = {for (final e in (data['albums'] as Map? ?? {}).entries) e.key: PeopleQuery.read(e.value)};
        ready = true;
      });
    } catch (_) {
      if (mounted) toast(context, 'לא ניתן לטעון את העדפות האנשים');
    }
  }

  Future<bool> _save() async {
    if (!ready) return false;
    try {
      await Native.setPref(
        pref,
        jsonEncode({
          'stars': stars.toList(),
          'hidden': hidden.toList(),
          'dense': dense,
          'sort': sort,
          'albums': albums.map((k, v) => MapEntry(k, v.json())),
        }),
      );
      return true;
    } catch (_) {
      if (mounted) toast(context, 'ההעדפות לא נשמרו');
      return false;
    }
  }

  PeopleSummary _filtered(PeopleSummary p) {
    bool visible(PersonInfo x) =>
        hidden.contains(x.id) == (filter == 4) &&
        x.name.toLowerCase().contains(query) &&
        switch (filter) {
          1 => stars.contains(x.id),
          2 => relatives.contains(x.id),
          3 => !x.named,
          _ => true,
        };
    final people = p.people.where(visible).toList();
    final latest = <String, int>{};
    int date(PersonInfo x) => latest.putIfAbsent(
      x.id,
      () => x.photos.fold<int>(0, (a, id) => math.max(a, model.dateOf(id)?.millisecondsSinceEpoch ?? 0)),
    );
    people.sort((a, b) {
      if (stars.contains(a.id) != stars.contains(b.id)) return stars.contains(a.id) ? -1 : 1;
      return switch (sort) {
        1 => a.name.compareTo(b.name),
        2 => date(b).compareTo(date(a)),
        _ => b.count.compareTo(a.count),
      };
    });
    return PeopleSummary(people, p.groups.where(visible).toList(), [
      for (final q in p.questions)
        if (filter == 0 && query.isEmpty && !hidden.contains(q.group) && !hidden.contains(q.person)) q,
    ]);
  }

  void _toggle(PersonInfo x) => setState(() {
    if (chosen.isEmpty) _match = MatchPeople.all;
    if (!chosen.add(x.id)) chosen.remove(x.id);
  });

  Widget _grid(List<PersonInfo> items, ValueChanged<PersonInfo> open) => SliverGrid.builder(
    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 112, mainAxisExtent: 112),
    itemCount: items.length,
    itemBuilder: (context, i) {
      final x = items[i], selected = chosen.contains(x.id);
      return InkWell(
        onTap: () => chosen.isEmpty ? open(x) : _toggle(x),
        onLongPress: () => _toggle(x),
        child: Column(
          children: [
            Stack(
              children: [
                FaceAvatar(x.cover, size: 64),
                if (selected)
                  const Icon(Icons.check_circle, color: Aurora.lilac)
                else if (stars.contains(x.id))
                  const Icon(Icons.star, color: Colors.amber),
              ],
            ),
            Text(x.named ? x.name : 'ללא שם', maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(count(x.count), style: Theme.of(context).textTheme.labelSmall),
          ],
        ),
      );
    },
  );

  Widget _toolbar(PeopleSummary p) {
    final searchRow = Row(
      children: [
        Expanded(
          child: TextField(
            controller: search,
            onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'חיפוש לפי שם',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: query.isEmpty
                  ? null
                  : TextButton(
                      onPressed: () => setState(() {
                        search.clear();
                        query = '';
                      }),
                      child: const Text('נקה'),
                    ),
            ),
          ),
        ),
        PopupMenuButton<int>(
          tooltip: 'מיון',
          initialValue: sort,
          icon: const Icon(Icons.sort),
          onSelected: (v) {
            setState(() => sort = v);
            _save();
          },
          itemBuilder: (_) => [
            for (final (i, label) in ['כמות תמונות', 'שם', 'תמונה אחרונה'].indexed)
              PopupMenuItem(value: i, child: Text(label)),
          ],
        ),
        IconButton(
          tooltip: dense ? 'פנים גדולות' : 'רשת צפופה',
          icon: Icon(dense ? Icons.bubble_chart : Icons.grid_view),
          onPressed: () {
            setState(() => dense = !dense);
            _save();
          },
        ),
        if (albums.isNotEmpty)
          IconButton(
            tooltip: 'אלבומים חכמים',
            onPressed: _saved,
            icon: const Icon(Icons.collections_bookmark_outlined),
          ),
      ],
    );
    final chips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, label) in [
            'הכול',
            'מועדפים',
            'משפחה',
            'ללא שם',
            if (hidden.isNotEmpty || filter == 4) 'מוסתרים',
          ].indexed)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 6),
              child: ChoiceChip(
                label: Text(label),
                showCheckmark: false,
                selected: filter == i,
                onSelected: (_) => setState(() {
                  filter = i;
                  chosen.clear();
                }),
              ),
            ),
        ],
      ),
    );
    // On its side the search and the filters share one row.
    final wide = isLandscape(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Column(
        children: [
          if (wide)
            Row(
              children: [
                Expanded(flex: 5, child: searchRow),
                const SizedBox(width: 12),
                Expanded(flex: 6, child: chips),
              ],
            )
          else ...[
            searchRow,
            chips,
          ],
          if (chosen.isEmpty)
            Text(
              dense ? 'לחיצה ארוכה לבחירת כמה אנשים' : 'לחיצה ארוכה לבחירה · גרירת בועה לאיחוד',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          if (p.questions.isNotEmpty && chosen.isEmpty)
            TextButton.icon(
              onPressed: () => setState(() => review = !review),
              icon: Icon(review ? Icons.expand_less : Icons.compare_arrows),
              label: Text(review ? 'סגירת הבדיקה' : 'בדיקת הצעות לאיחוד (${p.questions.length})'),
            ),
        ],
      ),
    );
  }

  MatchPeople _match = MatchPeople.all;

  Future<void> _relation() async {
    final pair = chosen.map(model.people.byId).whereType<PersonInfo>().toList();
    if (pair.length != 2) return;
    await _relate(pair.first, pair.last);
  }

  /// "קשר משפחתי" from a person's menu: who the other one is, then how they
  /// are related. Saving the tie adds both to the family tab.
  Future<void> _linkFamily(PersonInfo a) async {
    final b = await pickPerson(context, title: 'מי במשפחה של ${a.name}?', except: a.id);
    if (!mounted || b == null) return;
    await _relate(a, b, thenFamily: true);
  }

  /// The head of the generation is chosen here too, since the family tab
  /// shows only people who are already in the family.
  Future<void> _makeNasi(PersonInfo p) async {
    try {
      final current = await Native.getPref(nasiKey);
      if (current == p.id) {
        if (mounted) jump(2);
        return;
      }
      await Native.setPref(nasiKey, p.id);
      familyRevision.value++;
      if (!mounted) return;
      toast(context, '${p.name} מוצג עכשיו כנשיא הדור');
      jump(2);
      await _loadTools();
    } catch (_) {
      if (mounted) toast(context, 'השמירה נכשלה. נסו שוב');
    }
  }

  Future<void> _relate(PersonInfo a, PersonInfo b, {bool thenFamily = false}) async {
    await shortcuts(context, 'מה הקשר בין ${a.name} ל${b.name}?', [
      for (final k in Kin.values)
        (
          Icons.people_outline,
          k.delta == 0 ? k.label : '${a.name} — ${k.label} של ${b.name}',
          () async {
            try {
              final family = Family.decode(await Native.getPref(Family.key));
              final next = family.edit(a.id, b.id, k);
              await Native.setPref(Family.key, next.encode());
              familyRevision.value++;
              if (mounted) {
                setState(chosen.clear);
                toast(context, 'הקשר נשמר');
                if (thenFamily) jump(2);
                await _loadTools();
              }
            } on FormatException {
              if (mounted) toast(context, 'הקשר סותר את סדר הדורות');
            }
          },
        ),
    ]);
  }

  Widget _matches() {
    final ids = PeopleQuery({...chosen}, _match, '').matches(model.people);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final mode in MatchPeople.values)
              ChoiceChip(
                showCheckmark: false,
                label: Text(mode.label),
                selected: mode == _match,
                onSelected: (_) => setState(() => _match = mode),
              ),
          ],
        ),
        if (ids.isEmpty)
          const Text('אין תמונות מתאימות')
        else
          SizedBox(
            height: 62,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: ids.length + 1,
              itemBuilder: (_, i) => i == 0
                  ? TextButton(
                      onPressed: () => openAlbum(context, _match.label, ids),
                      child: Text('${count(ids.length)} תמונות'),
                    )
                  : InkWell(
                      onTap: () => openPhotos(context, ids, i - 1),
                      child: SizedBox(width: 62, child: PhotoThumb(ids[i - 1])),
                    ),
            ),
          ),
      ],
    );
  }

  Widget _bar() {
    final unpin = stars.containsAll(chosen);
    void mark(Set<String> set, bool remove) {
      setState(() {
        if (remove) {
          set.removeAll(chosen);
        } else {
          set.addAll(chosen);
        }
        final changed = {...chosen};
        chosen.clear();
        if (identical(set, hidden)) {
          toast(
            context,
            remove ? 'האנשים הוצגו מחדש' : 'האנשים הוסתרו',
            action: SnackBarAction(
              label: 'ביטול',
              onPressed: () {
                if (!mounted) return;
                setState(() {
                  if (remove) {
                    hidden.addAll(changed);
                  } else {
                    hidden.removeAll(changed);
                  }
                });
                _save();
              },
            ),
          );
        }
      });
      _save();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: SafeArea(
        top: false,
        child: Material(
          color: const Color(0xFF1E1830),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(22)),
            side: BorderSide(color: Color(0x40CDBDFF)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (chosen.length >= 2) _matches(),
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'ביטול בחירה',
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: () => setState(chosen.clear),
                  ),
                  Text('${chosen.length}'),
                  IconButton(
                    tooltip: unpin ? 'הסרה מהמועדפים' : 'נעיצה במועדפים',
                    icon: Icon(unpin ? Icons.star : Icons.star_outline),
                    onPressed: ready ? () => mark(stars, unpin) : null,
                  ),
                  IconButton(
                    tooltip: filter == 4 ? 'הצגה מחדש' : 'הסתרה מהרשימה',
                    icon: Icon(filter == 4 ? Icons.visibility : Icons.visibility_off),
                    onPressed: ready ? () => mark(hidden, filter == 4) : null,
                  ),
                  if (chosen.length == 2 && chosen.every((id) => model.people.byId(id)?.named == true))
                    IconButton(tooltip: 'קשר משפחתי', onPressed: _relation, icon: const Icon(Icons.family_restroom)),
                  if (chosen.length > 1) TextButton(onPressed: ready ? _merge : null, child: const Text('איחוד')),
                  FilledButton(
                    onPressed: () => _find(PeopleQuery({...chosen}, _match, '')),
                    child: Text(chosen.length > 1 ? 'סינון' : 'תמונות'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _merge() async {
    final sources = {...chosen};
    final named = model.people.people.where((x) => sources.contains(x.id)).toList();
    final protected = sources.intersection({...relatives, for (final a in albums.values) ...a.ids});
    if (protected.length > 1) {
      toast(context, 'אי אפשר לאחד שתי זהויות המשמשות בעץ המשפחה או באלבומים חכמים');
      return;
    }
    final to = await _destination(
      context,
      'איחוד ${sources.length} קבוצות · איזו זהות לשמור?',
      named.where((x) => protected.isEmpty || protected.contains(x.id)),
      create: named.isEmpty,
    );
    if (to == null || !mounted) return;
    final name = to == 'new' ? await _ask(context, 'שם לקבוצה המאוחדת') : null;
    if (!mounted || to == 'new' && name == null) return;
    sources.remove(to);
    if (await _edit(context, sources.toList(), target: to == 'new' ? null : to, name: name) && mounted) {
      setState(chosen.clear);
    }
  }

  Future<void> _saved() async {
    final q = await showModalBottomSheet<PeopleQuery>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const ListTile(title: Text('אלבומים חכמים')),
              for (final e in albums.entries)
                ListTile(
                  title: Text(e.key),
                  subtitle: Text([e.value.mode.label, e.value.filter].join(' ')),
                  onTap: () => Navigator.pop(c, e.value),
                  trailing: IconButton(
                    tooltip: 'הסרת האלבום בלבד',
                    icon: const Icon(Icons.bookmark_remove_outlined),
                    onPressed: () {
                      setState(() => albums.remove(e.key));
                      _save();
                      if (albums.isEmpty) {
                        Navigator.pop(c);
                      } else {
                        update(() {});
                      }
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (q != null && mounted) _find(q);
  }

  Future<void> _find(PeopleQuery initial) async {
    final people = model.people;
    if (initial.ids.any((id) => people.byId(id) == null)) {
      toast(context, 'אחד האנשים כבר לא זמין. יש לבחור מחדש');
      return;
    }
    var mode = initial.mode;
    var filterText = initial.filter;
    final query = await showModalBottomSheet<PeopleQuery>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => StatefulBuilder(
        builder: (c, update) {
          final q = PeopleQuery(initial.ids, mode, filterText);
          final n = q.matches(people).length;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(18, 18, 18, MediaQuery.viewInsetsOf(c).bottom + 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: 6,
                  children: [
                    for (final id in q.ids)
                      Chip(
                        avatar: FaceAvatar(people.byId(id)!.cover, size: 28),
                        label: Text(people.byId(id)!.name.isEmpty ? 'ללא שם' : people.byId(id)!.name),
                      ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final m in MatchPeople.values)
                      ChoiceChip(
                        label: Text(m.label),
                        selected: m == mode,
                        showCheckmark: false,
                        onSelected: (_) => update(() => mode = m),
                      ),
                  ],
                ),
                if (mode == MatchPeople.only) const Text('ללא אנשים נוספים עם שם. ייתכנו פנים לא מזוהות.'),
                TextFormField(
                  initialValue: filterText,
                  onChanged: (v) => update(() => filterText = v.trim()),
                  decoration: const InputDecoration(labelText: 'שנה או מקום', hintText: 'למשל ירושלים 2024'),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => Navigator.pop(c, q),
                  child: Text(filterText.isEmpty ? 'הצגת ${count(n)} תמונות' : 'סינון מתוך ${count(n)} תמונות'),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (query == null || !mounted) return;
    final ww = query.criteria;
    if (query.filter.isNotEmpty && (!ww.filters || ww.rest.isNotEmpty)) {
      toast(context, 'לא זיהיתי שנה או מקום. למשל תל אביב 2024');
      return;
    }
    var ids = query.matches(model.people);
    if (ww.filters && ids.isNotEmpty) {
      try {
        if (ww.place != null && !model.scan.location && !await Native.requestLocation()) {
          if (mounted) toast(context, 'נדרשת הרשאה לקריאת מיקום התמונות');
          return;
        }
        final found = await Native.searchText(
          [],
          filter: {...ww.toFilter()!, 'peopleAlbum': true, 'ids': Int64List.fromList(ids)},
        );
        ids = found.ids.where(ids.toSet().contains).toList();
      } catch (_) {
        if (mounted) toast(context, 'סינון התמונות נכשל');
        return;
      }
    }
    if (!mounted) return;
    int time(int id) => model.dateOf(id)?.millisecondsSinceEpoch ?? 0;
    ids.sort((a, b) => time(b).compareTo(time(a)));
    final title = [query.mode.label, ww.label].where((s) => s.isNotEmpty).join(' · ');
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (c) => AlbumPage(
          title: title,
          ids: ids,
          onSave: ready && query.ids.every((id) => people.byId(id)!.named)
              ? () async {
                  final name = await _ask(c, 'שמירת אלבום חכם');
                  if (name == null || !mounted || !c.mounted) return;
                  if (albums.containsKey(name)) {
                    toast(c, 'כבר קיים אלבום בשם הזה');
                    return;
                  }
                  setState(() => albums[name] = query);
                  if (!await _save()) {
                    if (mounted) setState(() => albums.remove(name));
                    return;
                  }
                  if (c.mounted) toast(c, 'האלבום יתעדכן בכל פתיחה');
                }
              : null,
        ),
      ),
    );
  }
}
