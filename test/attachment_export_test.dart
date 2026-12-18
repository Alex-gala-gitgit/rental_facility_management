import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rental_facility_management/admin/admin_app.dart';
import 'package:rental_facility_management/admin/admin_service.dart';
import 'package:rental_facility_management/admin/attachment_export.dart';

class _Service extends Fake implements AdminPortalService {}

void main() {
  testWidgets('mobile owner detail uses administrator export permission',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final allowed in [false, true]) {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AdminOwnerDetailPage(
              service: _Service(),
              owner: const {
                'id': 'one',
                'name': 'Alex',
                'membership': 'diamond'
              },
              canExportAttachments: allowed,
              onBack: () {},
              onSaved: (_) {},
              onRecordsChanged: ({month}) async {},
            ),
          ),
        ),
      ));
      expect(find.byType(AttachmentExport),
          allowed ? findsOneWidget : findsNothing);
      if (allowed) {
        expect(
            tester
                .widget<AttachmentExport>(find.byType(AttachmentExport))
                .owner?['id'],
            'one');
        if (kIsWeb)
          expect(find.text('Sync & download owner files').hitTestable(),
              findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
  });

  test('ZIP preserves bytes, hierarchy, history and missing file report', () {
    final zip = AttachmentZip();
    final owner = zip.ownerFolder({'id': '1', 'email': 'owner@example.com'});
    String path(String kind, String name, [String month = '2026-02-01']) =>
        zip.pathFor(owner, {
          'property': 'Park',
          'tenant': '王',
          'kind': kind,
          'month': month,
          'name': name
        });
    zip.add(path('agreement', 'lease.pdf'), utf8.encode('lease'));
    zip.add(path('invoice', 'bill.pdf', 'Feb 2026'), utf8.encode('bill'));
    zip.add(path('payslip', 'slip.png'), utf8.encode('first'));
    zip.add(path('payslip', 'slip.png'), utf8.encode('second'));
    zip.add(path('settlement_proof', 'refund.jpg'), utf8.encode('proof'));
    zip.missing.add(path('request', 'repair.jpg'));
    final archive = ZipDecoder().decodeBytes(zip.finish(), verify: true);
    const root = 'owner@example.com/Park/王/';
    String read(String name) =>
        utf8.decode(archive.findFile(name)!.content as List<int>);
    expect(read('${root}agreement/lease.pdf'), 'lease');
    expect(read('${root}02_2026/invoice/bill.pdf'), 'bill');
    expect(read('${root}02_2026/payslip/slip.png'), 'first');
    expect(read('${root}02_2026/payslip/slip (2).png'), 'second');
    expect(read('${root}02_2026/settlement_proof/refund.jpg'), 'proof');
    expect(read('missing-files.txt'), '${root}02_2026/request/repair.jpg');
  });

  test('unsafe paths and identical tenant names remain separate', () {
    final zip = AttachmentZip();
    final owner = zip.ownerFolder({'id': '1', 'email': 'CON'});
    String file(String id) => zip.pathFor(owner, {
          'property': '..',
          'tenant': 'Alice',
          'tenantId': id,
          'kind': 'agreement',
          'name': r'../bad\file.exe'
        });
    expect(
        file('a'), '_CON/Unknown property/Alice/agreement/.._bad_file.exe.bin');
    expect(file('b'), contains('/Alice (2)/'));
  });
}
