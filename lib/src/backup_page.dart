import 'package:flutter/material.dart';

import 'model.dart';
import 'native.dart';
import 'ui.dart';

/// Carries what the user taught the app to another phone: names and faces,
/// the family tree, search corrections, favorites and albums. The file goes
/// only where the user saves it.
class BackupPage extends StatefulWidget {
  const BackupPage({super.key, this.preview});

  /// For screenshots: shows this answer as if a backup step had just ended.
  final Map? preview;

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  bool _busy = false;
  String? _done;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    final p = widget.preview;
    if (p != null) _show(p, restore: p.containsKey('peopleAdded'));
  }

  void _show(Map r, {required bool restore}) {
    if (r['cancelled'] == true) {
      _done = null;
      return;
    }
    if (r['error'] != null) {
      _failed = true;
      _done = r['error'] as String;
      return;
    }
    _failed = false;
    if (!restore) {
      _done =
          'הגיבוי נשמר: ${r['people']} אנשים, ${r['fixes']} תיקוני חיפוש. '
          'עכשיו אפשר לפתוח את הקובץ בטלפון החדש.';
      return;
    }
    final parts = <String>[
      if ((r['peopleAdded'] as int? ?? 0) > 0) '${r['peopleAdded']} אנשים חדשים',
      if ((r['peopleJoined'] as int? ?? 0) > 0) '${r['peopleJoined']} שכבר היו כאן חוברו',
      if ((r['ties'] as int? ?? 0) > 0) '${r['ties']} קשרים בעץ',
      if ((r['fixes'] as int? ?? 0) > 0) '${r['fixes']} תיקוני חיפוש',
      if ((r['favorites'] as int? ?? 0) > 0) '${r['favorites']} מועדפים',
    ];
    final found = r['found'] as int? ?? 0;
    final photos = r['photos'] as int? ?? 0;
    _done = [
      parts.isEmpty ? 'השחזור הסתיים. הכל כבר היה בטלפון הזה.' : 'השחזור הסתיים: ${parts.join(', ')}.',
      if (photos > found) 'נמצאו כאן $found מתוך $photos התמונות מהגיבוי. מה ששייך לתמונות שלא הועברו לא נוסף.',
      'האנשים יזוהו בשאר התמונות כשהסריקה תסתיים.',
    ].join('\n');
  }

  Future<void> _run({required bool restore}) async {
    setState(() {
      _busy = true;
      _done = null;
    });
    final r = restore ? await Native.backupRestore() : await Native.backupSave();
    if (restore && r['error'] == null && r['cancelled'] != true) await model.reloadRestored();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _show(r, restore: restore);
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    Widget card({
      required IconData icon,
      required String title,
      required String where,
      required String text,
      required String action,
      required bool restore,
    }) => Container(
      margin: const EdgeInsets.only(bottom: Gap.l),
      padding: const EdgeInsets.all(Gap.l),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: .4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: cs.primary),
              const SizedBox(width: Gap.s),
              Expanded(child: Text(title, style: t.titleMedium)),
              Text(where, style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: Gap.s),
          Text(text, style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: Gap.m),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonal(
              onPressed: _busy ? null : () => _run(restore: restore),
              child: Text(action),
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('גיבוי ומעבר טלפון')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Gap.l, Gap.s, Gap.l, 28),
        children: [
          Text(
            'השמות, עץ המשפחה, תיקוני החיפוש, המועדפים והאלבומים נשמרים רק בטלפון הזה. '
            'קובץ גיבוי מעביר אותם לטלפון אחר. הקובץ נשמר רק איפה שתבחר.',
            style: t.bodyMedium,
          ),
          const SizedBox(height: Gap.l),
          card(
            icon: Icons.save_alt_rounded,
            title: 'שמירת גיבוי',
            where: 'בטלפון הישן',
            text: 'יוצר קובץ אחד. אפשר לשמור אותו בגוגל דרייב, או בטלפון ואז להעביר.',
            action: 'שמירת קובץ גיבוי',
            restore: false,
          ),
          card(
            icon: Icons.settings_backup_restore_rounded,
            title: 'שחזור מגיבוי',
            where: 'בטלפון החדש',
            text:
                'פותחים את הקובץ. מה שכבר יש בטלפון הזה נשאר, ומה שבגיבוי מתווסף אליו. '
                'אנשים עם אותו שם מתחברים לאדם אחד.',
            action: 'בחירת קובץ גיבוי',
            restore: true,
          ),
          if (_busy)
            const Center(
              child: Padding(padding: EdgeInsets.all(Gap.l), child: CircularProgressIndicator()),
            ),
          if (_done != null)
            Container(
              padding: const EdgeInsets.all(Gap.l),
              decoration: BoxDecoration(
                color: _failed ? cs.errorContainer : cs.primaryContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                _done!,
                style: t.bodyMedium?.copyWith(color: _failed ? cs.onErrorContainer : cs.onPrimaryContainer),
              ),
            ),
        ],
      ),
    );
  }
}
