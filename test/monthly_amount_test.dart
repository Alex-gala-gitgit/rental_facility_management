import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rental_facility_management/main.dart';
import 'package:rental_facility_management/rolling_amount.dart';

class _ReportStore extends RentalStore {
  _ReportStore() : super(seedDemoData: false, now: DateTime(2026, 12));

  @override
  List<FinancialBreakdownItem> monthlyCollectionBreakdown(
          int year, int month) =>
      [
        FinancialBreakdownItem(
            label: 'Rent', amount: month == 8 ? 3371.63 : 4218.09)
      ];

  @override
  List<FinancialBreakdownItem> monthlyExpenseBreakdown(int year, int month) =>
      month == 10
          ? []
          : [
              FinancialBreakdownItem(
                  label: 'Loan', amount: month == 8 ? 5469.57 : 2311.13)
            ];
}

void main() {
  testWidgets(
      'tapping a different month rolls both totals and a rapid tap retargets them',
      (tester) async {
    final store = _ReportStore();
    addTearDown(store.dispose);
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(RentalStoreScope(
      store: store,
      child: MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
        child: YearlyFinancialChart(
            year: 2026,
            summaries: store.yearlyFinancialSummary(2026),
            onNextYear: null,
            onPreviousYear: null),
      ))),
    ));
    Future<void> select(int month) async {
      final bounds =
          tester.getRect(find.byKey(const Key('financial_chart_touch_area')));
      await tester.tapAt(Offset(
          bounds.left + 8 + (bounds.width - 16) * (month - 0.5) / 12,
          bounds.center.dy));
      await tester.pump();
    }

    Finder digits(Finder target) => find.descendant(
        of: target, matching: find.byType(FractionalTranslation));
    Finder amount(String label) => find.descendant(
        of: find.byType(RollingAmount), matching: find.text(label));

    await select(8);
    await tester.pumpAndSettle();
    expect(amount('RM 3,371.63'), findsOneWidget);
    expect(amount('RM 5,469.57'), findsOneWidget);
    await select(9);
    await tester.pump(const Duration(milliseconds: 610));
    for (final card in ['monthly_collection_card', 'monthly_expenses_card']) {
      expect(digits(find.byKey(Key(card))), findsWidgets);
    }
    await tester.pump(const Duration(milliseconds: 510));
    expect(digits(find.byType(RollingAmount)), findsWidgets);
    await select(10);
    await tester.pumpAndSettle();
    expect(amount('RM 4,218.09'), findsOneWidget);
    expect(amount('RM 0.00'), findsOneWidget);
    expect(digits(find.byType(RollingAmount)), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion displays the final value immediately',
      (tester) async {
    Future<void> show(double amount) => tester.pumpWidget(MaterialApp(
            home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: RollingAmount(
              amount: amount, format: money, style: const TextStyle()),
        )));
    await show(9.99);
    await show(10000.05);
    expect(find.text('RM 10,000.05'), findsOneWidget);
  });
}
