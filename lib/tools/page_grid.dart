import 'package:flutter/material.dart';
import 'package:pdfrx/pdfrx.dart';

import '../ui.dart';

/// One page in the grid: which source page, extra clockwise rotation, and whether it's selected.
class PageEntry {
  PageEntry(this.index);
  final int index;
  int rotate = 0;
  bool selected = false;
}

enum GridMode { select, organize, rotate }

/// Thumbnails of every page. In [GridMode.organize] long-press to drag pages into a new order.
class PageGrid extends StatefulWidget {
  const PageGrid({
    super.key,
    required this.path,
    required this.entries,
    required this.mode,
    required this.onChanged,
    required this.color,
    this.onLoaded,
  });

  final String path;
  final List<PageEntry> entries;
  final GridMode mode;
  final VoidCallback onChanged;
  final Color color;

  /// Called once with the page count, so the parent can build [entries].
  final ValueChanged<int>? onLoaded;

  @override
  State<PageGrid> createState() => _PageGridState();
}

class _PageGridState extends State<PageGrid> {
  bool _reported = false;

  @override
  Widget build(BuildContext context) {
    return PdfDocumentViewBuilder.file(
      widget.path,
      loadingBuilder: (_) => const Center(child: CircularProgressIndicator()),
      builder: (context, doc) {
        if (doc == null) return const Center(child: CircularProgressIndicator());
        if (!_reported) {
          _reported = true;
          WidgetsBinding.instance.addPostFrameCallback((_) => widget.onLoaded?.call(doc.pages.length));
        }
        return GridView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 150,
            childAspectRatio: 0.66,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
          ),
          itemCount: widget.entries.length,
          itemBuilder: (_, pos) => _tile(doc, pos),
        );
      },
    );
  }

  PdfPageRotation _rotation(PdfDocument doc, PageEntry e) {
    final base = doc.pages[e.index].rotation.index;
    return PdfPageRotation.values[(base + e.rotate ~/ 90) % 4];
  }

  Widget _thumb(PdfDocument doc, PageEntry e, {bool dim = false}) {
    final s = DuoSurface.of(context);
    final sel = widget.mode == GridMode.select && e.selected;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 120),
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: sel ? widget.color : s.border, width: sel ? 3 : 2),
      ),
      padding: const EdgeInsets.all(6),
      child: Column(children: [
        Expanded(
          child: Stack(children: [
            Positioned.fill(
              child: Opacity(
                opacity: dim ? 0.35 : 1,
                child: PdfPageView(
                  document: doc,
                  pageNumber: e.index + 1,
                  rotationOverride: _rotation(doc, e),
                  maximumDpi: 72,
                  decoration: const BoxDecoration(color: Colors.white),
                ),
              ),
            ),
            if (widget.mode == GridMode.select)
              Positioned(
                right: 2,
                top: 2,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: sel ? widget.color : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: sel ? Colors.white : s.border, width: 2),
                  ),
                  child: sel ? const Icon(Icons.check_rounded, color: Colors.white, size: 18) : null,
                ),
              ),
          ]),
        ),
        const SizedBox(height: 4),
        Row(children: [
          Expanded(
            child: Text(
              '${e.index + 1}',
              textAlign: widget.mode == GridMode.organize ? TextAlign.left : TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w900, color: s.muted),
            ),
          ),
          if (widget.mode == GridMode.organize) ...[
            _mini(Icons.rotate_right_rounded, Duo.blue, () {
              e.rotate = (e.rotate + 90) % 360;
              widget.onChanged();
            }),
            const SizedBox(width: 4),
            _mini(Icons.delete_rounded, Duo.red, () {
              widget.entries.remove(e);
              widget.onChanged();
            }),
          ],
        ]),
      ]),
    );
  }

  Widget _mini(IconData icon, Color color, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 28,
          height: 26,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
            border: Border(bottom: BorderSide(color: Duo.edgeOf(color), width: 3)),
          ),
          child: Icon(icon, size: 16, color: Colors.white),
        ),
      );

  Widget _tile(PdfDocument doc, int pos) {
    final e = widget.entries[pos];
    switch (widget.mode) {
      case GridMode.select:
        return GestureDetector(
          onTap: () {
            e.selected = !e.selected;
            widget.onChanged();
          },
          child: _thumb(doc, e),
        );
      case GridMode.rotate:
        return GestureDetector(
          onTap: () {
            e.rotate = (e.rotate + 90) % 360;
            widget.onChanged();
          },
          child: _thumb(doc, e),
        );
      case GridMode.organize:
        return DragTarget<PageEntry>(
          onWillAcceptWithDetails: (d) => d.data != e,
          onAcceptWithDetails: (d) {
            final list = widget.entries;
            list.remove(d.data);
            list.insert(list.indexOf(e) + (pos > list.indexOf(e) ? 1 : 0), d.data);
            widget.onChanged();
          },
          builder: (context, candidate, _) => LayoutBuilder(
            builder: (context, box) => LongPressDraggable<PageEntry>(
              data: e,
              feedback: SizedBox(
                width: box.maxWidth,
                height: box.maxHeight,
                child: Transform.rotate(angle: 0.05, child: Material(color: Colors.transparent, child: _thumb(doc, e))),
              ),
              childWhenDragging: _thumb(doc, e, dim: true),
              child: AnimatedScale(
                duration: const Duration(milliseconds: 120),
                scale: candidate.isNotEmpty ? 0.9 : 1,
                child: Stack(children: [
                  Positioned.fill(child: _thumb(doc, e)),
                  if (candidate.isNotEmpty)
                    Positioned(
                      left: 0,
                      top: 10,
                      bottom: 30,
                      child: Container(width: 5, decoration: BoxDecoration(color: widget.color, borderRadius: BorderRadius.circular(3))),
                    ),
                ]),
              ),
            ),
          ),
        );
    }
  }
}
