import 'dart:async';
import 'dart:html' as html;
import 'dart:js_util' as js;
import 'dart:typed_data';

import 'attachment_destination.dart';

bool get canWriteFolder => js.hasProperty(html.window, 'showDirectoryPicker');
bool get canCompareFolder =>
    js.hasProperty(html.FileUploadInputElement(), 'webkitdirectory');

Future<dynamic> _call(Object target, String method, List<Object> arguments) =>
    js.promiseToFuture(js.callMethod<Object>(target, method, arguments));

bool _is(Object error, String name) =>
    js.hasProperty(error, 'name') && js.getProperty(error, 'name') == name;

Future<ExportDestination?> pickDestinationFolder() async {
  try {
    final handle = await _call(html.window, 'showDirectoryPicker', [
      js.jsify({'mode': 'readwrite', 'id': 'homeops-attachments'})
    ]);
    return ExportDestination.directory(BrowserAttachmentFolder(handle));
  } catch (e) {
    if (_is(e, 'AbortError')) return null;
    rethrow;
  }
}

class BrowserAttachmentFolder implements AttachmentFolder {
  BrowserAttachmentFolder(this.root);
  final Object root;

  @override
  String get name => js.getProperty<String>(root, 'name');

  Future<Object> _parent(String path, bool create) async {
    var dir = root;
    final parts = path.split('/');
    for (final part in parts.take(parts.length - 1)) {
      dir = await _call(dir, 'getDirectoryHandle', [
        part,
        js.jsify({'create': create})
      ]);
    }
    return dir;
  }

  Future<bool> _hasFile(Object dir, String name) async {
    try {
      await _call(dir, 'getFileHandle', [name]);
      return true;
    } catch (e) {
      if (_is(e, 'NotFoundError')) return false;
      rethrow;
    }
  }

  @override
  Future<bool> exists(String path) async {
    try {
      return await _hasFile(await _parent(path, false), path.split('/').last);
    } catch (e) {
      if (_is(e, 'NotFoundError')) return false;
      rethrow;
    }
  }

  @override
  Future<bool> writeIfAbsent(String path, Uint8List bytes) async {
    final dir = await _parent(path, true);
    final name = path.split('/').last;
    // Recheck after the network request, before creating the destination.
    if (await _hasFile(dir, name)) return false;
    final file = await _call(dir, 'getFileHandle', [
      name,
      js.jsify({'create': true})
    ]);
    final current = await _call(file, 'getFile', []);
    if (js.getProperty<num>(current, 'size') != 0) return false;
    Object? stream;
    try {
      stream = await _call(file, 'createWritable', []);
      await _call(stream!, 'write', [
        html.Blob([bytes])
      ]);
      await _call(stream, 'close', []);
      return true;
    } catch (_) {
      // A failed write must not leave an empty placeholder on the next sync.
      try {
        if (stream != null) await _call(stream, 'abort', []);
      } catch (_) {}
      try {
        final latest = await _call(file, 'getFile', []);
        if (js.getProperty<num>(latest, 'size') == 0 &&
            js.getProperty<num>(latest, 'lastModified') ==
                js.getProperty<num>(current, 'lastModified')) {
          await _call(dir, 'removeEntry', [name]);
        }
      } catch (_) {}
      rethrow;
    }
  }
}

// Browsers without writable directories can compare a user-selected tree
// locally. Only relative paths are read. Nothing from this folder is uploaded.
Future<ExportDestination?> pickComparisonFolder() async {
  final input = html.FileUploadInputElement()
    ..multiple = true
    ..style.display = 'none';
  input.setAttribute('webkitdirectory', '');
  final done = Completer<void>();
  void finish(html.Event _) {
    if (!done.isCompleted) done.complete();
  }

  final changed = input.onChange.listen(finish);
  final cancelled = input.on['cancel'].listen(finish);
  html.document.body?.append(input);
  try {
    input.click();
    await done.future.timeout(const Duration(minutes: 3));
    final files = input.files;
    if (files == null || files.isEmpty) return null;
    final paths = <String>{};
    String? folder;
    for (final file in files) {
      final relative = js.getProperty<String>(file, 'webkitRelativePath');
      final slash = relative.indexOf('/');
      if (slash < 1) throw StateError('No folder path available.');
      folder ??= relative.substring(0, slash);
      paths.add(relative.substring(slash + 1).toLowerCase());
    }
    return ExportDestination.zip(folder, paths);
  } finally {
    await changed.cancel();
    await cancelled.cancel();
    input.remove();
  }
}
