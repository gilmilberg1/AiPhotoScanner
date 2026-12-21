import 'package:flutter/material.dart';

import 'format.dart';
import 'grid.dart';
import 'model.dart';
import 'ui.dart';

/// A plain album: a title and its photos by month.
class AlbumPage extends StatelessWidget {
  const AlbumPage({super.key, required this.title, required this.ids, this.onSave});
  final String title;
  final VoidCallback? onSave;
  final List<int> ids;

  @override
  Widget build(BuildContext context) {
    final dates = [for (final id in ids) model.dateOf(id)?.millisecondsSinceEpoch ?? 0];
    final dated = !dates.contains(0);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: PinchColumns(
        child: CustomScrollView(
          slivers: [
            SliverAppBar(
              pinned: true,
              title: Text(title),
              actions: [
                if (onSave != null)
                  IconButton(
                    tooltip: "שמירת אלבום חכם",
                    onPressed: onSave,
                    icon: const Icon(Icons.bookmark_border_rounded),
                  ),
              ],
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Gap.l, 0, Gap.l, Gap.s),
                child: Text(
                  '${count(ids.length)} ${ids.isNotEmpty && ids.every(model.isVideo) ? 'סרטונים' : 'תמונות'}',
                  style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ),
            if (ids.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: EmptyState(icon: Icons.photo_outlined, title: 'אין כאן תמונות עדיין'),
              ),
            ...photoGrid(
              context,
              ids,
              dates: dated ? dates : null,
              headings: dated ? GridHeadings.months : GridHeadings.none,
              selectable: false,
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }
}
