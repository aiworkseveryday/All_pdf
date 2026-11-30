import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_mlkit_document_scanner/google_mlkit_document_scanner.dart';
import 'package:pdfrx/pdfrx.dart';

import '../editor_screen.dart';
import '../store.dart';
import '../ui.dart';
import 'catalog.dart';
import 'common.dart';
import 'engine.dart';
import 'page_grid.dart';

/// Opens the screen for a tool.
Future<void> openTool(BuildContext context, ToolDef t) async {
  if (!t.ready) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${t.title} is coming in the next update.')));
    return;
  }
  final Widget screen = switch (t.id) {
    ToolId.merge => MergeScreen(tool: t),
    ToolId.split => SplitScreen(tool: t),
    ToolId.removePages => SelectPagesScreen(tool: t, extract: false),
    ToolId.extractPages => SelectPagesScreen(tool: t, extract: true),
    ToolId.organize => OrganizeScreen(tool: t, rotateOnly: false),
    ToolId.rotate => OrganizeScreen(tool: t, rotateOnly: true),
    ToolId.scan => ScanScreen(tool: t),
    ToolId.compress => CompressScreen(tool: t),
    ToolId.repair => RepairScreen(tool: t),
    ToolId.jpgToPdf => ImagesToPdfScreen(tool: t),
    ToolId.pdfToJpg => PdfToImagesScreen(tool: t),
    ToolId.pageNumbers => PageNumbersScreen(tool: t),
    ToolId.watermark => WatermarkScreen(tool: t),
    ToolId.crop => CropScreen(tool: t),
    ToolId.unlock => UnlockScreen(tool: t),
    ToolId.protect => ProtectScreen(tool: t),
    ToolId.compare => CompareScreen(tool: t),
    ToolId.edit => EditorLauncher(tool: t, initial: Tool.editText),
    ToolId.sign => EditorLauncher(tool: t, initial: Tool.sign),
    ToolId.redact => EditorLauncher(tool: t, initial: Tool.redact),
    _ => throw StateError('No screen for ${t.id}'),
  };
  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
}

// ============================================================================ shared single-PDF state

abstract class _PdfToolState<W extends StatefulWidget> extends State<W> {
  ToolDef get tool;
  PickedFile? file;
  int pages = 0;
  bool busy = false;

  /// Opens the picker right away, like a "select file" landing.
  bool get autoPick => true;

  @override
  void initState() {
    super.initState();
    if (autoPick) WidgetsBinding.instance.addPostFrameCallback((_) => pick());
  }

  Future<void> pick() async {
    final f = await pickPdf();
    if (f == null || !mounted) return;
    final r = await prepare(f);
    if (r == null || !mounted) return;
    final info = await PdfTools.info(r.path);
    setState(() {
      file = r;
      pages = info.pages;
    });
    onPicked();
  }

  Future<PickedFile?> prepare(PickedFile f) => readyPdf(context, f);

  void onPicked() {}

  void setBusy(bool b) {
    if (mounted) setState(() => busy = b);
  }

  Future<String> outPath(String suffix, [String ext = 'pdf']) async =>
      '${(await PdfTools.newOutDir()).path}/${file!.base} ($suffix).$ext';

  Widget pickPrompt() => PickPrompt(tool: tool, label: 'Choose PDF', onTap: pick);

  Widget fileCard() => FileCard(
        file: file!,
        color: tool.color,
        subtitle: '$pages page${pages == 1 ? '' : 's'} · ${fileSize(File(file!.path).lengthSync())}',
        trailing: TextButton(onPressed: busy ? null : pick, child: const Text('CHANGE')),
      );
}

// ============================================================================ merge

class MergeScreen extends StatefulWidget {
  const MergeScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<MergeScreen> createState() => _MergeScreenState();
}

class _MergeScreenState extends State<MergeScreen> {
  final _files = <PickedFile>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _add());
  }

  Future<void> _add() async {
    final picked = await pickPdfs();
    for (final f in picked) {
      if (!mounted) return;
      final r = await readyPdf(context, f);
      if (r != null) _files.add(r);
    }
    if (mounted) setState(() {});
  }

  void _move(int i, int d) => setState(() {
        final f = _files.removeAt(i);
        _files.insert(i + d, f);
      });

  Future<void> _run() async {
    final out = await runTool(context, (b) => setState(() => _busy = b), () async {
      final path = '${(await PdfTools.newOutDir()).path}/${_files.first.base} (merged).pdf';
      await PdfTools.merge([for (final f in _files) f.path], path);
      return path;
    });
    if (out != null && mounted) await showResult(context, tool: widget.tool, files: [out], headline: 'PDFs merged!');
  }

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return ToolScaffold(
      tool: widget.tool,
      busy: _busy,
      busyText: 'Merging…',
      action: _files.length < 2 ? null : 'Merge ${_files.length} PDFs',
      onAction: _run,
      children: [
        if (_files.isEmpty)
          PickPrompt(tool: widget.tool, label: 'Choose PDFs', hint: 'Pick two or more PDFs', onTap: _add)
        else ...[
          SectionLabel('Order · ${_files.length} files'),
          for (var i = 0; i < _files.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: FileCard(
                file: _files[i],
                color: widget.tool.color,
                onRemove: () => setState(() => _files.removeAt(i)),
                trailing: Column(mainAxisSize: MainAxisSize.min, children: [
                  InkWell(
                    onTap: i == 0 ? null : () => _move(i, -1),
                    child: Icon(Icons.keyboard_arrow_up_rounded, color: i == 0 ? s.border : s.text),
                  ),
                  InkWell(
                    onTap: i == _files.length - 1 ? null : () => _move(i, 1),
                    child: Icon(Icons.keyboard_arrow_down_rounded, color: i == _files.length - 1 ? s.border : s.text),
                  ),
                ]),
              ),
            ),
          const SizedBox(height: 6),
          ChunkyButton.secondary(label: 'Add more PDFs', icon: Icons.add_rounded, expand: true, onPressed: _add),
          if (_files.length < 2)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text('Add at least one more PDF to merge.', textAlign: TextAlign.center, style: TextStyle(color: s.muted)),
            ),
        ],
      ],
    );
  }
}

// ============================================================================ split

class SplitScreen extends StatefulWidget {
  const SplitScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<SplitScreen> createState() => _SplitScreenState();
}

class _SplitScreenState extends _PdfToolState<SplitScreen> {
  @override
  ToolDef get tool => widget.tool;
  String _mode = 'ranges';
  final _ranges = TextEditingController();
  int _every = 2;

  /// Parses "1-3, 5, 7-9" into groups of 0-based page indexes.
  List<List<int>>? _parse() {
    final groups = <List<int>>[];
    for (final part in _ranges.text.split(RegExp(r'[,;]'))) {
      final t = part.trim();
      if (t.isEmpty) continue;
      final m = RegExp(r'^(\d+)\s*(?:-\s*(\d+))?$').firstMatch(t);
      if (m == null) return null;
      final a = int.parse(m.group(1)!);
      final b = m.group(2) == null ? a : int.parse(m.group(2)!);
      if (a < 1 || b > pages || a > b) return null;
      groups.add([for (var i = a - 1; i < b; i++) i]);
    }
    return groups.isEmpty ? null : groups;
  }

  List<List<int>>? get _groups => switch (_mode) {
        'ranges' => _parse(),
        'every' => [
            for (var i = 0; i < pages; i += _every) [for (var j = i; j < math.min(i + _every, pages); j++) j],
          ],
        _ => [
            for (var i = 0; i < pages; i++) [i],
          ],
      };

  Future<void> _run() async {
    final groups = _groups;
    if (groups == null) return;
    final outs = await runTool(context, setBusy, () async {
      final dir = await PdfTools.newOutDir();
      return PdfTools.split(file!.path, dir.path, file!.base, groups);
    });
    if (outs != null && mounted) {
      await showResult(context, tool: tool, files: outs, headline: 'Split into ${outs.length} files!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    final groups = file == null ? null : _groups;
    return ToolScaffold(
      tool: tool,
      busy: busy,
      busyText: 'Splitting…',
      action: groups == null ? null : 'Split into ${groups.length} file${groups.length == 1 ? '' : 's'}',
      onAction: _run,
      children: file == null
          ? [pickPrompt()]
          : [
              fileCard(),
              const SectionLabel('How to split'),
              ChoicePills(
                value: _mode,
                color: tool.color,
                options: const {'ranges': 'Page ranges', 'every': 'Every N pages', 'all': 'Every page'},
                onChanged: (v) => setState(() => _mode = v),
              ),
              const SizedBox(height: 16),
              if (_mode == 'ranges') ...[
                TextField(
                  controller: _ranges,
                  keyboardType: TextInputType.text,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'e.g. 1-3, 4-6, 9',
                    errorText: _ranges.text.trim().isNotEmpty && _parse() == null ? 'Use pages 1 to $pages, like 1-3, 5' : null,
                  ),
                ),
                const SizedBox(height: 8),
                Text('Each range becomes its own PDF.', style: TextStyle(color: s.muted)),
              ],
              if (_mode == 'every')
                Row(children: [
                  Text('Pages per file: $_every', style: const TextStyle(fontWeight: FontWeight.w800)),
                  Expanded(
                    child: Slider(
                      value: _every.toDouble(),
                      min: 1,
                      max: math.max(2, pages).toDouble(),
                      divisions: math.max(1, pages - 1),
                      onChanged: (v) => setState(() => _every = v.round()),
                    ),
                  ),
                ]),
              if (_mode == 'all') Text('You\'ll get $pages separate one-page PDFs.', style: TextStyle(color: s.muted)),
            ],
    );
  }
}

// ============================================================================ remove / extract pages

class SelectPagesScreen extends StatefulWidget {
  const SelectPagesScreen({super.key, required this.tool, required this.extract});
  final ToolDef tool;
  final bool extract;
  @override
  State<SelectPagesScreen> createState() => _SelectPagesScreenState();
}

class _SelectPagesScreenState extends _PdfToolState<SelectPagesScreen> {
  @override
  ToolDef get tool => widget.tool;
  List<PageEntry> _entries = [];
  bool _separate = false;

  @override
  void onPicked() => _entries = [for (var i = 0; i < pages; i++) PageEntry(i)];

  int get _count => _entries.where((e) => e.selected).length;

  Future<void> _run() async {
    final chosen = [for (final e in _entries) if (e.selected) e.index];
    final outs = await runTool(context, setBusy, () async {
      if (!widget.extract) {
        final out = await outPath('pages removed');
        await PdfTools.organize(file!.path, out, [
          for (final e in _entries)
            if (!e.selected) (index: e.index, rotate: 0),
        ]);
        return [out];
      }
      final dir = await PdfTools.newOutDir();
      return PdfTools.split(file!.path, dir.path, file!.base, _separate ? [for (final i in chosen) [i]] : [chosen]);
    });
    if (outs != null && mounted) await showResult(context, tool: tool, files: outs);
  }

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    final n = _count;
    final invalid = n == 0 || (!widget.extract && n == pages);
    return ToolScaffold(
      tool: tool,
      busy: busy,
      scroll: false,
      action: file == null || invalid ? null : (widget.extract ? 'Extract $n page${n == 1 ? '' : 's'}' : 'Remove $n page${n == 1 ? '' : 's'}'),
      onAction: _run,
      children: file == null
          ? [Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: pickPrompt())]
          : [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: fileCard()),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      n == 0
                          ? 'Tap the pages to ${widget.extract ? 'extract' : 'remove'}'
                          : (!widget.extract && n == pages ? 'Keep at least one page' : '$n selected'),
                      style: TextStyle(fontWeight: FontWeight.w800, color: s.muted),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      final all = n < pages;
                      for (final e in _entries) {
                        e.selected = all;
                      }
                    }),
                    child: Text(n < pages ? 'ALL' : 'NONE'),
                  ),
                ]),
              ),
              if (widget.extract)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                  child: ChoicePills(
                    value: _separate,
                    color: tool.color,
                    options: const {false: 'One PDF', true: 'Separate files'},
                    onChanged: (v) => setState(() => _separate = v),
                  ),
                ),
              Expanded(
                child: PageGrid(
                  path: file!.path,
                  entries: _entries,
                  mode: GridMode.select,
                  color: tool.color,
                  onChanged: () => setState(() {}),
                ),
              ),
            ],
    );
  }
}

// ============================================================================ organize / rotate

class OrganizeScreen extends StatefulWidget {
  const OrganizeScreen({super.key, required this.tool, required this.rotateOnly});
  final ToolDef tool;
  final bool rotateOnly;
  @override
  State<OrganizeScreen> createState() => _OrganizeScreenState();
}

class _OrganizeScreenState extends _PdfToolState<OrganizeScreen> {
  @override
  ToolDef get tool => widget.tool;
  List<PageEntry> _entries = [];

  @override
  void onPicked() => _entries = [for (var i = 0; i < pages; i++) PageEntry(i)];

  bool get _changed {
    if (_entries.length != pages) return true;
    for (var i = 0; i < _entries.length; i++) {
      if (_entries[i].index != i || _entries[i].rotate != 0) return true;
    }
    return false;
  }

  void _rotateAll(int d) => setState(() {
        for (final e in _entries) {
          e.rotate = (e.rotate + d + 360) % 360;
        }
      });

  Future<void> _run() async {
    final out = await runTool(context, setBusy, () async {
      final path = await outPath(widget.rotateOnly ? 'rotated' : 'organized');
      await PdfTools.organize(file!.path, path, [for (final e in _entries) (index: e.index, rotate: e.rotate)]);
      return path;
    });
    if (out != null && mounted) await showResult(context, tool: tool, files: [out]);
  }

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return ToolScaffold(
      tool: tool,
      busy: busy,
      scroll: false,
      action: file == null || !_changed || _entries.isEmpty ? null : 'Save changes',
      onAction: _run,
      children: file == null
          ? [Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: pickPrompt())]
          : [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: fileCard()),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 10),
                child: widget.rotateOnly
                    ? Row(children: [
                        Expanded(
                          child: Text('Tap a page to turn it, or turn them all:',
                              style: TextStyle(fontWeight: FontWeight.w700, color: s.muted)),
                        ),
                        _roundBtn(Icons.rotate_left_rounded, () => _rotateAll(-90)),
                        const SizedBox(width: 8),
                        _roundBtn(Icons.rotate_right_rounded, () => _rotateAll(90)),
                      ])
                    : Text('Long-press and drag a page to move it. Use the buttons to rotate or delete.',
                        style: TextStyle(fontWeight: FontWeight.w700, color: s.muted)),
              ),
              Expanded(
                child: PageGrid(
                  path: file!.path,
                  entries: _entries,
                  mode: widget.rotateOnly ? GridMode.rotate : GridMode.organize,
                  color: tool.color,
                  onChanged: () => setState(() {}),
                ),
              ),
            ],
    );
  }

  Widget _roundBtn(IconData icon, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            color: tool.color,
            borderRadius: BorderRadius.circular(14),
            border: Border(bottom: BorderSide(color: Duo.edgeOf(tool.color), width: 4)),
          ),
          child: Icon(icon, color: Colors.white),
        ),
      );
}

// ============================================================================ scan

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  Future<void> _scan() async {
    final out = await runTool(context, (b) => setState(() => _busy = b), () async {
      final scanner = DocumentScanner(
        options: DocumentScannerOptions(
          documentFormats: {DocumentFormat.pdf},
          pageLimit: 100,
          mode: ScannerMode.full,
          isGalleryImport: true,
        ),
      );
      try {
        final r = await scanner.scanDocument();
        final src = r.pdf?.uri;
        if (src == null) return null;
        final d = DateTime.now();
        final name = 'Scan ${d.year}-${_two(d.month)}-${_two(d.day)} ${_two(d.hour)}.${_two(d.minute)}.pdf';
        final path = '${(await PdfTools.newOutDir()).path}/$name';
        await File(src).copy(path);
        return path;
      } finally {
        scanner.close();
      }
    });
    if (out != null && mounted) await showResult(context, tool: widget.tool, files: [out], headline: 'Scanned!');
  }

  String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      tool: widget.tool,
      busy: _busy,
      busyText: 'Opening the camera…',
      children: [
        PickPrompt(
          tool: widget.tool,
          label: 'Start scanning',
          hint: 'Point the camera at the paper. Edges are found and straightened for you.',
          onTap: _scan,
        ),
      ],
    );
  }
}

// ============================================================================ compress

class CompressScreen extends StatefulWidget {
  const CompressScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<CompressScreen> createState() => _CompressScreenState();
}

class _CompressScreenState extends _PdfToolState<CompressScreen> {
  @override
  ToolDef get tool => widget.tool;
  int _level = 1;

  Future<void> _run() async {
    final r = await runTool(context, setBusy, () async {
      final path = await outPath('compressed');
      final sizes = await PdfTools.compress(file!.path, path, _level);
      return (path, sizes);
    });
    if (r == null || !mounted) return;
    final (path, sizes) = r;
    final saved = sizes.before == 0 ? 0 : ((1 - sizes.after / sizes.before) * 100).round();
    await showResult(
      context,
      tool: tool,
      files: [path],
      headline: saved > 0 ? '$saved% smaller!' : 'Already as small as it gets',
      detail: '${fileSize(sizes.before)} → ${fileSize(sizes.after)}',
    );
  }

  Widget _levelCard(int level, String title, String text) {
    final s = DuoSurface.of(context);
    final on = _level == level;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GestureDetector(
        onTap: () => setState(() => _level = level),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: on ? tool.color.withValues(alpha: 0.12) : s.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border(
              top: BorderSide(color: on ? tool.color : s.border, width: 2),
              left: BorderSide(color: on ? tool.color : s.border, width: 2),
              right: BorderSide(color: on ? tool.color : s.border, width: 2),
              bottom: BorderSide(color: on ? tool.color : s.border, width: 4),
            ),
          ),
          child: Row(children: [
            Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                color: on ? tool.color : s.border),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                Text(text, style: TextStyle(color: s.muted, fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      tool: tool,
      busy: busy,
      busyText: 'Compressing…',
      action: file == null ? null : 'Compress PDF',
      onAction: _run,
      children: file == null
          ? [pickPrompt()]
          : [
              fileCard(),
              const SectionLabel('Compression level'),
              _levelCard(2, 'Extreme', 'Smallest file. Pictures get softer.'),
              _levelCard(1, 'Recommended', 'Much smaller, still looks good.'),
              _levelCard(0, 'Light', 'A little smaller, best quality.'),
            ],
    );
  }
}

// ============================================================================ repair

class RepairScreen extends StatefulWidget {
  const RepairScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<RepairScreen> createState() => _RepairScreenState();
}

class _RepairScreenState extends _PdfToolState<RepairScreen> {
  @override
  ToolDef get tool => widget.tool;

  // A damaged file may not even report its page count, so skip the checks.
  @override
  Future<void> pick() async {
    final f = await pickPdf();
    if (f == null || !mounted) return;
    setState(() => file = f);
  }

  Future<void> _run() async {
    final out = await runTool(context, setBusy, () async {
      final path = await outPath('repaired');
      await PdfTools.repair(file!.path, path);
      return path;
    });
    if (out != null && mounted) await showResult(context, tool: tool, files: [out], headline: 'Repaired!');
  }

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      tool: tool,
      busy: busy,
      busyText: 'Repairing…',
      action: file == null ? null : 'Repair PDF',
      onAction: _run,
      children: file == null
          ? [pickPrompt()]
          : [FileCard(file: file!, color: tool.color, trailing: TextButton(onPressed: pick, child: const Text('CHANGE')))],
    );
  }
}

// ============================================================================ images -> PDF

class ImagesToPdfScreen extends StatefulWidget {
  const ImagesToPdfScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<ImagesToPdfScreen> createState() => _ImagesToPdfScreenState();
}

class _ImagesToPdfScreenState extends State<ImagesToPdfScreen> {
  final _images = <PickedFile>[];
  bool _busy = false;
  String _size = 'a4';
  String _orientation = 'auto';
  double _margin = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _add());
  }

  Future<void> _add() async {
    final p = await pickImages();
    if (mounted) setState(() => _images.addAll(p));
  }

  Future<void> _run() async {
    final out = await runTool(context, (b) => setState(() => _busy = b), () async {
      final path = '${(await PdfTools.newOutDir()).path}/${_images.first.base}.pdf';
      await PdfTools.imagesToPdf([for (final i in _images) i.path], path,
          size: _size, orientation: _orientation, margin: _margin);
      return path;
    });
    if (out != null && mounted) await showResult(context, tool: widget.tool, files: [out]);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tool;
    final s = DuoSurface.of(context);
    return ToolScaffold(
      tool: t,
      busy: _busy,
      busyText: 'Making your PDF…',
      action: _images.isEmpty ? null : 'Convert ${_images.length} picture${_images.length == 1 ? '' : 's'}',
      onAction: _run,
      children: _images.isEmpty
          ? [PickPrompt(tool: t, label: 'Choose pictures', hint: 'JPG, PNG and other pictures', onTap: _add)]
          : [
              SectionLabel('Pictures · in this order'),
              SizedBox(
                height: 150,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _images.length + 1,
                  separatorBuilder: (_, i) => const SizedBox(width: 10),
                  itemBuilder: (_, i) {
                    if (i == _images.length) {
                      return GestureDetector(
                        onTap: _add,
                        child: Container(
                          width: 100,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: s.border, width: 2),
                          ),
                          child: Icon(Icons.add_rounded, size: 40, color: t.color),
                        ),
                      );
                    }
                    return Container(
                      width: 100,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: s.border, width: 2),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(children: [
                        Positioned.fill(child: Image.file(File(_images[i].path), fit: BoxFit.cover, cacheWidth: 240)),
                        Positioned(
                          right: 4,
                          top: 4,
                          child: _chip(Icons.close_rounded, Duo.red, () => setState(() => _images.removeAt(i))),
                        ),
                        Positioned(
                          left: 4,
                          bottom: 4,
                          child: Row(children: [
                            if (i > 0)
                              _chip(Icons.chevron_left_rounded, t.color, () => setState(() {
                                    _images.insert(i - 1, _images.removeAt(i));
                                  })),
                            const SizedBox(width: 4),
                            if (i < _images.length - 1)
                              _chip(Icons.chevron_right_rounded, t.color, () => setState(() {
                                    _images.insert(i + 1, _images.removeAt(i));
                                  })),
                          ]),
                        ),
                      ]),
                    );
                  },
                ),
              ),
              const SectionLabel('Page size'),
              ChoicePills(
                value: _size,
                color: Duo.blue,
                options: const {'a4': 'A4', 'letter': 'US Letter', 'fit': 'Same as picture'},
                onChanged: (v) => setState(() => _size = v),
              ),
              if (_size != 'fit') ...[
                const SectionLabel('Orientation'),
                ChoicePills(
                  value: _orientation,
                  color: Duo.blue,
                  options: const {'auto': 'Automatic', 'portrait': 'Portrait', 'landscape': 'Landscape'},
                  onChanged: (v) => setState(() => _orientation = v),
                ),
              ],
              const SectionLabel('Margin'),
              ChoicePills(
                value: _margin,
                color: Duo.blue,
                options: {0.0: 'None', 20.0: 'Small', 40.0: 'Big'},
                onChanged: (v) => setState(() => _margin = v),
              ),
            ],
    );
  }

  Widget _chip(IconData icon, Color c, VoidCallback onTap) => GestureDetector(
        onTap: onTap,
        child: Container(
          width: 26,
          height: 26,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
          child: Icon(icon, size: 16, color: Colors.white),
        ),
      );
}

// ============================================================================ PDF -> images

class PdfToImagesScreen extends StatefulWidget {
  const PdfToImagesScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<PdfToImagesScreen> createState() => _PdfToImagesScreenState();
}

class _PdfToImagesScreenState extends _PdfToolState<PdfToImagesScreen> {
  @override
  ToolDef get tool => widget.tool;
  bool _extract = false;
  int _dpi = 150;
  bool _png = false;

  Future<void> _run() async {
    final outs = await runTool(context, setBusy, () async {
      final dir = await PdfTools.newOutDir();
      return _extract
          ? PdfTools.extractImages(file!.path, dir.path, file!.base)
          : PdfTools.pdfToImages(file!.path, dir.path, file!.base, dpi: _dpi, png: _png);
    });
    if (outs != null && mounted) {
      await showResult(context, tool: tool, files: outs, headline: '${outs.length} picture${outs.length == 1 ? '' : 's'} ready!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return ToolScaffold(
      tool: tool,
      busy: busy,
      busyText: 'Converting…',
      action: file == null ? null : 'Convert to pictures',
      onAction: _run,
      children: file == null
          ? [pickPrompt()]
          : [
              fileCard(),
              const SectionLabel('What do you want?'),
              ChoicePills(
                value: _extract,
                color: tool.color,
                options: const {false: 'Each page as a picture', true: 'Pictures inside the PDF'},
                onChanged: (v) => setState(() => _extract = v),
              ),
              if (!_extract) ...[
                const SectionLabel('Quality'),
                ChoicePills(
                  value: _dpi,
                  color: Duo.blue,
                  options: const {100: 'Normal', 150: 'High', 300: 'Very high'},
                  onChanged: (v) => setState(() => _dpi = v),
                ),
                const SectionLabel('Format'),
                ChoicePills(
                  value: _png,
                  color: Duo.blue,
                  options: const {false: 'JPG (smaller)', true: 'PNG (sharpest)'},
                  onChanged: (v) => setState(() => _png = v),
                ),
              ] else
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text('Photos and pictures are saved at their original quality.', style: TextStyle(color: s.muted)),
                ),
            ],
    );
  }
}

// ============================================================================ page numbers

class PageNumbersScreen extends StatefulWidget {
  const PageNumbersScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<PageNumbersScreen> createState() => _PageNumbersScreenState();
}

class _PageNumbersScreenState extends _PdfToolState<PageNumbersScreen> {
  @override
  ToolDef get tool => widget.tool;
  int _position = 4;
  String _format = 'n';
  int _start = 1;
  double _size = 11;
  bool _skipFirst = false;
  Color _color = Colors.black;

  Future<void> _run() async {
    final out = await runTool(context, setBusy, () async {
      final path = await outPath('numbered');
      await PdfTools.pageNumbers(file!.path, path,
          position: _position,
          start: _start,
          format: _format,
          size: _size,
          margin: 24,
          color: _color,
          skipFirst: _skipFirst);
      return path;
    });
    if (out != null && mounted) await showResult(context, tool: tool, files: [out]);
  }

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return ToolScaffold(
      tool: tool,
      busy: busy,
      action: file == null ? null : 'Add page numbers',
      onAction: _run,
      children: file == null
          ? [pickPrompt()]
          : [
              fileCard(),
              const SectionLabel('Position'),
              Center(
                child: Container(
                  width: 170,
                  height: 220,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: s.border, width: 2),
                  ),
                  child: Column(children: [
                    _posRow(0),
                    const Spacer(),
                    for (var i = 0; i < 6; i++)
                      Container(
                        height: 6,
                        margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 10),
                        decoration: BoxDecoration(color: const Color(0xFFE5E5E5), borderRadius: BorderRadius.circular(3)),
                      ),
                    const Spacer(),
                    _posRow(3),
                  ]),
                ),
              ),
              const SectionLabel('Style'),
              ChoicePills(
                value: _format,
                color: tool.color,
                options: const {'n': '1', 'page n': 'Page 1', 'n of N': '1 of 9', 'page n of N': 'Page 1 of 9'},
                onChanged: (v) => setState(() => _format = v),
              ),
              const SectionLabel('Options'),
              Row(children: [
                Text('Start at', style: const TextStyle(fontWeight: FontWeight.w800)),
                const Spacer(),
                IconButton(
                  onPressed: _start > 0 ? () => setState(() => _start--) : null,
                  icon: const Icon(Icons.remove_circle_rounded),
                  color: tool.color,
                ),
                Text('$_start', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
                IconButton(onPressed: () => setState(() => _start++), icon: const Icon(Icons.add_circle_rounded), color: tool.color),
              ]),
              Row(children: [
                Text('Size ${_size.round()}', style: const TextStyle(fontWeight: FontWeight.w800)),
                Expanded(
                  child: Slider(value: _size, min: 7, max: 24, divisions: 17, onChanged: (v) => setState(() => _size = v)),
                ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _skipFirst,
                onChanged: (v) => setState(() => _skipFirst = v),
                title: const Text('Skip the first page (cover)', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              Row(children: [
                for (final c in const [Colors.black, Color(0xFF777777), Color(0xFF0B1F6B), Duo.red])
                  ColorDot(color: c, selected: _color == c, onTap: () => setState(() => _color = c)),
              ]),
            ],
    );
  }

  Widget _posRow(int base) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = base; i < base + 3; i++)
            GestureDetector(
              onTap: () => setState(() => _position = i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 120),
                width: 36,
                height: 30,
                decoration: BoxDecoration(
                  color: _position == i ? tool.color : const Color(0xFFF2F2F2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border(bottom: BorderSide(color: _position == i ? Duo.edgeOf(tool.color) : const Color(0xFFDDDDDD), width: 3)),
                ),
                alignment: Alignment.center,
                child: Text('1',
                    style: TextStyle(
                        fontWeight: FontWeight.w900, color: _position == i ? Colors.white : const Color(0xFF999999))),
              ),
            ),
        ],
      );
}

// ============================================================================ watermark

class WatermarkScreen extends StatefulWidget {
  const WatermarkScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<WatermarkScreen> createState() => _WatermarkScreenState();
}

class _WatermarkScreenState extends _PdfToolState<WatermarkScreen> {
  @override
  ToolDef get tool => widget.tool;
  bool _useImage = false;
  final _text = TextEditingController(text: 'CONFIDENTIAL');
  PickedFile? _image;
  double _size = 48;
  double _opacity = 0.3;
  double _rotation = 45;
  String _mode = 'center';
  bool _under = false;
  Color _color = Duo.red;

  bool get _ready => _useImage ? _image != null : _text.text.trim().isNotEmpty;

  Future<void> _run() async {
    final out = await runTool(context, setBusy, () async {
      final path = await outPath('watermarked');
      await PdfTools.watermark(file!.path, path,
          text: _useImage ? null : _text.text.trim(),
          image: _useImage ? _image!.path : null,
          size: _useImage ? _size / 2 : _size,
          color: _color,
          opacity: _opacity,
          rotation: _rotation,
          mode: _mode,
          under: _under);
      return path;
    });
    if (out != null && mounted) await showResult(context, tool: tool, files: [out]);
  }

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      tool: tool,
      busy: busy,
      action: file == null || !_ready ? null : 'Add watermark',
      onAction: _run,
      children: file == null
          ? [pickPrompt()]
          : [
              fileCard(),
              const SectionLabel('Watermark'),
              ChoicePills(
                value: _useImage,
                color: tool.color,
                options: const {false: 'Text', true: 'Picture'},
                onChanged: (v) => setState(() => _useImage = v),
              ),
              const SizedBox(height: 12),
              if (!_useImage) ...[
                TextField(controller: _text, onChanged: (_) => setState(() {}), decoration: const InputDecoration(hintText: 'Watermark text')),
                const SizedBox(height: 10),
                Row(children: [
                  for (final c in const [Duo.red, Colors.black, Color(0xFF777777), Duo.blue])
                    ColorDot(color: c, selected: _color == c, onTap: () => setState(() => _color = c)),
                ]),
              ] else
                Row(children: [
                  if (_image != null)
                    Container(
                      width: 64,
                      height: 64,
                      margin: const EdgeInsets.only(right: 12),
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: DuoSurface.of(context).border, width: 2)),
                      clipBehavior: Clip.antiAlias,
                      child: Image.file(File(_image!.path), fit: BoxFit.contain),
                    ),
                  ChunkyButton.secondary(
                    label: _image == null ? 'Choose picture' : 'Change',
                    icon: Icons.image_rounded,
                    onPressed: () async {
                      final p = await pickImage();
                      if (p != null) setState(() => _image = p);
                    },
                  ),
                ]),
              const SectionLabel('Look'),
              Row(children: [
                SizedBox(width: 90, child: Text(_useImage ? 'Width' : 'Size', style: const TextStyle(fontWeight: FontWeight.w800))),
                Expanded(child: Slider(value: _size, min: 12, max: 120, onChanged: (v) => setState(() => _size = v))),
              ]),
              Row(children: [
                const SizedBox(width: 90, child: Text('See-through', style: TextStyle(fontWeight: FontWeight.w800))),
                Expanded(child: Slider(value: 1 - _opacity, min: 0, max: 0.9, onChanged: (v) => setState(() => _opacity = 1 - v))),
              ]),
              const SectionLabel('Angle'),
              ChoicePills(
                value: _rotation,
                color: Duo.blue,
                options: {0.0: 'Flat', 45.0: 'Diagonal', 90.0: 'Upright'},
                onChanged: (v) => setState(() => _rotation = v),
              ),
              const SectionLabel('Placement'),
              ChoicePills(
                value: _mode,
                color: Duo.blue,
                options: const {'center': 'Once, centred', 'tile': 'Repeat all over'},
                onChanged: (v) => setState(() => _mode = v),
              ),
              const SizedBox(height: 8),
              ChoicePills(
                value: _under,
                color: Duo.blue,
                options: const {false: 'On top of content', true: 'Behind content'},
                onChanged: (v) => setState(() => _under = v),
              ),
            ],
    );
  }
}

// ============================================================================ crop

class CropScreen extends StatefulWidget {
  const CropScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<CropScreen> createState() => _CropScreenState();
}

class _CropScreenState extends _PdfToolState<CropScreen> {
  @override
  ToolDef get tool => widget.tool;
  Rect _r = const Rect.fromLTRB(0.06, 0.06, 0.94, 0.94);
  int _page = 0;
  bool _all = true;

  Future<void> _run() async {
    final out = await runTool(context, setBusy, () async {
      final path = await outPath('cropped');
      await PdfTools.crop(file!.path, path, _r, _all ? -1 : _page);
      return path;
    });
    if (out != null && mounted) await showResult(context, tool: tool, files: [out]);
  }

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return ToolScaffold(
      tool: tool,
      busy: busy,
      scroll: false,
      action: file == null ? null : 'Crop ${_all ? 'all pages' : 'page ${_page + 1}'}',
      onAction: _run,
      children: file == null
          ? [Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: pickPrompt())]
          : [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(children: [
                  Expanded(
                    child: ChoicePills(
                      value: _all,
                      color: tool.color,
                      options: const {true: 'All pages', false: 'This page'},
                      onChanged: (v) => setState(() => _all = v),
                    ),
                  ),
                  IconButton(
                    onPressed: _page > 0 ? () => setState(() => _page--) : null,
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Text('${_page + 1}/$pages', style: TextStyle(fontWeight: FontWeight.w900, color: s.muted)),
                  IconButton(
                    onPressed: _page < pages - 1 ? () => setState(() => _page++) : null,
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text('Drag the corners to choose what to keep.', style: TextStyle(color: s.muted, fontWeight: FontWeight.w700)),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 4, 24, 20),
                  child: PdfDocumentViewBuilder.file(
                    file!.path,
                    builder: (context, doc) {
                      if (doc == null) return const Center(child: CircularProgressIndicator());
                      final page = doc.pages[_page];
                      return Center(
                        child: AspectRatio(
                          aspectRatio: page.width / page.height,
                          child: LayoutBuilder(builder: (context, box) {
                            final w = box.maxWidth, h = box.maxHeight;
                            final rect = Rect.fromLTRB(_r.left * w, _r.top * h, _r.right * w, _r.bottom * h);
                            void drag(DragUpdateDetails d, bool left, bool top) => setState(() {
                                  final dx = d.delta.dx / w, dy = d.delta.dy / h;
                                  var l = _r.left, t = _r.top, r = _r.right, b = _r.bottom;
                                  if (left) {
                                    l = (l + dx).clamp(0.0, r - 0.1);
                                  } else {
                                    r = (r + dx).clamp(l + 0.1, 1.0);
                                  }
                                  if (top) {
                                    t = (t + dy).clamp(0.0, b - 0.1);
                                  } else {
                                    b = (b + dy).clamp(t + 0.1, 1.0);
                                  }
                                  _r = Rect.fromLTRB(l, t, r, b);
                                });
                            return Stack(clipBehavior: Clip.none, children: [
                              Positioned.fill(
                                child: PdfPageView(
                                  key: ValueKey(_page),
                                  document: doc,
                                  pageNumber: _page + 1,
                                  decoration: BoxDecoration(color: Colors.white, border: Border.all(color: s.border, width: 2)),
                                ),
                              ),
                              Positioned.fill(child: CustomPaint(painter: _ShadePainter(rect))),
                              Positioned.fromRect(
                                rect: rect,
                                child: IgnorePointer(
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(border: Border.all(color: tool.color, width: 3)),
                                  ),
                                ),
                              ),
                              for (final (left, top) in const [(true, true), (false, true), (true, false), (false, false)])
                                Positioned(
                                  left: (left ? rect.left : rect.right) - 18,
                                  top: (top ? rect.top : rect.bottom) - 18,
                                  child: GestureDetector(
                                    onPanUpdate: (d) => drag(d, left, top),
                                    child: Container(
                                      width: 36,
                                      height: 36,
                                      alignment: Alignment.center,
                                      child: Container(
                                        width: 22,
                                        height: 22,
                                        decoration: BoxDecoration(
                                          color: tool.color,
                                          shape: BoxShape.circle,
                                          border: Border.all(color: Colors.white, width: 3),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ]);
                          }),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
    );
  }
}

class _ShadePainter extends CustomPainter {
  _ShadePainter(this.keep);
  final Rect keep;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(keep);
    canvas.drawPath(p, Paint()..color = const Color(0x88000000));
  }

  @override
  bool shouldRepaint(_ShadePainter old) => old.keep != keep;
}

// ============================================================================ unlock / protect

class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends _PdfToolState<UnlockScreen> {
  @override
  ToolDef get tool => widget.tool;
  bool _locked = false;
  final _pw = TextEditingController();

  @override
  Future<void> pick() async {
    final f = await pickPdf();
    if (f == null || !mounted) return;
    final info = await PdfTools.info(f.path);
    setState(() {
      file = f;
      pages = info.pages;
      _locked = info.locked;
    });
  }

  Future<void> _run() async {
    final out = await runTool(context, setBusy, () async {
      final path = await outPath('unlocked');
      await PdfTools.unlock(file!.path, path, _pw.text);
      return path;
    });
    if (out != null && mounted) await showResult(context, tool: tool, files: [out], headline: 'Unlocked!');
  }

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return ToolScaffold(
      tool: tool,
      busy: busy,
      action: file == null ? null : 'Unlock PDF',
      onAction: _run,
      children: file == null
          ? [pickPrompt()]
          : [
              FileCard(
                file: file!,
                color: tool.color,
                subtitle: _locked ? 'Needs a password to open' : 'Has no open password',
                trailing: TextButton(onPressed: pick, child: const Text('CHANGE')),
              ),
              const SizedBox(height: 16),
              if (_locked)
                TextField(controller: _pw, obscureText: true, decoration: const InputDecoration(hintText: 'Password'))
              else
                Text('This PDF opens without a password. Unlocking removes any printing or copying limits it has.',
                    style: TextStyle(color: s.muted, fontWeight: FontWeight.w600)),
            ],
    );
  }
}

class ProtectScreen extends StatefulWidget {
  const ProtectScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<ProtectScreen> createState() => _ProtectScreenState();
}

class _ProtectScreenState extends _PdfToolState<ProtectScreen> {
  @override
  ToolDef get tool => widget.tool;
  final _pw = TextEditingController();
  final _pw2 = TextEditingController();
  bool _show = false;
  bool _print = true, _copy = true, _edit = false;

  String? get _error {
    if (_pw.text.isEmpty) return null;
    if (_pw.text.length < 4) return 'Use at least 4 characters';
    if (_pw2.text.isNotEmpty && _pw2.text != _pw.text) return 'Passwords don\'t match';
    return null;
  }

  bool get _ok => _pw.text.length >= 4 && _pw.text == _pw2.text;

  Future<void> _run() async {
    final out = await runTool(context, setBusy, () async {
      final path = await outPath('protected');
      await PdfTools.protect(file!.path, path, _pw.text, allowPrint: _print, allowCopy: _copy, allowEdit: _edit);
      return path;
    });
    if (out != null && mounted) {
      await showResult(context, tool: tool, files: [out], headline: 'Protected!', detail: 'Keep your password safe. It can\'t be recovered.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ToolScaffold(
      tool: tool,
      busy: busy,
      action: file == null || !_ok ? null : 'Protect PDF',
      onAction: _run,
      children: file == null
          ? [pickPrompt()]
          : [
              fileCard(),
              const SectionLabel('Password'),
              TextField(
                controller: _pw,
                obscureText: !_show,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Password',
                  suffixIcon: IconButton(
                    onPressed: () => setState(() => _show = !_show),
                    icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _pw2,
                obscureText: !_show,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(hintText: 'Type it again', errorText: _error),
              ),
              const SectionLabel('People with the password can'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _print,
                onChanged: (v) => setState(() => _print = v),
                title: const Text('Print', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _copy,
                onChanged: (v) => setState(() => _copy = v),
                title: const Text('Copy text', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _edit,
                onChanged: (v) => setState(() => _edit = v),
                title: const Text('Edit and fill forms', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
    );
  }
}

// ============================================================================ compare

class CompareScreen extends StatefulWidget {
  const CompareScreen({super.key, required this.tool});
  final ToolDef tool;
  @override
  State<CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<CompareScreen> {
  PickedFile? _a, _b;
  bool _busy = false;
  List<_PageDiff>? _result;

  Future<void> _pick(bool first) async {
    final f = await pickPdf();
    if (f == null || !mounted) return;
    final r = await readyPdf(context, f);
    if (r == null) return;
    setState(() {
      if (first) {
        _a = r;
      } else {
        _b = r;
      }
      _result = null;
    });
  }

  Future<void> _run() async {
    final r = await runTool(context, (b) => setState(() => _busy = b), () async {
      final ta = await PdfTools.pageTexts(_a!.path);
      final tb = await PdfTools.pageTexts(_b!.path);
      return [
        for (var i = 0; i < math.max(ta.length, tb.length); i++)
          _PageDiff(i, _diffWords(i < ta.length ? ta[i] : '', i < tb.length ? tb[i] : '')),
      ];
    });
    if (r != null && mounted) setState(() => _result = r);
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tool;
    final s = DuoSurface.of(context);
    final changed = _result?.where((p) => p.changed).toList();
    return ToolScaffold(
      tool: t,
      busy: _busy,
      busyText: 'Comparing…',
      action: _a == null || _b == null || _result != null ? null : 'Compare',
      onAction: _run,
      children: [
        _slot('Original', _a, () => _pick(true)),
        const SizedBox(height: 10),
        _slot('New version', _b, () => _pick(false)),
        if (changed != null) ...[
          const SizedBox(height: 18),
          if (changed.isEmpty)
            ChunkyCard(
              child: Row(children: [
                const IconBlock(icon: Icons.check_rounded, color: Duo.green, size: 40),
                const SizedBox(width: 12),
                const Expanded(child: Text('The text is identical.', style: TextStyle(fontWeight: FontWeight.w800))),
              ]),
            )
          else ...[
            Row(children: [
              _legend(Duo.red, 'Removed'),
              const SizedBox(width: 16),
              _legend(Duo.green, 'Added'),
              const Spacer(),
              Text('${changed.length} page${changed.length == 1 ? '' : 's'} changed',
                  style: TextStyle(color: s.muted, fontWeight: FontWeight.w800)),
            ]),
            const SizedBox(height: 10),
            for (final p in changed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ChunkyCard(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Page ${p.page + 1}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                    const SizedBox(height: 6),
                    Text.rich(TextSpan(children: _spans(p, s))),
                  ]),
                ),
              ),
          ],
        ],
      ],
    );
  }

  Widget _legend(Color c, String t) => Row(children: [
        Container(width: 14, height: 14, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4))),
        const SizedBox(width: 6),
        Text(t, style: const TextStyle(fontWeight: FontWeight.w800)),
      ]);

  /// Shows changes with a few words of context around them.
  List<InlineSpan> _spans(_PageDiff p, DuoSurface s) {
    final out = <InlineSpan>[];
    final ops = p.ops;
    var lastShown = -1;
    for (var i = 0; i < ops.length; i++) {
      final op = ops[i];
      if (op.kind == 0) {
        final near = [for (var k = math.max(0, i - 4); k < math.min(ops.length, i + 5); k++) ops[k].kind != 0].any((x) => x);
        if (!near) continue;
        if (lastShown >= 0 && lastShown < i - 1) out.add(TextSpan(text: ' … ', style: TextStyle(color: s.muted)));
        out.add(TextSpan(text: '${op.word} ', style: TextStyle(color: s.muted)));
      } else {
        if (lastShown >= 0 && lastShown < i - 1) out.add(TextSpan(text: ' … ', style: TextStyle(color: s.muted)));
        final add = op.kind > 0;
        out.add(TextSpan(
          text: '${op.word} ',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: add ? const Color(0xFF3FA600) : Duo.redEdge,
            backgroundColor: (add ? Duo.green : Duo.red).withValues(alpha: 0.15),
            decoration: add ? null : TextDecoration.lineThrough,
          ),
        ));
      }
      lastShown = i;
    }
    return out;
  }

  Widget _slot(String label, PickedFile? f, VoidCallback onTap) {
    final s = DuoSurface.of(context);
    return ChunkyCard(
      onTap: onTap,
      child: Row(children: [
        IconBlock(icon: f == null ? Icons.add_rounded : Icons.picture_as_pdf_rounded, color: widget.tool.color, size: 42),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label.toUpperCase(), style: TextStyle(color: s.muted, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1)),
            Text(f?.name ?? 'Choose PDF', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
        ),
      ]),
    );
  }
}

class _Op {
  const _Op(this.kind, this.word);
  final int kind; // -1 removed, 0 same, 1 added
  final String word;
}

class _PageDiff {
  _PageDiff(this.page, this.ops);
  final int page;
  final List<_Op> ops;
  bool get changed => ops.any((o) => o.kind != 0);
}

/// Word-level diff (longest common subsequence).
List<_Op> _diffWords(String a, String b) {
  final x = a.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final y = b.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  // Trim the shared start and end so the table stays small.
  var pre = 0;
  while (pre < x.length && pre < y.length && x[pre] == y[pre]) {
    pre++;
  }
  var suf = 0;
  while (suf < x.length - pre && suf < y.length - pre && x[x.length - 1 - suf] == y[y.length - 1 - suf]) {
    suf++;
  }
  final xs = x.sublist(pre, x.length - suf), ys = y.sublist(pre, y.length - suf);
  final mid = <_Op>[];
  if (xs.length * ys.length > 4000000) {
    mid.addAll([for (final w in xs) _Op(-1, w), for (final w in ys) _Op(1, w)]);
  } else {
    final n = xs.length, m = ys.length;
    final t = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        t[i][j] = xs[i] == ys[j] ? t[i + 1][j + 1] + 1 : math.max(t[i + 1][j], t[i][j + 1]);
      }
    }
    var i = 0, j = 0;
    while (i < n && j < m) {
      if (xs[i] == ys[j]) {
        mid.add(_Op(0, xs[i]));
        i++;
        j++;
      } else if (t[i + 1][j] >= t[i][j + 1]) {
        mid.add(_Op(-1, xs[i++]));
      } else {
        mid.add(_Op(1, ys[j++]));
      }
    }
    while (i < n) {
      mid.add(_Op(-1, xs[i++]));
    }
    while (j < m) {
      mid.add(_Op(1, ys[j++]));
    }
  }
  return [
    for (final w in x.sublist(0, pre)) _Op(0, w),
    ...mid,
    for (final w in x.sublist(x.length - suf)) _Op(0, w),
  ];
}

// ============================================================================ editor-based tools

/// Edit / Sign / Redact: pick a PDF, then open it in the editor with that tool ready.
class EditorLauncher extends StatefulWidget {
  const EditorLauncher({super.key, required this.tool, required this.initial});
  final ToolDef tool;
  final Tool initial;
  @override
  State<EditorLauncher> createState() => _EditorLauncherState();
}

class _EditorLauncherState extends _PdfToolState<EditorLauncher> {
  @override
  ToolDef get tool => widget.tool;

  @override
  void onPicked() async {
    final entry = await DocStore.import(file!.name, await File(file!.path).readAsBytes());
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => EditorScreen(entry: entry, initialTool: widget.initial)),
    );
  }

  @override
  Widget build(BuildContext context) => ToolScaffold(tool: tool, busy: busy, children: [pickPrompt()]);
}
