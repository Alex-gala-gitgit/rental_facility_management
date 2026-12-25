import 'dart:html' as html;
import 'dart:js_util' as js;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rental_facility_management/admin/attachment_picker_web.dart';

Future<dynamic> call(Object handle, String action, List<Object> args) =>
    js.promiseToFuture(js.callMethod<Object>(handle, action, args));

void main() {
  test('browser folder handles preserve bytes on repeat and partial sync',
      () async {
    final storage = js.getProperty<Object>(html.window.navigator, 'storage');
    final root = await call(storage, 'getDirectory', []);
    final dirName = 'test-${DateTime.now().microsecondsSinceEpoch}';
    final dir = await call(root, 'getDirectoryHandle', [
      dirName,
      js.jsify({'create': true})
    ]);
    try {
      final target = BrowserAttachmentFolder(dir);
      const path = 'owner/Property/Tenant/12_2026/invoice/bill.pdf';
      expect(await target.exists(path), isFalse);
      expect(await target.writeIfAbsent(path, Uint8List.fromList([1, 2, 3])),
          isTrue);
      expect(await target.exists(path), isTrue);
      expect(
          await target.writeIfAbsent(path, Uint8List.fromList([4])), isFalse);
      var parent = dir;
      for (final part in path.split('/').take(5)) {
        parent = await call(parent, 'getDirectoryHandle', [part]);
      }
      final handle = await call(parent, 'getFileHandle', ['bill.pdf']);
      final file = await call(handle, 'getFile', []);
      final data = await call(file, 'arrayBuffer', []) as ByteBuffer;
      expect(data.asUint8List(), [1, 2, 3]);
    } finally {
      await call(root, 'removeEntry', [
        dirName,
        js.jsify({'recursive': true})
      ]);
    }
  });
}
