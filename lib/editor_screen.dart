import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:share_plus/share_plus.dart';

import 'native.dart';
import 'signature_pad.dart';
import 'store.dart';
import 'text_sheets.dart';
import 'tools/engine.dart';
import 'ui.dart';

enum Tool { view, editText, addText, sign, draw, highlight, whiteout, redact }

extension on Tool {
  String get label => switch (this) {
        Tool.view => 'Scroll',
        Tool.editText => 'Edit text',
        Tool.addText => 'Add text',
        Tool.sign => 'Sign',
        Tool.draw => 'Draw',
        Tool.highlight => 'Highlight',
        Tool.whiteout => 'Whiteout',
        Tool.redact => 'Redact',
      };
  IconData get icon => switch (this) {
        Tool.view => Icons.pan_tool_rounded,
        Tool.editText => Icons.edit_note_rounded,
        Tool.addText => Icons.text_fields_rounded,
        Tool.sign => Icons.draw_rounded,
        Tool.draw => Icons.gesture_rounded,
        Tool.highlight => Icons.highlight_rounded,
        Tool.whiteout => Icons.format_color_reset_outlined,
        Tool.redact => Icons.hide_source_rounded,
      };
  Color get color => switch (this) {
        Tool.view => Duo.green,
        Tool.editText => Duo.blue,
        Tool.addText => Duo.orange,
        Tool.sign => Duo.purple,
        Tool.draw => Duo.red,
        Tool.highlight => Duo.yellow,
        Tool.whiteout => Duo.grey,
        Tool.redact => const Color(0xFF4B4B4B),
      };
  bool get capturesDrag => this == Tool.draw || this == Tool.highlight || this == Tool.whiteout || this == Tool.redact;
}

class _Placement {
  _Placement(this.page, this.rect, this.file);
  final int page;
  Rect rect; // page points
  final File file;
}

class EditorScreen extends StatefulWidget {
  const EditorScreen({super.key, required this.entry, this.initialTool = Tool.view});
  final DocEntry entry;

  /// Tool selected when the editor opens (e.g. Sign from the tools grid).
  final Tool initialTool;

  @override
  State<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends State<EditorScreen> {
  final _controller = PdfViewerController();
  final _viewerKey = GlobalKey();
  late List<String> _versions = [widget.entry.path];
  int _cur = 0;
  String get _path => _versions[_cur];

  late Tool _tool = widget.initialTool;
  bool _firstReady = true;
  bool _busy = false;
  Matrix4? _restore;

  final Map<int, PageInfo> _info = {};
  final Set<int> _loading = {};

  _Placement? _placement;

  final Map<int, List<List<Offset>>> _ink = {};
  Color _inkColor = const Color(0xFF0B1F6B);
  double _inkWidth = 2;

  int? _dragPage;
  Offset? _dragStart;
  Rect? _dragRect;

  static const _inkColors = [Color(0xFF0B1F6B), Color(0xFF111111), Color(0xFFD32F2F), Color(0xFF2E7D32)];
  static const _highlight = Color(0xFFFFEB3B);

  @override
  void dispose() {
    DocStore.prune(widget.entry, {widget.entry.path});
    super.dispose();
  }

  // ------------------------------------------------------------------ versions

  Future<T?> _apply<T>(Future<T> Function(String inPath, String outPath) op, {bool Function(T)? isOk}) async {
    setState(() => _busy = true);
    try {
      final out = await DocStore.newVersionPath(widget.entry);
      final r = await op(_path, out);
      if (isOk != null && !isOk(r)) return r;
      _remember();
      setState(() {
        _versions = [..._versions.sublist(0, _cur + 1), out];
        _cur++;
        _info.clear();
        _loading.clear();
      });
      _persist();
      return r;
    } on PlatformException catch (e) {
      _snack(e.message ?? 'Something went wrong');
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _remember() {
    if (_controller.isReady) _restore = _controller.value.clone();
  }

  void _persist() {
    widget.entry
      ..path = _path
      ..updated = DateTime.now();
    DocStore.save(widget.entry);
  }

  void _undo() => _go(_cur - 1);
  void _redo() => _go(_cur + 1);

  void _go(int i) {
    if (i < 0 || i >= _versions.length) return;
    _remember();
    setState(() {
      _cur = i;
      _info.clear();
      _loading.clear();
      _placement = null;
      _ink.clear();
    });
    _persist();
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), behavior: SnackBarBehavior.floating));
  }

  // ------------------------------------------------------------------ page geometry

  int get _pageIndex => ((_controller.isReady ? _controller.pageNumber : null) ?? 1) - 1;

  (int, Offset)? _hitPage(Offset docPos) {
    if (!_controller.isReady) return null;
    final layouts = _controller.layout.pageLayouts;
    for (var i = 0; i < layouts.length; i++) {
      final r = layouts[i];
      if (r.contains(docPos)) {
        final page = _controller.document.pages[i];
        return (i, (docPos - r.topLeft) * (page.width / r.width));
      }
    }
    return null;
  }

  Future<PageInfo?> _pageInfo(int page) async {
    if (_info[page] != null) return _info[page];
    try {
      final path = _path;
      final info = await PdfNative.analyzePage(path, page);
      if (path == _path && mounted) setState(() => _info[page] = info);
      return info;
    } on PlatformException catch (e) {
      _snack(e.message ?? 'Could not read this page');
      return null;
    }
  }

  void _ensureInfo(int page) {
    if (_info.containsKey(page) || _loading.contains(page)) return;
    _loading.add(page);
    Future.microtask(() => _pageInfo(page));
  }

  // ------------------------------------------------------------------ tools

  Future<void> _setTool(Tool t) async {
    if (_ink.isNotEmpty) await _commitInk();
    setState(() {
      _tool = t;
      _placement = null;
    });
    if (t == Tool.sign) _chooseSignature();
  }

  bool _onTap(BuildContext context, PdfViewerController c, PdfViewerGeneralTapHandlerDetails d) {
    if (d.type != PdfViewerGeneralTapType.tap) return false;
    if (_tool != Tool.editText && _tool != Tool.addText) return false;
    final hit = _hitPage(d.documentPosition);
    if (hit == null) return false;
    final (page, pt) = hit;
    if (_tool == Tool.editText) {
      _editTextAt(page, pt);
    } else {
      _addTextAt(page, pt);
    }
    return true;
  }

  Future<void> _editTextAt(int page, Offset pt) async {
    final info = await _pageInfo(page);
    if (info == null) return;
    final run = info.runAt(pt);
    if (run == null) {
      _snack(info.runs.isEmpty
          ? 'This page has no real text (it may be a scan or picture). Use Whiteout + Add text instead.'
          : 'No text there. Tap directly on a line of text.');
      return;
    }
    if (!run.editable) {
      _snack('This text is part of a graphic and can\'t be edited directly. Use Whiteout + Add text.');
      return;
    }
    if (!mounted) return;
    final text = await showEditTextSheet(context, run);
    if (text == null || text == run.text) return;
    await _editRun(page, run, text, false);
  }

  Future<void> _editRun(int page, TextRunInfo run, String text, bool fallback) async {
    final r = await _apply(
      (i, o) => PdfNative.editRun(i, o, page, run.id, text, allowFallback: fallback),
      isOk: (EditResult r) => r.ok,
    );
    if (r == null || !mounted) return;
    if (r.ok) return _done(r);
    final choice = await showMissingGlyphsDialog(context, r.missing, run.font);
    if (choice == true) await _editRun(page, run, text, true);
  }

  void _done(EditResult r) {
    celebrate(context);
    _noteFilled(r);
  }

  void _noteFilled(EditResult r) {
    if (r.filled.isEmpty) return;
    final letters = r.filled.split('').join(' ');
    _snack('"$letters" weren\'t stored in this PDF, so they were drawn with ${r.twin}, its look-alike.');
  }

  Future<void> _addTextAt(int page, Offset pt) async {
    final info = await _pageInfo(page);
    if (info == null || !mounted) return;
    // Default to the nearest line's font and size so new text blends in.
    TextRunInfo? near;
    var best = double.infinity;
    for (final r in info.runs.where((r) => r.editable)) {
      final d = (r.rect.center - pt).distance;
      if (d < best) {
        best = d;
        near = r;
      }
    }
    final spec = await showAddTextSheet(context, info, near);
    if (spec == null) return;
    await _addText(page, pt, spec, false);
  }

  Future<void> _addText(int page, Offset pt, AddTextSpec spec, bool fallback) async {
    final topLeft = Offset(pt.dx, pt.dy - spec.size * 0.5);
    final r = await _apply(
      (i, o) => PdfNative.addText(i, o, page,
          topLeft: topLeft,
          size: spec.size,
          color: spec.color,
          text: spec.text,
          fontRunId: spec.fontRunId,
          stdFont: spec.stdFont,
          allowFallback: fallback),
      isOk: (EditResult r) => r.ok,
    );
    if (r == null || !mounted) return;
    if (r.ok) return _done(r);
    final choice = await showMissingGlyphsDialog(context, r.missing, spec.fontName);
    if (choice == true) await _addText(page, pt, spec, true);
  }

  Future<void> _chooseSignature() async {
    final file = await pickSignature(context);
    if (file == null || !mounted || !_controller.isReady) return;
    final bytes = await file.readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final img = (await codec.getNextFrame()).image;
    final aspect = img.height / img.width;
    img.dispose();

    // Drop it in the middle of what's on screen.
    var page = _pageIndex;
    Offset? center;
    final box = _viewerKey.currentContext?.findRenderObject() as RenderBox?;
    if (box != null) {
      final doc = _controller.globalToDocument(box.localToGlobal(box.size.center(Offset.zero)));
      final hit = doc == null ? null : _hitPage(doc);
      if (hit != null) (page, center) = hit;
    }
    final p = _controller.document.pages[page];
    center ??= Offset(p.width / 2, p.height / 2);
    final w = math.min(170.0, p.width * 0.4);
    final h = w * aspect;
    setState(() => _placement = _Placement(page, Rect.fromCenter(center: center!, width: w, height: h), file));
  }

  Future<void> _placeSignature() async {
    final pl = _placement;
    if (pl == null) return;
    final ok = await _apply((i, o) async {
      await PdfNative.addImage(i, o, pl.page, pl.rect, pl.file.path);
      return true;
    });
    if (ok == true) {
      setState(() => _placement = null);
      if (mounted) celebrate(context, text: 'Signed!', icon: Icons.draw_rounded);
    }
  }

  Future<void> _commitInk() async {
    final pages = Map.of(_ink);
    if (pages.isEmpty) return;
    var path = _path;
    setState(() => _busy = true);
    try {
      // One version for all pages touched.
      final out = await DocStore.newVersionPath(widget.entry);
      var cur = path;
      final entries = pages.entries.toList();
      for (var k = 0; k < entries.length; k++) {
        final target = k == entries.length - 1 ? out : '$out.$k.tmp';
        await PdfNative.addInk(cur, target, entries[k].key, entries[k].value, color: _inkColor, width: _inkWidth);
        if (cur != path) File(cur).deleteSync();
        cur = target;
      }
      _remember();
      setState(() {
        _versions = [..._versions.sublist(0, _cur + 1), out];
        _cur++;
        _info.clear();
        _loading.clear();
        _ink.clear();
      });
      _persist();
    } on PlatformException catch (e) {
      _snack(e.message ?? 'Could not save drawing');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _commitRect(int page, Rect r) async {
    if (r.width < 2 || r.height < 2) return;
    if (_tool == Tool.highlight) {
      await _apply((i, o) async {
        await PdfNative.addRect(i, o, page, r, color: _highlight, alpha: 0.45, multiply: true);
        return true;
      });
    } else if (_tool == Tool.redact) {
      final flat = await _apply((i, o) => PdfTools.redact(i, o, page, [r]));
      if (flat != null && mounted) {
        celebrate(context, text: 'Redacted!', icon: Icons.hide_source_rounded);
        if (flat) _snack('Some of that area was part of a graphic, so this page was turned into an image to be sure it\'s gone.');
      }
    } else {
      await _apply((i, o) async {
        await PdfNative.addRect(i, o, page, r, color: Colors.white);
        return true;
      });
    }
  }

  Future<void> _pageAction(String action) async {
    final page = _pageIndex;
    switch (action) {
      case 'rotate':
        await _apply((i, o) async {
          await PdfNative.rotatePage(i, o, page, 90);
          return true;
        });
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text('Delete page ${page + 1}?'),
            content: const Text('You can bring it back with Undo.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                style: FilledButton.styleFrom(backgroundColor: Duo.red),
                child: const Text('Delete'),
              ),
            ],
          ),
        );
        if (ok == true) {
          await _apply((i, o) async {
            await PdfNative.deletePage(i, o, page);
            return true;
          });
        }
    }
  }

  String get _exportName {
    var n = widget.entry.name;
    if (n.toLowerCase().endsWith('.pdf')) n = n.substring(0, n.length - 4);
    return '$n (edited).pdf';
  }

  Future<void> _save() async {
    if (_ink.isNotEmpty) await _commitInk();
    final bytes = await File(_path).readAsBytes();
    try {
      final uri = await FilePicker.saveFile(fileName: _exportName, bytes: bytes, mimeType: 'application/pdf');
      if (uri != null && mounted) celebrate(context, text: 'Saved!', icon: Icons.download_rounded);
    } catch (e) {
      _snack('Could not save: $e');
    }
  }

  Future<void> _share() async {
    if (_ink.isNotEmpty) await _commitInk();
    final tmp = File('${Directory.systemTemp.path}/$_exportName');
    await File(_path).copy(tmp.path);
    await SharePlus.instance.share(ShareParams(files: [XFile(tmp.path, mimeType: 'application/pdf')]));
  }

  // ------------------------------------------------------------------ overlays

  List<Widget> _overlays(BuildContext context, Rect pageRect, PdfPage page) {
    final index = page.pageNumber - 1;
    final scale = pageRect.width / page.width;
    final out = <Widget>[];

    if (_tool == Tool.editText) {
      _ensureInfo(index);
      final info = _info[index];
      if (info != null) {
        out.add(IgnorePointer(
          child: Stack(children: [
            for (final r in info.runs)
              Positioned.fromRect(
                rect: Rect.fromLTRB(r.rect.left * scale, r.rect.top * scale, r.rect.right * scale,
                        r.rect.bottom * scale)
                    .inflate(1.5),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: r.editable ? Duo.blue.withValues(alpha: 0.10) : const Color(0x0F000000),
                    border: Border.all(
                      color: r.editable ? Duo.blue.withValues(alpha: 0.75) : const Color(0x33000000),
                      width: 1.2,
                    ),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
          ]),
        ));
      }
    }

    if (_tool.capturesDrag) {
      Offset toPage(Offset local) => local / scale;
      out.add(Positioned.fill(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanStart: (d) {
            final p = toPage(d.localPosition);
            setState(() {
              if (_tool == Tool.draw) {
                (_ink[index] ??= []).add([p]);
              } else {
                _dragPage = index;
                _dragStart = p;
                _dragRect = Rect.fromPoints(p, p);
              }
            });
          },
          onPanUpdate: (d) {
            final p = toPage(d.localPosition);
            setState(() {
              if (_tool == Tool.draw) {
                _ink[index]?.last.add(p);
              } else if (_dragStart != null) {
                _dragRect = Rect.fromPoints(_dragStart!, p);
              }
            });
          },
          onPanEnd: (_) {
            if (_tool != Tool.draw && _dragRect != null && _dragPage == index) {
              final r = _dragRect!;
              setState(() {
                _dragRect = null;
                _dragStart = null;
              });
              _commitRect(index, r);
            }
          },
          child: CustomPaint(
            painter: _PendingPainter(
              scale: scale,
              ink: _ink[index] ?? const [],
              inkColor: _inkColor,
              inkWidth: _inkWidth,
              rect: _dragPage == index ? _dragRect : null,
              rectColor: switch (_tool) {
                Tool.highlight => _highlight.withValues(alpha: 0.45),
                Tool.redact => Colors.black,
                _ => Colors.white,
              },
            ),
          ),
        ),
      ));
    }

    final pl = _placement;
    if (pl != null && pl.page == index) {
      final r = Rect.fromLTRB(pl.rect.left * scale, pl.rect.top * scale, pl.rect.right * scale, pl.rect.bottom * scale);
      const handle = 28.0;
      out.add(Positioned.fromRect(
        rect: r,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (d) => setState(() => pl.rect = pl.rect.shift(d.delta / scale)),
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(color: Duo.purple, width: 2),
              borderRadius: BorderRadius.circular(4),
              color: Duo.purple.withValues(alpha: 0.06),
            ),
            child: Image.file(pl.file, fit: BoxFit.fill),
          ),
        ),
      ));
      out.add(Positioned(
        left: r.right - handle / 2,
        top: r.bottom - handle / 2,
        width: handle,
        height: handle,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onPanUpdate: (d) => setState(() {
            final aspect = pl.rect.height / pl.rect.width;
            final w = math.max(30.0, pl.rect.width + d.delta.dx / scale);
            pl.rect = Rect.fromLTWH(pl.rect.left, pl.rect.top, w, w * aspect);
          }),
          child: Container(
            decoration: BoxDecoration(
              color: Duo.purple,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
            ),
            child: const Icon(Icons.open_in_full, size: 14, color: Colors.white),
          ),
        ),
      ));
    }
    return out;
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = DuoSurface.of(context);
    return PopScope(
      canPop: _ink.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) {
          await _commitInk();
          if (context.mounted) Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        backgroundColor: s.alt,
        appBar: AppBar(
          titleSpacing: 0,
          title: Text(widget.entry.name,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
          actions: [
            IconButton(
              tooltip: 'Undo',
              onPressed: _cur > 0 && !_busy ? _undo : null,
              icon: const Icon(Icons.undo_rounded),
            ),
            IconButton(
              tooltip: 'Redo',
              onPressed: _cur < _versions.length - 1 && !_busy ? _redo : null,
              icon: const Icon(Icons.redo_rounded),
            ),
            IconButton(tooltip: 'Share', onPressed: _busy ? null : _share, icon: const Icon(Icons.share_rounded)),
            PopupMenuButton<String>(
              onSelected: (v) => v == 'save' ? _save() : _pageAction(v),
              itemBuilder: (_) => const [
                PopupMenuItem(
                    value: 'save',
                    child: ListTile(
                        leading: IconBlock(icon: Icons.download_rounded, color: Duo.green, size: 34),
                        title: Text('Save a copy'))),
                PopupMenuItem(
                    value: 'rotate',
                    child: ListTile(
                        leading: IconBlock(icon: Icons.rotate_right_rounded, color: Duo.blue, size: 34),
                        title: Text('Rotate this page'))),
                PopupMenuItem(
                    value: 'delete',
                    child: ListTile(
                        leading: IconBlock(icon: Icons.delete_rounded, color: Duo.red, size: 34),
                        title: Text('Delete this page'))),
              ],
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  PdfViewer.file(
                    _path,
                    key: _viewerKey,
                    controller: _controller,
                    params: PdfViewerParams(
                      backgroundColor: s.alt,
                      panEnabled: !_tool.capturesDrag && _placement == null,
                      textSelectionParams: const PdfTextSelectionParams(enabled: false),
                      onGeneralTap: _onTap,
                      pageOverlaysBuilder: _overlays,
                      onViewerReady: (doc, c) {
                        if (_firstReady) {
                          _firstReady = false;
                          if (_tool == Tool.sign) {
                            WidgetsBinding.instance.addPostFrameCallback((_) => _chooseSignature());
                          }
                        }
                        final m = _restore;
                        _restore = null;
                        if (m != null) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (c.isReady) c.value = m;
                          });
                        }
                      },
                    ),
                  ),
                  if (_busy)
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: LinearProgressIndicator(minHeight: 3),
                    ),
                ],
              ),
            ),
            _contextBar(theme),
            _toolBar(theme),
          ],
        ),
      ),
    );
  }

  Widget _contextBar(ThemeData theme) {
    final s = DuoSurface.of(context);
    Widget hint(String text) => Row(children: [
          Icon(_tool.icon, color: _tool.color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text,
                style: theme.textTheme.bodyMedium?.copyWith(color: s.text, fontWeight: FontWeight.w700)),
          ),
        ]);
    final Widget child = switch (_tool) {
      Tool.view => hint('Pinch to zoom. Pick a tool below to edit.'),
      Tool.editText => hint('Tap any blue box to change that line.'),
      Tool.addText => hint('Tap where the new text should go.'),
      Tool.highlight => hint('Drag over text to highlight it.'),
      Tool.whiteout => hint('Drag to cover an area with white.'),
      Tool.redact => hint('Drag over private details. They are deleted for good.'),
      Tool.sign => _placement == null
          ? Row(children: [
              Expanded(child: hint('Choose a signature to place.')),
              ChunkyButton(label: 'Choose', color: Duo.purple, height: 40, onPressed: _chooseSignature),
            ])
          : Row(children: [
              Expanded(child: hint('Drag to move, dot to resize')),
              IconButton(
                tooltip: 'Cancel',
                onPressed: () => setState(() => _placement = null),
                icon: Icon(Icons.close_rounded, color: s.muted),
              ),
              ChunkyButton(label: 'Place', height: 40, onPressed: _busy ? null : _placeSignature),
            ]),
      Tool.draw => Row(children: [
          for (final c in _inkColors)
            ColorDot(color: c, selected: _inkColor == c, onTap: () => setState(() => _inkColor = c), size: 34),
          const SizedBox(width: 2),
          for (final w in [1.2, 2.0, 4.0])
            GestureDetector(
              onTap: () => setState(() => _inkWidth = w),
              child: Container(
                width: 34,
                height: 34,
                margin: const EdgeInsets.only(right: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: _inkWidth == w ? Duo.blue.withValues(alpha: 0.15) : null,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _inkWidth == w ? Duo.blue : s.border, width: 2),
                ),
                child: Container(
                  width: 16,
                  height: w * 1.6,
                  decoration: BoxDecoration(color: s.text, borderRadius: BorderRadius.circular(4)),
                ),
              ),
            ),
          const Spacer(),
          if (_ink.isNotEmpty) ChunkyButton(label: 'Done', height: 40, onPressed: _busy ? null : _commitInk),
        ]),
    };
    return Container(
      decoration: BoxDecoration(
        color: s.surface,
        border: Border(top: BorderSide(color: s.border, width: 2)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
      child: SizedBox(height: 46, child: Align(alignment: Alignment.centerLeft, child: child)),
    );
  }

  Widget _toolBar(ThemeData theme) {
    final s = DuoSurface.of(context);
    return Container(
      color: s.surface,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 88,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            children: [for (final t in Tool.values) _toolTile(theme, s, t)],
          ),
        ),
      ),
    );
  }

  Widget _toolTile(ThemeData theme, DuoSurface s, Tool t) {
    final on = _tool == t;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _setTool(t),
      child: SizedBox(
        width: 74,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedSlide(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              offset: on ? const Offset(0, -0.08) : Offset.zero,
              child: AnimatedScale(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutBack,
                scale: on ? 1.08 : 1,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: on ? t.color : s.surface,
                    borderRadius: BorderRadius.circular(15),
                    border: on
                        ? Border(bottom: BorderSide(color: Duo.edgeOf(t.color), width: 4))
                        : Border(
                            top: BorderSide(color: s.border, width: 2),
                            left: BorderSide(color: s.border, width: 2),
                            right: BorderSide(color: s.border, width: 2),
                            bottom: BorderSide(color: s.border, width: 4),
                          ),
                  ),
                  child: Icon(t.icon, color: on ? Colors.white : t.color, size: 26),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Text(
              t.label,
              maxLines: 1,
              style: theme.textTheme.labelSmall?.copyWith(
                color: on ? Duo.edgeOf(t.color) : s.muted,
                fontWeight: FontWeight.w900,
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingPainter extends CustomPainter {
  _PendingPainter({
    required this.scale,
    required this.ink,
    required this.inkColor,
    required this.inkWidth,
    required this.rect,
    required this.rectColor,
  });
  final double scale;
  final List<List<Offset>> ink;
  final Color inkColor;
  final double inkWidth;
  final Rect? rect;
  final Color rectColor;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(scale);
    final p = Paint()
      ..color = inkColor
      ..strokeWidth = inkWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final s in ink) {
      if (s.isEmpty) continue;
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (final q in s.skip(1)) {
        path.lineTo(q.dx, q.dy);
      }
      if (s.length == 1) path.lineTo(s.first.dx + 0.01, s.first.dy);
      canvas.drawPath(path, p);
    }
    final r = rect;
    if (r != null) {
      canvas.drawRect(r, Paint()..color = rectColor);
      canvas.drawRect(
        r,
        Paint()
          ..color = Duo.blue
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1 / scale,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
