import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rental_facility_management/admin/admin_app.dart';
import 'package:rental_facility_management/admin/admin_service.dart';
import 'package:rental_facility_management/admin/attachment_export.dart';
import 'package:rental_facility_management/admin/attachment_destination.dart';
import 'package:rental_facility_management/admin/attachment_export_dialog.dart';

class _Service extends Fake implements AdminPortalService {
  @override
  Null get currentSession => null;
}

class _Folder implements AttachmentFolder {
  @override
  String get name => 'Backup';
  final files = <String, Uint8List>{};
  @override
  Future<bool> exists(String path) async => files.containsKey(path);
  @override
  Future<bool> writeIfAbsent(String path, Uint8List bytes) async {
    if (files.containsKey(path)) return false;
    files[path] = bytes;
    return true;
  }
}

void main() {
  test('year matches invoice periods and agreements spanning the year', () {
    expect(matchesExportYear({'month': 'Aug 2026'}, 2026), isTrue);
    expect(matchesExportYear({'month': '2025-12-31'}, 2026), isFalse);
    expect(matchesExportYear({'month': 'unknown'}, 2026), isFalse);
    expect(matchesExportYear({'month': 'unknown'}, null), isTrue);
    final lease = {
      'kind': 'agreement',
      'leaseStart': '2025-11-01',
      'leaseEnd': '2027-01-31'
    };
    expect(matchesExportYear(lease, 2026), isTrue);
    expect(matchesExportYear(lease, 2028), isFalse);
  });

  test('repeat sync skips existing files before fetching and never overwrites',
      () async {
    final folder = _Folder();
    final selection =
        ExportSelection(2026, ExportDestination.directory(folder));
    final file = {
      'property': 'Park',
      'tenant': 'Alex',
      'month': 'Aug 2026',
      'kind': 'invoice',
      'name': 'bill.pdf'
    };
    var loads = 0;
    Future<Uint8List> read() async => Uint8List.fromList([++loads]);
    for (var pass = 0; pass < 2; pass++) {
      final sync = AttachmentSync(selection);
      final root = sync.archive.ownerFolder({'email': 'owner'});
      await sync.collect(
          root, {...file, 'month': 'Aug 2025'}, read, () => true);
      await sync.collect(root, file, read, () => true);
      await sync.collect(root, {...file, 'tenant': 'Jan'}, read, () => true);
      expect(sync.skipped, pass == 0 ? 0 : 2);
      expect(sync.saved, pass == 0 ? 2 : 0);
      expect(loads, 2);
    }
    expect(folder.files['owner/Park/Alex/08_2026/invoice/bill.pdf'], [1]);
    expect(folder.files['owner/Park/Jan/08_2026/invoice/bill.pdf'], [2]);
  });

  test('ZIP comparison includes only missing paths', () async {
    final sync = AttachmentSync(const ExportSelection(
        null,
        ExportDestination.zip(
            'Backup', {'owner/park/alex/agreement/lease.pdf'})));
    final root = sync.archive.ownerFolder({'email': 'owner'});
    var loads = 0;
    for (final name in ['lease.pdf', 'extra.pdf']) {
      await sync.collect(
          root,
          {
            'property': 'Park',
            'tenant': 'Alex',
            'kind': 'agreement',
            'name': name
          },
          () async => Uint8List.fromList([++loads]),
          () => true);
    }
    expect(sync.skipped, 1);
    expect(loads, 1);
    expect(ZipDecoder().decodeBytes(sync.archive.finish()).single.name,
        'owner/Park/Alex/agreement/extra.pdf');
  });

  testWidgets(
      'both mobile entry points ask for a year and destination before sync',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final single in [true, false]) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: AttachmentExport(
                  service: _Service(),
                  owner: single ? {'email': 'owner@example.com'} : null))));
      await tester.tap(find.text(single
          ? 'Sync & download owner files'
          : 'Sync & download all attachments'));
      await tester.pumpAndSettle();
      expect(find.text('Save to'), findsOneWidget);
      expect(find.text('Year'), findsOneWidget);
      expect(find.text('All years'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '20');
      await tester.pump();
      expect(find.text('Enter a four-digit year'), findsOneWidget);
      await tester.tap(find.text('All years'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a four-digit year'), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(AttachmentExportDialog), findsNothing);
      expect(tester.takeException(), isNull);
    }
  }, skip: !kIsWeb);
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
