import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../editor_screen.dart';
import '../store.dart';
import '../ui.dart';
import 'catalog.dart';
import 'engine.dart';

/// A file the user picked, copied into app storage so the engine can read it.
class PickedFile {
  PickedFile(this.name, this.path);
  final String name;
  final String path;
  String get base => PdfTools.baseName(name);
}

Future<Directory> _inbox() async {
  final d = Directory('${(await getTemporaryDirectory()).path}/picked');
  return d..createSync(recursive: true);
}

Future<List<PickedFile>> _copyIn(List<PlatformFile> files) async {
  final dir = await _inbox();
  final out = <PickedFile>[];
  for (final f in files) {
    final dest = '${dir.path}/${DateTime.now().microsecondsSinceEpoch}_${f.name}';
    await File(dest).writeAsBytes(await f.readAsBytes());
    out.add(PickedFile(f.name, dest));
  }
  return out;
}

Future<PickedFile?> pickPdf() async {
  final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
  if (f == null) return null;
  return (await _copyIn([f])).first;
}

Future<List<PickedFile>> pickPdfs() async {
  final f = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
  return _copyIn(f);
}

Future<List<PickedFile>> pickImages() async {
  final f = await FilePicker.pickFiles(type: FileType.image);
  return _copyIn(f);
}

Future<PickedFile?> pickImage() async {
  final f = await FilePicker.pickFile(type: FileType.image);
  if (f == null) return null;
  return (await _copyIn([f])).first;
}

String fileSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
}

String friendlyError(Object e) {
  if (e is PlatformException) {
    final m = e.message ?? '';
    if (m.contains('password-protected')) return m;
    if (m.contains('Wrong password')) return 'That password is wrong. Try again.';
    return m.isEmpty ? 'Something went wrong.' : m;
  }
  return e.toString();
}

// ---------------------------------------------------------------------------- layout

/// The standard tool page: coloured header, scrolling options, big action button at the bottom.
class ToolScaffold extends StatelessWidget {
  const ToolScaffold({
    super.key,
    required this.tool,
    required this.children,
    this.action,
    this.onAction,
    this.busy = false,
    this.busyText = 'Working on it…',
    this.scroll = true,
  });

  final ToolDef tool;
  final List<Widget> children;
  final String? action;
  final VoidCallback? onAction;
  final bool busy;
  final String busyText;
  final bool scroll;

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    final theme = Theme.of(context);
    final header = Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
      child: Row(children: [
        IconBlock(icon: tool.icon, color: tool.color, size: 52),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tool.title, style: theme.textTheme.titleLarge),
            Text(tool.subtitle, style: theme.textTheme.bodyMedium?.copyWith(color: s.muted)),
          ]),
        ),
      ]),
    );
    final body = scroll
        ? ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [header, ...children])
        : Column(children: [header, ...children]);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(shape: const Border(), title: const SizedBox.shrink()),
        body: Stack(children: [
          Positioned.fill(child: scroll ? body : body),
          if (busy)
            Positioned.fill(
              child: ColoredBox(
                color: s.bg.withValues(alpha: 0.88),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    SizedBox(
                      width: 64,
                      height: 64,
                      child: CircularProgressIndicator(strokeWidth: 7, color: tool.color, strokeCap: StrokeCap.round),
                    ),
                    const SizedBox(height: 20),
                    Text(busyText, style: theme.textTheme.titleMedium),
                  ]),
                ),
              ),
            ),
        ]),
        bottomNavigationBar: action == null
            ? null
            : Container(
                decoration: BoxDecoration(border: Border(top: BorderSide(color: s.border, width: 2)), color: s.bg),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: SafeArea(
                  top: false,
                  child: ChunkyButton(
                    label: action!,
                    color: tool.color,
                    expand: true,
                    onPressed: busy ? null : onAction,
                  ),
                ),
              ),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(text.toUpperCase(),
            style: TextStyle(
              fontFamily: Duo.font,
              fontWeight: FontWeight.w900,
              fontSize: 13,
              letterSpacing: 1,
              color: DuoSurface.of(context).muted,
            )),
      );
}

/// A row of chunky choice pills.
class ChoicePills<T> extends StatelessWidget {
  const ChoicePills({super.key, required this.value, required this.options, required this.onChanged, this.color = Duo.blue});
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final e in options.entries)
        GestureDetector(
          onTap: () => onChanged(e.key),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: e.key == value ? color.withValues(alpha: 0.14) : s.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border(
                top: BorderSide(color: e.key == value ? color : s.border, width: 2),
                left: BorderSide(color: e.key == value ? color : s.border, width: 2),
                right: BorderSide(color: e.key == value ? color : s.border, width: 2),
                bottom: BorderSide(color: e.key == value ? color : s.border, width: 4),
              ),
            ),
            child: Text(e.value,
                style: TextStyle(
                  fontFamily: Duo.font,
                  fontWeight: FontWeight.w800,
                  color: e.key == value ? Duo.edgeOf(color) : s.text,
                )),
          ),
        ),
    ]);
  }
}

/// A card showing a picked file with an optional remove button.
class FileCard extends StatelessWidget {
  const FileCard({super.key, required this.file, this.color = Duo.red, this.onRemove, this.trailing, this.subtitle});
  final PickedFile file;
  final Color color;
  final VoidCallback? onRemove;
  final Widget? trailing;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return ChunkyCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      child: Row(children: [
        IconBlock(icon: Icons.picture_as_pdf_rounded, color: color, size: 40),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(file.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800)),
            Text(subtitle ?? fileSize(File(file.path).lengthSync()),
                style: TextStyle(color: s.muted, fontWeight: FontWeight.w600, fontSize: 13)),
          ]),
        ),
        ?trailing,
        if (onRemove != null)
          IconButton(onPressed: onRemove, icon: Icon(Icons.close_rounded, color: s.muted)),
      ]),
    );
  }
}

/// The big "pick a file" area shown before anything is chosen.
class PickPrompt extends StatelessWidget {
  const PickPrompt({super.key, required this.tool, required this.label, required this.onTap, this.hint});
  final ToolDef tool;
  final String label;
  final String? hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
          decoration: BoxDecoration(
            color: tool.color.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: tool.color.withValues(alpha: 0.5), width: 2),
          ),
          child: Column(children: [
            Icon(Icons.upload_file_rounded, size: 56, color: tool.color),
            const SizedBox(height: 12),
            Text(hint ?? 'Choose a file to start', style: TextStyle(color: s.muted, fontWeight: FontWeight.w700)),
            const SizedBox(height: 18),
            ChunkyButton(label: label, color: tool.color, onPressed: onTap),
          ]),
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------- running

/// Runs a tool step with the busy overlay and friendly errors. Returns null on failure.
Future<T?> runTool<T>(BuildContext context, void Function(bool) setBusy, Future<T> Function() job) async {
  setBusy(true);
  try {
    return await job();
  } catch (e) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const IconBlock(icon: Icons.sentiment_dissatisfied_rounded, color: Duo.red, size: 56),
          title: const Text('That didn\'t work'),
          content: Text(friendlyError(e)),
          actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
    }
    return null;
  } finally {
    setBusy(false);
  }
}

/// Shows the result page for a finished tool run.
Future<void> showResult(
  BuildContext context, {
  required ToolDef tool,
  required List<String> files,
  String? headline,
  String? detail,
}) {
  return Navigator.of(context).pushReplacement(
    MaterialPageRoute(builder: (_) => ResultScreen(tool: tool, files: files, headline: headline, detail: detail)),
  );
}

class ResultScreen extends StatefulWidget {
  const ResultScreen({super.key, required this.tool, required this.files, this.headline, this.detail});
  final ToolDef tool;
  final List<String> files;
  final String? headline;
  final String? detail;

  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => celebrate(context, text: 'Done!'));
  }

  String _name(String p) => p.split(RegExp(r'[\\/]')).last;
  bool get _single => widget.files.length == 1;
  bool get _singlePdf => _single && widget.files.first.toLowerCase().endsWith('.pdf');

  String _mime(String p) {
    final l = p.toLowerCase();
    if (l.endsWith('.pdf')) return 'application/pdf';
    if (l.endsWith('.png')) return 'image/png';
    if (l.endsWith('.jpg') || l.endsWith('.jpeg')) return 'image/jpeg';
    if (l.endsWith('.zip')) return 'application/zip';
    return 'application/octet-stream';
  }

  Future<void> _save() async {
    try {
      String path;
      if (_single) {
        path = widget.files.first;
      } else {
        final dir = File(widget.files.first).parent.path;
        path = '$dir/${widget.tool.title}.zip';
        if (!File(path).existsSync()) await PdfTools.zip(widget.files, path);
      }
      final uri = await FilePicker.saveFile(
        fileName: _name(path),
        bytes: await File(path).readAsBytes(),
        mimeType: _mime(path),
      );
      if (uri != null && mounted) celebrate(context, text: 'Saved!', icon: Icons.download_rounded);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not save: ${friendlyError(e)}')));
      }
    }
  }

  Future<void> _share() async {
    await SharePlus.instance.share(ShareParams(
      files: [for (final f in widget.files) XFile(f, mimeType: _mime(f))],
    ));
  }

  Future<void> _edit() async {
    final f = widget.files.first;
    final entry = await DocStore.import(_name(f), await File(f).readAsBytes());
    if (!mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditorScreen(entry: entry)));
  }

  @override
  Widget build(BuildContext context) {
    final s = DuoSurface.of(context);
    final theme = Theme.of(context);
    final total = widget.files.fold<int>(0, (a, f) => a + File(f).lengthSync());
    return Scaffold(
      appBar: AppBar(
        shape: const Border(),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).pop()),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: [
          const SizedBox(height: 8),
          Center(
            child: Container(
              width: 110,
              height: 110,
              decoration: BoxDecoration(
                color: Duo.green,
                shape: BoxShape.circle,
                border: const Border(bottom: BorderSide(color: Duo.greenEdge, width: 7)),
              ),
              child: const Icon(Icons.check_rounded, color: Colors.white, size: 72),
            ),
          ),
          const SizedBox(height: 18),
          Text(widget.headline ?? 'All done!', textAlign: TextAlign.center, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 6),
          Text(
            widget.detail ??
                (_single ? fileSize(total) : '${widget.files.length} files · ${fileSize(total)}'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(color: s.muted),
          ),
          const SizedBox(height: 24),
          ChunkyButton(
            label: _single ? 'Save to phone' : 'Save all (zip)',
            icon: Icons.download_rounded,
            expand: true,
            onPressed: _save,
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: ChunkyButton.secondary(label: 'Share', icon: Icons.share_rounded, expand: true, onPressed: _share),
            ),
            if (_singlePdf) ...[
              const SizedBox(width: 12),
              Expanded(
                child: ChunkyButton.secondary(label: 'Edit', icon: Icons.edit_rounded, expand: true, onPressed: _edit),
              ),
            ],
          ]),
          const SectionLabel('Files'),
          for (final f in widget.files.take(60))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(children: [
                IconBlock(
                  icon: f.toLowerCase().endsWith('.pdf') ? Icons.picture_as_pdf_rounded : Icons.image_rounded,
                  color: f.toLowerCase().endsWith('.pdf') ? Duo.red : Duo.blue,
                  size: 34,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(_name(f), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                Text(fileSize(File(f).lengthSync()), style: TextStyle(color: s.muted, fontWeight: FontWeight.w600)),
              ]),
            ),
          if (widget.files.length > 60)
            Text('…and ${widget.files.length - 60} more', style: TextStyle(color: s.muted)),
        ],
      ),
    );
  }
}

/// Asks for a password (used by Unlock and when a locked file is picked).
Future<String?> askPassword(BuildContext context, {String title = 'Password needed', String? message}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const IconBlock(icon: Icons.lock_rounded, color: Duo.orange, size: 56),
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        if (message != null) ...[Text(message), const SizedBox(height: 12)],
        TextField(
          controller: ctrl,
          autofocus: true,
          obscureText: true,
          decoration: const InputDecoration(hintText: 'Password'),
          onSubmitted: (v) => Navigator.pop(c, v),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('OK')),
      ],
    ),
  );
}

/// If [f] is password-protected, asks for the password and returns an unlocked working copy.
Future<PickedFile?> readyPdf(BuildContext context, PickedFile f) async {
  final info = await PdfTools.info(f.path);
  if (!info.locked) return f;
  if (!context.mounted) return null;
  String? message = '"${f.name}" is protected. Enter its password to continue.';
  while (true) {
    if (!context.mounted) return null;
    final pw = await askPassword(context, message: message);
    if (pw == null) return null;
    final out = '${f.path}.unlocked.pdf';
    try {
      await PdfTools.unlock(f.path, out, pw);
      return PickedFile(f.name, out);
    } on PlatformException {
      message = 'That password didn\'t work. Try again.';
    }
  }
}
