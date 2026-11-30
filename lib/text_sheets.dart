import 'package:flutter/material.dart';

import 'native.dart';
import 'ui.dart';

/// Edit one line of existing text. Returns the new text, or null if cancelled.
Future<String?> showEditTextSheet(BuildContext context, TextRunInfo run) {
  final ctrl = TextEditingController(text: run.text);
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) {
      final theme = Theme.of(c);
      return Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(c).bottom + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Edit text', style: theme.textTheme.titleLarge),
            const SizedBox(height: 6),
            Row(children: [
              const Icon(Icons.font_download_rounded, size: 18, color: Duo.blue),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '${run.font} · ${run.size.toStringAsFixed(1)} pt — kept exactly as in the PDF',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLines: null,
              textInputAction: TextInputAction.done,
              onSubmitted: (v) => Navigator.pop(c, v.replaceAll('\n', ' ')),
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
            const SizedBox(height: 14),
            Row(children: [
              IconButton(
                tooltip: 'Remove this line',
                onPressed: () => Navigator.pop(c, ''),
                icon: const Icon(Icons.delete_rounded, color: Duo.red),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ChunkyButton.secondary(
                    label: 'Cancel', expand: true, onPressed: () => Navigator.pop(c)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ChunkyButton(
                  label: 'Apply',
                  expand: true,
                  onPressed: () => Navigator.pop(c, ctrl.text.replaceAll('\n', ' ')),
                ),
              ),
            ]),
          ],
        ),
      );
    },
  );
}

/// When the PDF's font doesn't contain some letters. true = use a similar standard font.
Future<bool?> showMissingGlyphsDialog(BuildContext context, String missing, String font) {
  final shown = missing.split('').join('  ');
  return showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const IconBlock(icon: Icons.font_download_off_rounded, color: Duo.orange, size: 56),
      title: const Text('Letters not in this font'),
      content: Text(
        'This PDF only stores the letters it already uses. These aren\'t in its '
        '${font.isEmpty ? 'font' : '"$font" font'}:\n\n$shown\n\n'
        'You can change your text to avoid them, or draw just those letters in the closest '
        'look-alike font (they may look slightly different).',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Change text')),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Use look-alike')),
      ],
    ),
  );
}

class AddTextSpec {
  AddTextSpec({
    required this.text,
    required this.size,
    required this.color,
    required this.fontRunId,
    required this.stdFont,
    required this.fontName,
  });
  final String text;
  final double size;
  final Color color;
  final int fontRunId; // >= 0: a font already in the document
  final String stdFont;
  final String fontName;
}

const _std = ['Helvetica', 'Helvetica-Bold', 'Times', 'Times-Bold', 'Courier'];
const _colors = [Color(0xFF000000), Color(0xFF0B1F6B), Color(0xFFD32F2F), Color(0xFF2E7D32)];

Future<AddTextSpec?> showAddTextSheet(BuildContext context, PageInfo info, TextRunInfo? near) {
  return showModalBottomSheet<AddTextSpec>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AddTextSheet(info: info, near: near),
  );
}

class _AddTextSheet extends StatefulWidget {
  const _AddTextSheet({required this.info, required this.near});
  final PageInfo info;
  final TextRunInfo? near;

  @override
  State<_AddTextSheet> createState() => _AddTextSheetState();
}

class _AddTextSheetState extends State<_AddTextSheet> {
  final _ctrl = TextEditingController();
  late String _font; // 'doc:<runId>' or 'std:<name>'
  late double _size;
  late Color _color;

  @override
  void initState() {
    super.initState();
    final near = widget.near;
    if (near != null) {
      final f = widget.info.fonts.where((f) => f.name == near.font).firstOrNull;
      _font = f != null ? 'doc:${f.runId}' : 'std:Helvetica';
      _size = near.size.clamp(4.0, 72.0).roundToDouble();
      _color = near.color;
    } else {
      _font = widget.info.fonts.isNotEmpty ? 'doc:${widget.info.fonts.first.runId}' : 'std:Helvetica';
      _size = 11;
      _color = Colors.black;
    }
  }

  String get _fontName {
    if (_font.startsWith('doc:')) {
      final id = int.parse(_font.substring(4));
      return widget.info.fonts.firstWhere((f) => f.runId == id).name;
    }
    return _font.substring(4);
  }

  void _submit() {
    final t = _ctrl.text.replaceAll('\n', ' ').trim();
    if (t.isEmpty) return;
    final doc = _font.startsWith('doc:');
    Navigator.pop(
      context,
      AddTextSpec(
        text: t,
        size: _size,
        color: _color,
        fontRunId: doc ? int.parse(_font.substring(4)) : -1,
        stdFont: doc ? 'Helvetica' : _font.substring(4),
        fontName: _fontName,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = {..._colors, _color}.toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Add text', style: theme.textTheme.titleLarge),
          const SizedBox(height: 14),
          TextField(
            controller: _ctrl,
            autofocus: true,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(border: OutlineInputBorder(), hintText: 'Type here'),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _font,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Font', border: OutlineInputBorder()),
            items: [
              for (final f in widget.info.fonts)
                DropdownMenuItem(value: 'doc:${f.runId}', child: Text('${f.name}  (from this PDF)')),
              for (final s in _std) DropdownMenuItem(value: 'std:$s', child: Text(s)),
            ],
            onChanged: (v) => setState(() => _font = v!),
          ),
          const SizedBox(height: 10),
          Row(children: [
            Text('Size ${_size.toStringAsFixed(0)}', style: theme.textTheme.bodyMedium),
            Expanded(
              child: Slider(
                value: _size,
                min: 4,
                max: 72,
                divisions: 68,
                onChanged: (v) => setState(() => _size = v),
              ),
            ),
          ]),
          Row(children: [
            for (final c in palette) ColorDot(color: c, selected: _color == c, onTap: () => setState(() => _color = c)),
            const Spacer(),
            ChunkyButton(label: 'Add', onPressed: _submit),
          ]),
        ],
      ),
    );
  }
}
