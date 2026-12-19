import 'package:flutter/material.dart';

import 'actions.dart';
import 'cleanup_logic.dart';
import 'home.dart' show count;
import 'model.dart';
import 'thumbs.dart';
import 'viewer.dart';

/// An album that fills itself: receipts, documents and cards found in the gallery.
class DocumentsPage extends StatefulWidget {
  const DocumentsPage({super.key});

  @override
  State<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends State<DocumentsPage> {
  DocKind? _kind;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => model.analyze());
  }

  static const _names = {
    DocKind.receipt: 'קבלות וחשבוניות',
    DocKind.document: 'מסמכים',
    DocKind.card: 'תעודות וכרטיסים',
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: model,
      builder: (context, _) {
        final s = model.suggestions;
        final a = model.analysis;
        List<int> ids = const [];
        if (s != null && a != null) {
          ids = _kind == null ? [for (final l in s.documents.values) ...l] : s.documents[_kind]!;
          ids = List.of(ids)..sort((x, y) => a.dates[a.row(y)!].compareTo(a.dates[a.row(x)!]));
        }
        final width = MediaQuery.sizeOf(context).width;
        final columns = (width / 120).floor().clamp(3, 8);
        return Scaffold(
          appBar: AppBar(title: const Text('מסמכים וקבלות')),
          body: s == null
              ? Center(
                  child: model.analyzeError == null
                      ? const CircularProgressIndicator()
                      : Text('הבדיקה נכשלה: ${model.analyzeError}'),
                )
              : CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        child: Row(
                          children: [
                            ChoiceChip(
                              label: Text('הכל (${count(s.documents.values.fold(0, (n, l) => n + l.length))})'),
                              selected: _kind == null,
                              onSelected: (_) => setState(() => _kind = null),
                            ),
                            for (final k in DocKind.values) ...[
                              const SizedBox(width: 8),
                              ChoiceChip(
                                label: Text('${_names[k]} (${count(s.documents[k]!.length)})'),
                                selected: _kind == k,
                                onSelected: (_) => setState(() => _kind = k),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (ids.isEmpty)
                      const SliverFillRemaining(hasScrollBody: false, child: Center(child: Text('לא נמצאו כאן תמונות')))
                    else
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        sliver: SliverGrid(
                          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: columns,
                            mainAxisSpacing: 3,
                            crossAxisSpacing: 3,
                          ),
                          delegate: SliverChildBuilderDelegate(
                            (context, i) => GestureDetector(
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => Viewer(ids: ids, index: i),
                                ),
                              ),
                              onLongPress: () => showPhotoActions(context, ids[i]),
                              child: ClipRRect(borderRadius: BorderRadius.circular(4), child: PhotoThumb(ids[i])),
                            ),
                            childCount: ids.length,
                            addAutomaticKeepAlives: false,
                          ),
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                ),
        );
      },
    );
  }
}
