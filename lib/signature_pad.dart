import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'store.dart';
import 'ui.dart';

/// Lets the user pick a saved signature or draw a new one. Returns the PNG file.
Future<File?> pickSignature(BuildContext context) {
  return showModalBottomSheet<File>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _SignatureSheet(),
  );
}

class _SignatureSheet extends StatefulWidget {
  const _SignatureSheet();

  @override
  State<_SignatureSheet> createState() => _SignatureSheetState();
}

class _SignatureSheetState extends State<_SignatureSheet> {
  List<File> _files = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final f = await SignatureStore.list();
    if (mounted) setState(() => _files = f);
  }

  Future<void> _create() async {
    final png = await Navigator.of(context).push<ui.Image?>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => const SignaturePadScreen()),
    );
    if (png == null) return;
    final bytes = await png.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) return;
    final f = await SignatureStore.add(bytes.buffer.asUint8List());
    if (mounted) Navigator.of(context).pop(f);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Signatures', style: theme.textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              _files.isEmpty ? 'Draw your signature once, then reuse it on any PDF.' : 'Tap one to place it on the page.',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
            if (_files.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 320),
                child: GridView.builder(
                  shrinkWrap: true,
                  itemCount: _files.length,
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 220,
                    childAspectRatio: 2.2,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                  ),
                  itemBuilder: (_, i) {
                    final f = _files[i];
                    return Material(
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(color: theme.colorScheme.outlineVariant, width: 2),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.of(context).pop(f),
                        onLongPress: () async {
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (c) => AlertDialog(
                              title: const Text('Delete this signature?'),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
                                FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Delete')),
                              ],
                            ),
                          );
                          if (ok == true) {
                            await SignatureStore.delete(f);
                            _load();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Image.file(f, fit: BoxFit.contain),
                        ),
                      ),
                    );
                  },
                ),
              ),
            const SizedBox(height: 16),
            ChunkyButton(
              label: 'Draw a new signature',
              icon: Icons.draw_rounded,
              color: Duo.purple,
              expand: true,
              onPressed: _create,
            ),
            if (_files.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('Long-press a signature to delete it.',
                  textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}

class SignaturePadScreen extends StatefulWidget {
  const SignaturePadScreen({super.key});

  @override
  State<SignaturePadScreen> createState() => _SignaturePadScreenState();
}

class _SignaturePadScreenState extends State<SignaturePadScreen> {
  final _strokes = <List<Offset>>[];
  Color _color = const Color(0xFF0B1F6B);
  static const _colors = [Color(0xFF0B1F6B), Color(0xFF111111), Color(0xFF1565C0)];
  static const _width = 3.2;

  Future<void> _done() async {
    final pts = _strokes.expand((s) => s).toList();
    if (pts.isEmpty) return;
    var bounds = Rect.fromPoints(pts.first, pts.first);
    for (final p in pts) {
      bounds = bounds.expandToInclude(Rect.fromPoints(p, p));
    }
    bounds = bounds.inflate(_width * 2);
    const scale = 4.0;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    canvas.scale(scale);
    canvas.translate(-bounds.left, -bounds.top);
    _paintStrokes(canvas, _strokes, _color, _width);
    final img = await rec.endRecording().toImage(
          (bounds.width * scale).ceil(),
          (bounds.height * scale).ceil(),
        );
    if (mounted) Navigator.of(context).pop(img);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Draw your signature'),
        actions: [
          TextButton(
            onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
            child: const Text('Clear'),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChunkyButton(label: 'Save', height: 40, onPressed: _strokes.isEmpty ? null : _done),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Container(
              margin: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant, width: 2),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  Positioned(
                    left: 32,
                    right: 32,
                    bottom: 70,
                    child: Container(height: 1.5, color: Colors.black26),
                  ),
                  const Positioned(
                    left: 32,
                    bottom: 76,
                    child: Text('✕', style: TextStyle(color: Colors.black38, fontSize: 20)),
                  ),
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (d) => setState(() => _strokes.add([d.localPosition])),
                      onPanUpdate: (d) => setState(() => _strokes.last.add(d.localPosition)),
                      child: CustomPaint(painter: _StrokePainter(_strokes, _color, _width)),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final c in _colors)
                  ColorDot(color: c, selected: _color == c, onTap: () => setState(() => _color = c), size: 42),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

void _paintStrokes(Canvas canvas, List<List<Offset>> strokes, Color color, double width) {
  final paint = Paint()
    ..color = color
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..isAntiAlias = true;
  for (final s in strokes) {
    if (s.length == 1) {
      canvas.drawCircle(s.first, width / 2, paint..style = PaintingStyle.fill);
      paint.style = PaintingStyle.stroke;
      continue;
    }
    final path = Path()..moveTo(s.first.dx, s.first.dy);
    for (var i = 1; i < s.length - 1; i++) {
      final mid = (s[i] + s[i + 1]) / 2;
      path.quadraticBezierTo(s[i].dx, s[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(s.last.dx, s.last.dy);
    canvas.drawPath(path, paint);
  }
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.strokes, this.color, this.width);
  final List<List<Offset>> strokes;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) => _paintStrokes(canvas, strokes, color, width);

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
