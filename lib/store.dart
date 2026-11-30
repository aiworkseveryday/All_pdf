import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DocEntry {
  DocEntry({required this.id, required this.name, required this.path, required this.updated});

  factory DocEntry.fromJson(Map<String, dynamic> j) => DocEntry(
        id: j['id'] as String,
        name: j['name'] as String,
        path: j['path'] as String,
        updated: DateTime.fromMillisecondsSinceEpoch(j['updated'] as int),
      );

  final String id;
  final String name;
  String path; // latest saved version
  DateTime updated;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'path': path, 'updated': updated.millisecondsSinceEpoch};
}

/// Keeps a private copy of each opened PDF; every edit writes a new version file.
class DocStore {
  static const _key = 'recents';

  static Future<Directory> _dir(String sub) async {
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/$sub');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  static Future<List<DocEntry>> recents() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(_key) ?? [];
    final list = [
      for (final s in raw) DocEntry.fromJson(jsonDecode(s) as Map<String, dynamic>),
    ].where((e) => File(e.path).existsSync()).toList();
    list.sort((a, b) => b.updated.compareTo(a.updated));
    return list;
  }

  static Future<void> _saveAll(List<DocEntry> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, [for (final e in list) jsonEncode(e.toJson())]);
  }

  static Future<DocEntry> import(String name, Uint8List bytes) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final dir = await _dir('docs/$id');
    final f = File('${dir.path}/original.pdf');
    await f.writeAsBytes(bytes, flush: true);
    final e = DocEntry(id: id, name: name, path: f.path, updated: DateTime.now());
    await save(e);
    return e;
  }

  static Future<void> save(DocEntry e) async {
    final list = await recents();
    list.removeWhere((x) => x.id == e.id);
    list.insert(0, e);
    await _saveAll(list);
  }

  static Future<void> remove(DocEntry e) async {
    final list = await recents();
    list.removeWhere((x) => x.id == e.id);
    await _saveAll(list);
    final dir = await _dir('docs/${e.id}');
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  static Future<String> newVersionPath(DocEntry e) async {
    final dir = await _dir('docs/${e.id}');
    return '${dir.path}/v${DateTime.now().microsecondsSinceEpoch}.pdf';
  }

  /// Deletes version files except the ones still needed.
  static Future<void> prune(DocEntry e, Set<String> keep) async {
    final dir = await _dir('docs/${e.id}');
    for (final f in dir.listSync().whereType<File>()) {
      if (!keep.contains(f.path) && !f.path.endsWith('original.pdf')) {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
  }
}

/// Saved hand-drawn signatures (transparent PNGs).
class SignatureStore {
  static Future<List<File>> list() async {
    final d = await DocStore._dir('signatures');
    final files = d.listSync().whereType<File>().where((f) => f.path.endsWith('.png')).toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  static Future<File> add(Uint8List png) async {
    final d = await DocStore._dir('signatures');
    final f = File('${d.path}/${DateTime.now().millisecondsSinceEpoch}.png');
    await f.writeAsBytes(png, flush: true);
    return f;
  }

  static Future<void> delete(File f) async {
    if (f.existsSync()) f.deleteSync();
  }
}
