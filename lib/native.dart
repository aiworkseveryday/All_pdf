import 'package:flutter/services.dart';

/// A line of text as the PDF draws it: one font, one size, one colour.
class TextRunInfo {
  TextRunInfo(Map m)
      : id = m['id'] as int,
        text = m['text'] as String,
        rect = Rect.fromLTWH(
          (m['x'] as num).toDouble(),
          (m['y'] as num).toDouble(),
          (m['w'] as num).toDouble(),
          (m['h'] as num).toDouble(),
        ),
        size = (m['size'] as num).toDouble(),
        color = Color(0xFF000000 | (m['color'] as int)),
        font = m['font'] as String,
        editable = m['editable'] as bool;

  final int id;
  final String text;
  final Rect rect; // page points, top-left origin
  final double size;
  final Color color;
  final String font;
  final bool editable;
}

class DocFont {
  DocFont(Map m)
      : name = m['name'] as String,
        runId = m['runId'] as int;
  final String name;
  final int runId;
}

class PageInfo {
  PageInfo(Map m)
      : size = Size((m['width'] as num).toDouble(), (m['height'] as num).toDouble()),
        runs = [for (final r in m['runs'] as List) TextRunInfo(r as Map)],
        fonts = [for (final f in m['fonts'] as List) DocFont(f as Map)];
  final Size size;
  final List<TextRunInfo> runs;
  final List<DocFont> fonts;

  TextRunInfo? runAt(Offset p) {
    TextRunInfo? best;
    for (final r in runs) {
      if (r.rect.inflate(3).contains(p)) {
        if (best == null || r.rect.height < best.rect.height) best = r;
      }
    }
    return best;
  }
}

class EditResult {
  EditResult(Map m)
      : ok = m['ok'] as bool,
        missing = (m['missing'] as String?) ?? '',
        font = (m['font'] as String?) ?? '',
        filled = (m['filled'] as String?) ?? '',
        twin = (m['twin'] as String?) ?? '';
  final bool ok;
  final String missing;
  final String font;

  /// Letters the PDF's font lacked, drawn with the bundled look-alike [twin].
  final String filled;
  final String twin;
}

int _rgb(Color c) => c.toARGB32() & 0xFFFFFF;

/// Calls into the Kotlin PDF engine (PDFBox). Every edit reads [inPath] and writes [outPath].
class PdfNative {
  static const _ch = MethodChannel('paperpen/pdf');

  /// A PDF this app was launched with ("Open with" / share), as (name, path).
  static Future<(String, String)?> initialFile() async {
    final m = await _ch.invokeMethod<Map>('initialFile');
    return m == null ? null : (m['name'] as String, m['path'] as String);
  }

  /// Called when a PDF is opened in the app while it is already running.
  static void onOpenFile(void Function(String name, String path) handler) {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'openFile') {
        final m = call.arguments as Map;
        handler(m['name'] as String, m['path'] as String);
      }
    });
  }

  static Future<PageInfo> analyzePage(String path, int page) async =>
      PageInfo(await _ch.invokeMethod<Map>('analyzePage', {'path': path, 'page': page}) as Map);

  static Future<EditResult> editRun(String inPath, String outPath, int page, int runId, String text,
          {bool allowFallback = false}) async =>
      EditResult(await _ch.invokeMethod<Map>('editRun', {
        'in': inPath,
        'out': outPath,
        'page': page,
        'runId': runId,
        'text': text,
        'allowFallback': allowFallback,
      }) as Map);

  static Future<EditResult> addText(
    String inPath,
    String outPath,
    int page, {
    required Offset topLeft,
    required double size,
    required Color color,
    required String text,
    int fontRunId = -1,
    String stdFont = 'Helvetica',
    bool allowFallback = false,
  }) async =>
      EditResult(await _ch.invokeMethod<Map>('addText', {
        'in': inPath,
        'out': outPath,
        'page': page,
        'x': topLeft.dx,
        'baseline': topLeft.dy + size * 0.8,
        'size': size,
        'color': _rgb(color),
        'text': text,
        'fontRunId': fontRunId,
        'stdFont': stdFont,
        'allowFallback': allowFallback,
      }) as Map);

  static Future<void> addImage(String inPath, String outPath, int page, Rect r, String png) =>
      _ch.invokeMethod('addImage', {
        'in': inPath,
        'out': outPath,
        'page': page,
        'x': r.left,
        'y': r.top,
        'w': r.width,
        'h': r.height,
        'png': png,
      });

  static Future<void> addInk(String inPath, String outPath, int page, List<List<Offset>> strokes,
          {required Color color, required double width, double alpha = 1, bool multiply = false}) =>
      _ch.invokeMethod('addInk', {
        'in': inPath,
        'out': outPath,
        'page': page,
        'strokes': [
          for (final s in strokes) [for (final p in s) ...[p.dx, p.dy]],
        ],
        'color': _rgb(color),
        'width': width,
        'alpha': alpha,
        'multiply': multiply,
      });

  static Future<void> addRect(String inPath, String outPath, int page, Rect r,
          {required Color color, double alpha = 1, bool multiply = false}) =>
      _ch.invokeMethod('addRect', {
        'in': inPath,
        'out': outPath,
        'page': page,
        'x': r.left,
        'y': r.top,
        'w': r.width,
        'h': r.height,
        'color': _rgb(color),
        'alpha': alpha,
        'multiply': multiply,
      });

  static Future<void> rotatePage(String inPath, String outPath, int page, int delta) =>
      _ch.invokeMethod('rotatePage', {'in': inPath, 'out': outPath, 'page': page, 'delta': delta});

  static Future<void> deletePage(String inPath, String outPath, int page) =>
      _ch.invokeMethod('deletePage', {'in': inPath, 'out': outPath, 'page': page});
}
