import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rental_facility_management/main.dart';

void main() {
  testWidgets('owner can change just the phone on an incomplete tenant profile',
      (tester) async {
    final store = RentalStore(now: DateTime(2026, 7, 18));
    store.loginAs(UserRole.owner);
    store.appLanguage = AppLanguage.chinese;
    final tenancy = store.tenancies.first;
    final tenant = store.userFor(tenancy.tenantId)..email = '';
    final originalPhone = tenant.phoneNumber;
    final originalAddress = tenant.originAddress;
    await tester.binding.setSurfaceSize(const Size(390, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      RentalStoreScope(
        store: store,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    showEditTenantProfileDialog(context, tenant, tenancy),
                child: const Text('Edit tenant'),
              ),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    await tap('Edit tenant');
    final phone = find.widgetWithText(TextField, originalPhone);
    await tester.ensureVisible(phone);
    const save = '保存更改';
    await tester.enterText(phone, '123');
    await tap(save);
    expect(find.text(save), findsOneWidget);
    expect(tenant.phoneNumber, originalPhone);
    const replacement = '+601123456789';
    await tester.enterText(find.widgetWithText(TextField, '123'), replacement);
    await tap(save);
    expect(find.text(save), findsNWidgets(2));
    await tap('Cancel');
    expect(tenant.phoneNumber, originalPhone);
    await tap(save);
    await tap(save);
    expect(tenant.email, isEmpty);
    expect(tenant.originAddress, originalAddress);
    expect(tenant.phoneNumber, replacement);
    final users = store.exportSnapshot()['users'] as List;
    expect(users.singleWhere((u) => u['id'] == tenant.id)['phoneNumber'],
        replacement);
    await tap('Edit tenant');
    expect(find.widgetWithText(TextField, replacement), findsOneWidget);
  });
}
