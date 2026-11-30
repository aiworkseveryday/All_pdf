import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Calls into the Kotlin whole-document tools (ToolsEngine.kt).
class PdfTools {
  static const _ch = MethodChannel('paperpen/pdf');

  static Future<T> _call<T>(String m, Map<String, Object?> args) async => (await _ch.invokeMethod<T>(m, args)) as T;

  /// A fresh, empty folder for one tool run's results.
  static Future<Directory> newOutDir() async {
    final base = await getApplicationDocumentsDirectory();
    final root = Directory('${base.path}/outputs');
    if (root.existsSync()) {
      // Keep the last few runs only.
      final old = root.listSync().whereType<Directory>().toList()
        ..sort((a, b) => b.path.compareTo(a.path));
      for (final d in old.skip(8)) {
        d.deleteSync(recursive: true);
      }
    }
    return Directory('${root.path}/${DateTime.now().millisecondsSinceEpoch}')..createSync(recursive: true);
  }

  static String baseName(String fileName) {
    final i = fileName.lastIndexOf('.');
    return i > 0 ? fileName.substring(0, i) : fileName;
  }

  static Future<({int pages, bool locked})> info(String path) async {
    final m = await _call<Map>('info', {'path': path});
    return (pages: m['pages'] as int, locked: m['locked'] as bool);
  }

  static Future<void> merge(List<String> paths, String out) => _call('merge', {'paths': paths, 'out': out});

  /// [pages]: source page index + extra clockwise rotation, in the new order.
  static Future<void> organize(String inPath, String out, List<({int index, int rotate})> pages) => _call('organize', {
        'in': inPath,
        'out': out,
        'pages': [
          for (final p in pages) {'index': p.index, 'rotate': p.rotate},
        ],
      });

  static Future<List<String>> split(String inPath, String outDir, String name, List<List<int>> groups) async =>
      (await _call<List>('split', {'in': inPath, 'outDir': outDir, 'name': name, 'groups': groups})).cast<String>();

  static Future<({int before, int after})> compress(String inPath, String out, int level) async {
    final m = await _call<Map>('compress', {'in': inPath, 'out': out, 'level': level});
    return (before: m['before'] as int, after: m['after'] as int);
  }

  static Future<void> repair(String inPath, String out) => _call('repair', {'in': inPath, 'out': out});

  static Future<List<String>> pdfToImages(String inPath, String outDir, String name,
          {required int dpi, required bool png, List<int>? pages}) async =>
      (await _call<List>('pdfToImages', {
        'in': inPath,
        'outDir': outDir,
        'name': name,
        'dpi': dpi,
        'png': png,
        'pages': pages,
      }))
          .cast<String>();

  static Future<List<String>> extractImages(String inPath, String outDir, String name) async =>
      (await _call<List>('extractImages', {'in': inPath, 'outDir': outDir, 'name': name})).cast<String>();

  static Future<void> imagesToPdf(List<String> images, String out,
          {required String size, required String orientation, required double margin}) =>
      _call('imagesToPdf', {'images': images, 'out': out, 'size': size, 'orientation': orientation, 'margin': margin});

  static Future<void> pageNumbers(String inPath, String out,
          {required int position,
          required int start,
          required String format,
          required double size,
          required double margin,
          required Color color,
          required bool skipFirst}) =>
      _call('pageNumbers', {
        'in': inPath,
        'out': out,
        'position': position,
        'start': start,
        'format': format,
        'size': size,
        'margin': margin,
        'color': color.toARGB32() & 0xFFFFFF,
        'skipFirst': skipFirst,
      });

  static Future<void> watermark(String inPath, String out,
          {String? text,
          String? image,
          required double size,
          required Color color,
          required double opacity,
          required double rotation,
          required String mode,
          required bool under}) =>
      _call('watermark', {
        'in': inPath,
        'out': out,
        'text': text,
        'image': image,
        'size': size,
        'color': color.toARGB32() & 0xFFFFFF,
        'opacity': opacity,
        'rotation': rotation,
        'mode': mode,
        'under': under,
      });

  /// [r] is a fraction (0..1) of the page; [page] < 0 crops every page.
  static Future<void> crop(String inPath, String out, Rect r, int page) =>
      _call('crop', {'in': inPath, 'out': out, 'l': r.left, 't': r.top, 'r': r.right, 'b': r.bottom, 'page': page});

  static Future<void> protect(String inPath, String out, String password,
          {required bool allowPrint, required bool allowCopy, required bool allowEdit}) =>
      _call('protect', {
        'in': inPath,
        'out': out,
        'password': password,
        'allowPrint': allowPrint,
        'allowCopy': allowCopy,
        'allowEdit': allowEdit,
      });

  static Future<void> unlock(String inPath, String out, String password) =>
      _call('unlock', {'in': inPath, 'out': out, 'password': password});

  static Future<List<String>> pageTexts(String path) async =>
      (await _call<List>('pageTexts', {'path': path})).cast<String>();

  static Future<void> zip(List<String> paths, String out) => _call('zip', {'paths': paths, 'out': out});

  /// Redacts display-space rectangles on one page. Returns true if the page had to be flattened.
  static Future<bool> redact(String inPath, String out, int page, List<Rect> rects) async {
    final m = await _call<Map>('redact', {
      'in': inPath,
      'out': out,
      'page': page,
      'rects': [
        for (final r in rects) [r.left, r.top, r.width, r.height],
      ],
    });
    return m['flattened'] as bool;
  }
}
