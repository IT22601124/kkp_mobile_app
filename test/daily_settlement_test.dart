import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:kkp_rep_mobile_app/provider/sales_provider.dart';
import 'package:kkp_rep_mobile_app/screens/end_of_day_screen.dart';

class SettlementProvider extends SalesProvider {
  Map<String, dynamic>? response;
  SettlementProvider(this.response);

  @override
  Future<Map<String, dynamic>?> getDailySettlement() async => response;
}

Map<String, dynamic> sheet() => {
  'date': '2026-10-25',
  'status': 'SUBMITTED',
  'is_saved': false,
  'shops_visited_count': 2,
  'total_sales_value': 400,
  'total_cash_collected': 125.5,
  'total_cheques_collected': 20,
  'total_online_collected': 30,
  'total_credit_issued': 224.5,
  'total_credit_collected': 50,
  'ending_shop_credit': 500,
  'items_matrix': <dynamic>[],
};

void main() {
  Future<void> render(WidgetTester tester, SettlementProvider provider) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ChangeNotifierProvider<SalesProvider>.value(
        value: provider,
        child: MaterialApp(home: EndOfDayScreen(onEndTripSuccess: () {})),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'failed or incomplete totals are hidden and submission disabled',
    (tester) async {
      final provider = SettlementProvider(null);
      await render(tester, provider);
      expect(
        find.text('Unable to load settlement values. Please retry.'),
        findsOneWidget,
      );
      expect(find.textContaining('LKR '), findsNothing);
      expect(
        tester
            .widget<ElevatedButton>(
              find.byWidgetPredicate((widget) => widget is ElevatedButton),
            )
            .onPressed,
        isNull,
      );

      provider.response = {...sheet()}..remove('total_cash_collected');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.textContaining('LKR '), findsNothing);

      provider.response = sheet();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('LKR 125.50'), findsOneWidget);
      expect(find.text('LKR 175.50'), findsOneWidget);
      expect(find.text('SUBMITTED\nLive values'), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(
              find.byWidgetPredicate((widget) => widget is ElevatedButton),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'approved snapshot displays its status and prevents resubmission',
    (tester) async {
      await render(
        tester,
        SettlementProvider({
          ...sheet(),
          'status': 'APPROVED',
          'is_saved': true,
        }),
      );
      expect(find.text('APPROVED\nSaved snapshot'), findsOneWidget);
      expect(find.text('LKR 500.00'), findsOneWidget);
      expect(
        tester
            .widget<ElevatedButton>(
              find.byWidgetPredicate((widget) => widget is ElevatedButton),
            )
            .onPressed,
        isNull,
      );
    },
  );
}
