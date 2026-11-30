import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'editor_screen.dart';
import 'native.dart';
import 'store.dart';
import 'tools/catalog.dart';
import 'tools/screens.dart';
import 'ui.dart';

void main() => runApp(const AllpdfApp());

class AllpdfApp extends StatelessWidget {
  const AllpdfApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Allpdf',
      debugShowCheckedModeBanner: false,
      theme: duoTheme(Brightness.light),
      darkTheme: duoTheme(Brightness.dark),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<DocEntry> _recents = [];

  @override
  void initState() {
    super.initState();
    _load();
    PdfNative.onOpenFile(_openIncoming);
    PdfNative.initialFile().then((f) {
      if (f != null) _openIncoming(f.$1, f.$2);
    });
  }

  Future<void> _openIncoming(String name, String path) async {
    final file = File(path);
    final entry = await DocStore.import(name, await file.readAsBytes());
    file.delete().ignore();
    if (!mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await _edit(entry);
  }

  Future<void> _load() async {
    final r = await DocStore.recents();
    if (mounted) setState(() => _recents = r);
  }

  Future<void> _open() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['pdf']);
    if (f == null) return;
    final entry = await DocStore.import(f.name, await f.readAsBytes());
    await _edit(entry);
  }

  Future<void> _edit(DocEntry e) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditorScreen(entry: e)));
    _load();
  }

  String _when(DateTime d) {
    final diff = DateTime.now().difference(d);
    if (diff.inMinutes < 1) return 'just now';
    if (diff.inHours < 1) return '${diff.inMinutes} min ago';
    if (diff.inDays < 1) return '${diff.inHours} h ago';
    if (diff.inDays < 7) return '${diff.inDays} d ago';
    return '${d.day}/${d.month}/${d.year}';
  }

  static const _fileColors = [Duo.red, Duo.blue, Duo.orange, Duo.purple, Duo.green];

  Future<void> _removeRecent(DocEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Remove from recent?'),
        content: Text('"${e.name}" and its edits will be removed from Allpdf. Files you saved stay where they are.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Duo.red),
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await DocStore.remove(e);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = DuoSurface.of(context);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        title: Row(children: [
          const IconBlock(icon: Icons.sync_alt_rounded, color: Duo.green, size: 34),
          const SizedBox(width: 10),
          Text('Allpdf',
              style: theme.textTheme.headlineSmall?.copyWith(color: Duo.green, fontWeight: FontWeight.w900)),
        ]),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _hero(theme),
          if (_recents.isNotEmpty) ...[
            _heading(theme, 'Recent', trailing: 'Long-press to remove'),
            SizedBox(
              height: 92,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _recents.length,
                separatorBuilder: (_, i) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  final e = _recents[i];
                  return SizedBox(
                    width: 230,
                    child: GestureDetector(
                      onLongPress: () => _removeRecent(e),
                      child: ChunkyCard(
                        onTap: () => _edit(e),
                        padding: const EdgeInsets.all(12),
                        child: Row(children: [
                          IconBlock(icon: Icons.picture_as_pdf_rounded, color: _fileColors[i % _fileColors.length], size: 42),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(e.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w800)),
                                Text(_when(e.updated),
                                    style: TextStyle(color: s.muted, fontWeight: FontWeight.w600, fontSize: 13)),
                              ],
                            ),
                          ),
                        ]),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          for (final g in toolGroups) ...[
            _heading(theme, g.title),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: EdgeInsets.zero,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 130,
                mainAxisExtent: 124,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
              ),
              itemCount: g.tools.length,
              itemBuilder: (_, i) => _toolTile(g.tools[i], s),
            ),
          ],
        ],
      ),
    );
  }

  Widget _heading(ThemeData theme, String text, {String? trailing}) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 4, 10),
        child: Row(children: [
          Text(text, style: theme.textTheme.titleLarge),
          const Spacer(),
          if (trailing != null)
            Text(trailing, style: theme.textTheme.bodySmall?.copyWith(color: DuoSurface.of(context).muted)),
        ]),
      );

  Widget _hero(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
      decoration: BoxDecoration(
        color: Duo.green,
        borderRadius: BorderRadius.circular(24),
        border: const Border(bottom: BorderSide(color: Duo.greenEdge, width: 6)),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Edit any PDF',
                style: TextStyle(fontFamily: Duo.font, fontWeight: FontWeight.w900, fontSize: 24, color: Colors.white)),
            const SizedBox(height: 4),
            Text('Change text in its original font, sign, draw and more.',
                style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white.withValues(alpha: 0.92))),
            const SizedBox(height: 14),
            ChunkyButton(
              label: 'Open a PDF',
              icon: Icons.folder_open_rounded,
              color: Colors.white,
              edge: const Color(0xFFD7FFB8),
              foreground: Duo.greenEdge,
              onPressed: _open,
            ),
          ]),
        ),
        const SizedBox(width: 8),
        Transform.rotate(
          angle: 0.12,
          child: Container(
            width: 74,
            height: 94,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: const Border(bottom: BorderSide(color: Color(0xFFD7FFB8), width: 5)),
            ),
            child: const Icon(Icons.edit_document, size: 46, color: Duo.green),
          ),
        ),
      ]),
    );
  }

  Widget _toolTile(ToolDef t, DuoSurface s) {
    return ChunkyCard(
      onTap: () => openTool(context, t),
      padding: const EdgeInsets.fromLTRB(6, 12, 6, 8),
      child: Stack(clipBehavior: Clip.none, children: [
        Center(
          child: Column(children: [
            Opacity(opacity: t.ready ? 1 : 0.55, child: IconBlock(icon: t.icon, color: t.color, size: 46)),
            const SizedBox(height: 8),
            Text(
              t.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 13,
                height: 1.15,
                color: t.ready ? s.text : s.muted,
              ),
            ),
          ]),
        ),
        if (!t.ready)
          Positioned(
            right: -2,
            top: -6,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: Duo.orange, borderRadius: BorderRadius.circular(8)),
              child: const Text('SOON',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 9, letterSpacing: 0.5)),
            ),
          ),
      ]),
    );
  }
}
