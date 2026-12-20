// Teaching the search: "not this, it is ..." on a result, and a page with
// all corrections and the small layer the phone trains from them.

import 'package:flutter/material.dart';

import 'actions.dart';
import 'format.dart';
import 'model.dart';
import 'native.dart';
import 'thumbs.dart';
import 'ui.dart';

/// Asks what is in photos that came up by mistake, and teaches the search.
/// Returns true when the correction was saved.
Future<bool> askCorrection(BuildContext context, List<int> ids) async {
  final words = model.searchWords;
  if (words.isEmpty || ids.isEmpty) return false;
  List<String> labels = const [];
  try {
    final info = await Native.learning();
    final seen = <String>{};
    labels = [
      for (final f in (info['fixes'] as List? ?? const []))
        if (((f as Map)['label'] as String? ?? '').isNotEmpty && seen.add(f['label'] as String)) f['label'] as String,
    ].take(6).toList();
  } catch (_) {}
  if (!context.mounted) return false;
  final label = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => _CorrectionSheet(ids: ids, words: words, labels: labels),
  );
  if (label == null || !context.mounted) return false;
  await model.correctAll(ids, label);
  if (context.mounted) {
    final what = ids.length == 1 ? 'התמונה' : '${count(ids.length)} התמונות';
    toast(context, label.isEmpty ? 'הבנתי. $what לא יופיעו ב"$words"' : 'הבנתי, זה $label. החיפוש יזכור את זה');
  }
  return true;
}

class _CorrectionSheet extends StatefulWidget {
  const _CorrectionSheet({required this.ids, required this.words, required this.labels});
  final List<int> ids;
  final String words;
  final List<String> labels;

  @override
  State<_CorrectionSheet> createState() => _CorrectionSheetState();
}

class _CorrectionSheetState extends State<_CorrectionSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox.square(dimension: 64, child: PhotoThumb(widget.ids.first)),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.ids.length == 1
                          ? 'זה לא "${widget.words}"'
                          : '${count(widget.ids.length)} תמונות הן לא "${widget.words}"',
                      style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    Text(
                      widget.ids.length == 1 ? 'מה יש בתמונה?' : 'מה יש בהן?',
                      style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _text,
            autofocus: true,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              hintText: 'למשל: תעודת שוטר',
              filled: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
            ),
            onSubmitted: (v) => Navigator.pop(context, v.trim()),
          ),
          if (widget.labels.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final l in widget.labels) ActionChip(label: Text(l), onPressed: () => Navigator.pop(context, l)),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(onPressed: () => Navigator.pop(context, ''), child: const Text('רק לא קשור')),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ListenableBuilder(
                  listenable: _text,
                  builder: (context, _) => FilledButton(
                    onPressed: _text.text.trim().isEmpty ? null : () => Navigator.pop(context, _text.text.trim()),
                    child: const Text('שמור'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Every correction, and the layer trained from them.
class LearningPage extends StatefulWidget {
  const LearningPage({super.key});

  @override
  State<LearningPage> createState() => _LearningPageState();
}

class _LearningPageState extends State<LearningPage> {
  Map _info = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final i = await Native.learning();
      if (mounted) setState(() => _info = i);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final fixes = (_info['fixes'] as List? ?? const []).cast<Map>();
    final needed = (_info['needed'] as num?)?.toInt() ?? 30;
    final perLabel = (_info['perLabel'] as num?)?.toInt() ?? 5;
    final hasLayer = _info['hasLayer'] == true;
    final layerOn = _info['layerOn'] != false;
    final trainedAt = (_info['trainedAt'] as num?)?.toInt() ?? 0;
    final trainedOn = (_info['trainedOn'] as num?)?.toInt() ?? 0;
    final lastResult = _info['lastResult'] as String? ?? '';
    final byLabel = <String, int>{};
    for (final f in fixes) {
      final l = f['label'] as String? ?? '';
      if (l.isNotEmpty) byLabel[l] = (byLabel[l] ?? 0) + 1;
    }
    final maxPer = byLabel.values.fold(0, (a, b) => a > b ? a : b);
    final ready = fixes.length >= needed && maxPer >= perLabel;
    return Scaffold(
      appBar: AppBar(title: const Text('החיפוש לומד ממך')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(Gap.xl),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(colors: [cs.primaryContainer, cs.tertiaryContainer]),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${count(fixes.length)} תיקונים',
                  style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800, color: cs.onPrimaryContainer),
                ),
                const SizedBox(height: 6),
                Text(
                  'כל תיקון משפיע מיד על החיפוש הבא. מ-$needed תיקונים, עם $perLabel לפחות לשם אחד, '
                  'הטלפון גם מתאמן עליהם בלילה כשהוא בטעינה.',
                  style: t.bodyMedium?.copyWith(color: cs.onPrimaryContainer),
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (fixes.length / needed).clamp(0.0, 1.0),
                    minHeight: 8,
                    backgroundColor: cs.onPrimaryContainer.withValues(alpha: 0.12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.m),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  value: hasLayer && layerOn,
                  onChanged: hasLayer
                      ? (v) async {
                          await Native.setLayer(v);
                          _load();
                        }
                      : null,
                  title: const Text('להשתמש במה שהחיפוש למד'),
                  subtitle: Text(
                    hasLayer
                        ? 'אומן ב-${_date(trainedAt)} על ${count(trainedOn)} תיקונים. כיבוי מחזיר למצב שלפני האימון.'
                        : 'עוד לא היה אימון',
                  ),
                ),
                if (lastResult.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.fact_check_outlined),
                    title: const Text('בדיקה אחרונה'),
                    subtitle: Text(lastResult),
                  ),
                ListTile(
                  leading: const Icon(Icons.model_training_rounded),
                  title: const Text('לאמן עכשיו'),
                  subtitle: Text(
                    ready
                        ? 'רץ ברקע. לפני שהחיפוש משתמש בזה, נבדק שהחיפושים שלך לא נהיו גרועים יותר.'
                        : 'צריך עוד ${count((needed - fixes.length).clamp(0, needed))} תיקונים',
                  ),
                  enabled: ready,
                  onTap: ready
                      ? () async {
                          await Native.trainNow();
                          if (context.mounted) toast(context, 'האימון התחיל ברקע');
                        }
                      : null,
                ),
              ],
            ),
          ),
          if (fixes.isNotEmpty) ...[
            const SizedBox(height: Gap.l),
            Text('התיקונים שלך', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: Gap.s),
            for (final f in fixes)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox.square(dimension: 52, child: PhotoThumb((f['photo'] as num).toInt())),
                ),
                title: Text(
                  (f['label'] as String? ?? '').isEmpty ? 'לא "${f['query']}"' : '${f['label']}',
                  style: t.titleSmall,
                ),
                subtitle: (f['label'] as String? ?? '').isEmpty ? null : Text('לא "${f['query']}"'),
                trailing: IconButton(
                  tooltip: 'מחק את התיקון',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () async {
                    await Native.removeCorrection((f['photo'] as num).toInt(), f['query'] as String? ?? '');
                    _load();
                  },
                ),
              ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyState(
                icon: Icons.school_outlined,
                title: 'עוד אין תיקונים',
                subtitle: 'בתוצאות חיפוש, בוחרים תמונות שלא שייכות ולוחצים "לא זה"',
              ),
            ),
        ],
      ),
    );
  }

  static String _date(int ms) {
    if (ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return '${d.day} ב${hebrewMonths[d.month - 1]}';
  }
}
