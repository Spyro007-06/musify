import 'dart:convert';
import 'dart:io';

import 'models.dart';

/// Small JSON files in the app's own folder.
class Store {
  Store(this.dir);
  final Directory dir;
  final _writes = <String, Future<void>>{};

  /// Empty when nothing (readable) was saved.
  Json read(String name) {
    try {
      return jsonDecode(File('${dir.path}/$name.json').readAsStringSync()) as Json;
    } catch (_) {
      return {};
    }
  }

  /// One write at a time per file, each complete before it replaces the last: Android can end the app at any moment.
  Future<void> write(String name, Json value) {
    final text = jsonEncode(value);
    return _writes[name] = (_writes[name] ?? Future.value())
        .then((_) async {
          final part = File('${dir.path}/$name.part');
          await part.writeAsString(text, flush: true);
          await part.rename('${dir.path}/$name.json');
        })
        .catchError((Object _) {}); // A full phone: the app works on, it just won't remember this.
  }
}
