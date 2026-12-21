import 'package:flutter/material.dart';

import 'format.dart';
import 'shell.dart';
import 'grid.dart';
import 'model.dart';
import 'ui.dart';

/// A plain album: a title and its photos by month.
class AlbumPage extends StatelessWidget {
  const AlbumPage({super.key, required this.title, required this.ids, this.onSave, this.album, this.preview = false});
  final String? album;
  final bool preview;
  final String title;
  final VoidCallback? onSave;
  final List<int> ids;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final ids = album == null
            ? this.ids.where((id) => !model.removedIds.contains(id)).toList()
            : this.ids.where((id) => model.albums[album]?.contains(id) == true).toList();
        final selecting = !preview && model.selecting;
        final dates = [for (final id in ids) model.dateOf(id)?.millisecondsSinceEpoch ?? 0];
        final dated = !dates.contains(0);
        final t = Theme.of(context).textTheme;
        final cs = Theme.of(context).colorScheme;
        return PopScope(
          canPop: !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && selecting) model.endSelecting();
          },
          child: Scaffold(
            bottomNavigationBar: selecting ? SelectionDock(album: album) : null,
            body: PinchColumns(
              child: CustomScrollView(
                slivers: [
                  if (selecting)
                    SelectionBar(ids: ids)
                  else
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
                    selectable: !preview,
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 24)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
