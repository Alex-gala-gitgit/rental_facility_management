import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as images;
import 'package:rental_facility_management/main.dart' as app;

void main() {
  testWidgets('tenant opens an approved receipt PNG after a fresh login',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 660));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final requests = <String>[];
    final bytes = images.encodePng(images.Image(width: 120, height: 480));
    final store = app.RentalStore(tenantSlipLoader: (id) async {
      requests.add(id);
      return (name: 'IMG_2568.png', bytes: Uint8List.fromList(bytes));
    })..loginAs(app.UserRole.tenant);
    final bill = store.bills.first
      ..status = app.PaymentStatus.approved
      ..slipFileName = 'IMG_2568.png'
      ..slipBytes = null;
    await tester.pumpWidget(app.RentalStoreScope(
      store: store,
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: app.TenantReceiptHistoryCard(
              bill: bill,
              expanded: true,
              onExpansionChanged: (_) {},
            ),
          ),
        ),
      ),
    ));
    await tester.ensureVisible(find.byIcon(Icons.image_outlined));
    await tester.tap(find.byIcon(Icons.image_outlined));
    await tester.pumpAndSettle();
    expect(requests, ['INV-${bill.id.toUpperCase()}']);
    expect(bill.status, app.PaymentStatus.approved);
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.byType(Image)), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('missing JPG bytes load before preview; failure can retry', (tester) async {
    final bill = app.MonthlyBill(id: 'test', facilityId: 'facility',
      tenantId: 'tenant', month: DateTime(2026, 10), rentAmount: 0,
      electricityAmount: 0, waterAmount: 0, internetAmount: 0,
      slipFileName: 'proof.JPG ');
    final first = Completer<bool>();
    var calls = 0;
    await tester.pumpWidget(app.RentalStoreScope(store: app.RentalStore(),
      child: MaterialApp(home: Builder(builder: (context) =>
      TextButton(onPressed: () => app.showPaymentSlipAttachmentDialog(context, bill,
        loadAttachment: () async {
          if (++calls == 1) return first.future;
          bill.slipBytes = Uint8List.fromList(images.encodeJpg(images.Image(width: 2, height: 2)));
          return true;
        }), child: const Text('Open'))))));
    await tester.tap(find.text('Open'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    first.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.picture_as_pdf_rounded), findsNothing);
    expect(calls, 2);
  });
}
