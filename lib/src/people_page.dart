import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'actions.dart';
import 'format.dart';
import 'model.dart';
import 'people.dart';
import 'thumbs.dart';
import 'ui.dart';
import 'viewer.dart';

/// Everyone found in the photos: named people, faces still without a name,
/// and "is this the same person?" questions.
class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, this.embedded = false});

  /// Shown as a tab of the app rather than a page of its own.
  final bool embedded;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => model.loadPeople());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final p = model.people;
        final s = model.scan;
        final t = Theme.of(context).textTheme;
        final cs = Theme.of(context).colorScheme;
        final nothing = p.people.isEmpty && p.groups.isEmpty;
        final bar = SliverAppBar(
          toolbarHeight: 64,
          title: widget.embedded ? const TabTitle('אנשים') : const Text('אנשים'),
          automaticallyImplyLeading: !widget.embedded,
        );
        return Scaffold(
          body: nothing
              ? CustomScrollView(
                  slivers: [
                    bar,
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: s.findingFaces || model.peopleLoading || s.running
                          ? EmptyState(
                              icon: Icons.face_retouching_natural_rounded,
                              title: 'מזהה אנשים בתמונות',
                              subtitle: s.facesTotal > 0
                                  ? '${count(s.facesDone)} מתוך ${count(s.facesTotal)} תמונות. אפשר לסגור את האפליקציה, זה ממשיך ברקע.'
                                  : 'זה מתחיל אחרי סריקת הגלריה.',
                            )
                          : const EmptyState(
                              icon: Icons.face_rounded,
                              title: 'עוד לא נמצאו אנשים',
                              subtitle: 'כשהסריקה תסתיים, הפנים בתמונות יקובצו כאן לפי אדם.',
                            ),
                    ),
                  ],
                )
              : CustomScrollView(
                  slivers: [
                    bar,
                    if (s.findingFaces)
                      SliverToBoxAdapter(
                        child: StatusCard(
                          icon: Icons.face_retouching_natural_rounded,
                          title: 'עדיין מזהה אנשים',
                          subtitle: '${count(s.facesDone)} מתוך ${count(s.facesTotal)}',
                          progress: s.facesTotal == 0 ? -1 : s.facesDone / s.facesTotal,
                        ),
                      ),
                    if (p.questions.isNotEmpty)
                      SliverToBoxAdapter(
                        child: _QuestionCard(q: p.questions.first, people: p, left: p.questions.length),
                      ),
                    if (p.people.isNotEmpty) ...[
                      const SliverToBoxAdapter(child: SectionTitle('עם שם')),
                      _grid(context, p.people),
                    ],
                    if (p.groups.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(Gap.l, Gap.l, Gap.l, Gap.s),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('מי זה?', style: t.titleMedium),
                              Text(
                                'לחץ על פנים כדי לתת להן שם',
                                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      ),
                      _grid(context, p.groups),
                    ],
                    const SliverToBoxAdapter(child: SizedBox(height: Gap.xl)),
                  ],
                ),
        );
      },
    );
  }

  Widget _grid(BuildContext context, List<PersonInfo> list) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = (width / 100).floor().clamp(3, 6);
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: Gap.m),
      sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: Gap.m,
          crossAxisSpacing: Gap.s,
          childAspectRatio: 0.78,
        ),
        delegate: SliverChildBuilderDelegate((context, i) => _PersonTile(p: list[i]), childCount: list.length),
      ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({required this.p});
  final PersonInfo p;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => p.named
          ? Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PersonPage(id: p.id)))
          : askName(context, p),
      child: Column(
        children: [
          const SizedBox(height: Gap.xs),
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) =>
                  Center(child: FaceAvatar(p.cover, size: (c.maxWidth < c.maxHeight ? c.maxWidth : c.maxHeight) - 8)),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            p.named ? p.name : 'הוסף שם',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.titleSmall?.copyWith(color: p.named ? cs.onSurface : cs.primary),
          ),
          Text('${count(p.count)} תמונות', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}

/// Asks for a name; the names already used are offered as chips.
Future<void> askName(BuildContext context, PersonInfo p) async {
  final names = [for (final x in model.people.people) x.name];
  final ctl = TextEditingController(text: p.named ? p.name : '');
  final name = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) {
      final t = Theme.of(sheet).textTheme;
      return Padding(
        padding: EdgeInsets.fromLTRB(Gap.xl, 0, Gap.xl, MediaQuery.viewInsetsOf(sheet).bottom + Gap.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                FaceAvatar(p.cover, size: 56),
                const SizedBox(width: Gap.l),
                Expanded(child: Text(p.named ? 'שינוי שם' : 'מי זה?', style: t.titleLarge)),
              ],
            ),
            const SizedBox(height: Gap.l),
            TextField(
              controller: ctl,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (v) => Navigator.pop(sheet, v),
              decoration: InputDecoration(
                hintText: 'שם',
                filled: true,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
              ),
            ),
            if (names.isNotEmpty && !p.named) ...[
              const SizedBox(height: Gap.m),
              Text('או אחד מאלה:', style: t.bodySmall),
              const SizedBox(height: Gap.xs),
              Wrap(
                spacing: Gap.s,
                children: [for (final n in names) ActionChip(label: Text(n), onPressed: () => Navigator.pop(sheet, n))],
              ),
            ],
            const SizedBox(height: Gap.l),
            SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: () => Navigator.pop(sheet, ctl.text), child: const Text('שמור')),
            ),
          ],
        ),
      );
    },
  );
  if (name != null && name.trim().isNotEmpty) await model.namePerson(p.id, name.trim());
}

class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.q, required this.people, required this.left});
  final SameQuestion q;
  final PeopleSummary people;
  final int left;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final name = people.byId(q.person)?.name ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, Gap.s),
      child: Card(
        color: cs.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.all(Gap.l),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('זה $name?', style: t.titleLarge?.copyWith(color: cs.onPrimaryContainer)),
                  ),
                  if (left > 1) Text('עוד ${left - 1}', style: t.labelLarge?.copyWith(color: cs.onPrimaryContainer)),
                ],
              ),
              const SizedBox(height: Gap.l),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _face(context, q.a, 'התמונה הזו'),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Gap.l),
                    child: Icon(Icons.compare_arrows_rounded, color: cs.onPrimaryContainer),
                  ),
                  _face(context, q.b, name),
                ],
              ),
              const SizedBox(height: Gap.l),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        model.answerSame(q, false);
                      },
                      child: const Text('לא'),
                    ),
                  ),
                  const SizedBox(width: Gap.m),
                  Expanded(
                    child: FilledButton(
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        model.answerSame(q, true);
                      },
                      child: const Text('כן'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _face(BuildContext context, FaceRef f, String label) => Column(
    children: [
      FaceAvatar(f, size: 88),
      const SizedBox(height: 6),
      Text(label, style: Theme.of(context).textTheme.labelLarge),
    ],
  );
}

/// One person's photos.
class PersonPage extends StatelessWidget {
  const PersonPage({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final p = model.people.byId(id);
        final t = Theme.of(context).textTheme;
        final cs = Theme.of(context).colorScheme;
        if (p == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const EmptyState(icon: Icons.face_rounded, title: 'האדם הזה כבר לא ברשימה'),
          );
        }
        final ids = p.photos;
        final width = MediaQuery.sizeOf(context).width;
        final columns = (width / 110).floor().clamp(3, 8);
        return Scaffold(
          appBar: AppBar(
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'rename') await askName(context, p);
                  if (v == 'forget') {
                    await model.forgetPerson(p.id);
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'rename',
                    child: ListTile(leading: Icon(Icons.edit_outlined), title: Text('שינוי שם')),
                  ),
                  const PopupMenuItem(
                    value: 'forget',
                    child: ListTile(leading: Icon(Icons.person_off_outlined), title: Text('הסר את השם')),
                  ),
                ],
              ),
            ],
          ),
          body: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.l),
                  child: Row(
                    children: [
                      FaceAvatar(p.cover, size: 72),
                      const SizedBox(width: Gap.l),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.named ? p.name : 'מי זה?', style: t.headlineSmall),
                            Text(
                              '${count(ids.length)} תמונות',
                              style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SliverToBoxAdapter(
                child: HintCard(
                  id: 'person',
                  icon: Icons.touch_app_outlined,
                  text: 'לחיצה ארוכה על תמונה שלא שייכת לכאן מוציאה אותה',
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    mainAxisSpacing: 2,
                    crossAxisSpacing: 2,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => GestureDetector(
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => Viewer(ids: ids, index: i),
                        ),
                      ),
                      onLongPress: () async {
                        HapticFeedback.mediumImpact();
                        await model.notHim(p.id, ids[i]);
                        if (context.mounted) toast(context, 'הוצאתי את התמונה מ${p.named ? p.name : 'האדם הזה'}');
                      },
                      child: PhotoThumb(ids[i]),
                    ),
                    childCount: ids.length,
                    addAutomaticKeepAlives: false,
                  ),
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: Gap.xl)),
            ],
          ),
        );
      },
    );
  }
}
