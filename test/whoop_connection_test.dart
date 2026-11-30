import 'dart:async';

import 'package:caltrac/screens/dailyprogress_screen.dart';
import 'package:caltrac/screens/monthlyprogress_screen.dart';
import 'package:caltrac/screens/weeklyprogress_screen.dart';
import 'package:caltrac/services/whoop_connection.dart' as whoop;
import 'package:caltrac/widgets/progress_widget.dart';
import 'package:caltrac/widgets/refreshing_summary.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const disconnectedMessage =
    'WHOOP disconnected. Automatic calorie updates are off.';

Map<String, dynamic> totals(int caloriesOut) => {
  'calories_in': 2500,
  'calories_out': caloriesOut,
  'protein': 30,
  'carbs': 50,
  'fat': 10,
};

Finder get netCard => find.byWidgetPredicate(
  (widget) =>
      widget is ProgressWidget &&
      [
        'Net Calories',
        'Week Caloric Net',
        'Monthly Caloric Net',
      ].contains(widget.title),
);

void main() {
  for (final period in ['day', 'week', 'month']) {
    Future<void> open(
      WidgetTester tester,
      Future<Map<String, dynamic>> Function() load,
      Future<void> Function() refresh,
    ) async {
      final date = DateTime(2026, 1, 12);
      final Widget screen;
      // Omit whoopConnected to exercise each screen's actual default switch.
      if (period == 'day') {
        screen = DailyProgressScreen(
          initialDate: date,
          loadSummary: (_) => load(),
          refreshWhoop: (_) => refresh(),
        );
      } else if (period == 'week') {
        screen = WeeklyProgressScreen(
          initialDate: date,
          loadSummary: (_) => load(),
          refreshWhoop: (_) => refresh(),
        );
      } else {
        screen = MonthlyProgressScreen(
          initialDate: date,
          loadSummary: (_) => load(),
          refreshWhoop: (_) => refresh(),
        );
      }
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: screen)));
      await tester.pump();
    }

    testWidgets(
      '$period: disconnected default reads saved totals without WHOOP',
      (tester) async {
        expect(whoop.whoopConnected, isFalse);
        var reads = 0;
        var refreshes = 0;
        await open(tester, () async {
          reads++;
          return totals(2000);
        }, () async => refreshes++);
        await tester.pumpAndSettle();
        expect(reads, 1);
        expect(refreshes, 0);
        expect(tester.widget<ProgressWidget>(netCard).data, 500);
        expect(find.text(disconnectedMessage), findsOneWidget);
        expect(find.text('Refresh complete.'), findsNothing);
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(find.text('Retry'), findsNothing);

        await tester.tap(find.byIcon(Icons.arrow_forward));
        await tester.pumpAndSettle();
        expect(reads, 2);
        expect(refreshes, 0);
        expect(tester.widget<ProgressWidget>(netCard).data, 500);
      },
    );

    testWidgets(
      '$period: disconnected database failure can retry without WHOOP',
      (tester) async {
        var reads = 0;
        var refreshes = 0;
        await open(tester, () async {
          if (++reads == 1) throw StateError('Database unavailable');
          return totals(2000);
        }, () async => refreshes++);
        await tester.pumpAndSettle();
        expect(find.text('Could not load saved totals.'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('Retry'), findsOneWidget);
        expect(refreshes, 0);

        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(reads, 2);
        expect(refreshes, 0);
        expect(tester.widget<ProgressWidget>(netCard).data, 500);
        expect(find.text('Retry'), findsNothing);
        expect(find.text(disconnectedMessage), findsOneWidget);
      },
    );

    testWidgets('$period: disconnected loading waits only for the saved read', (
      tester,
    ) async {
      final pending = Completer<Map<String, dynamic>>();
      var refreshes = 0;
      await open(tester, () => pending.future, () async => refreshes++);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(refreshes, 0);
      pending.complete(totals(2000));
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.widget<ProgressWidget>(netCard).data, 500);
      expect(refreshes, 0);
    });
  }

  testWidgets('connecting starts a refresh and replaces saved totals', (
    tester,
  ) async {
    var connected = false;
    var reads = 0;
    var refreshes = 0;
    late StateSetter setParentState;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setParentState = setState;
            return RefreshingSummary(
              period: DateTime(2026, 1, 12),
              whoopConnected: connected,
              loadSummary: () async => totals(2000 + ++reads * 100),
              refreshWhoop: () async => refreshes++,
              builder: (data) => Text('Saved out: ${data['calories_out']}'),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(refreshes, 0);
    expect(find.text(disconnectedMessage), findsOneWidget);
    setParentState(() => connected = true);
    await tester.pumpAndSettle();
    expect(reads, 3);
    expect(refreshes, 1);
    expect(find.text('Saved out: 2300'), findsOneWidget);
    expect(find.text('Refresh complete.'), findsOneWidget);
    expect(find.text(disconnectedMessage), findsNothing);
  });

  testWidgets('disconnecting ignores an older pending refresh failure', (
    tester,
  ) async {
    var connected = true;
    var reads = 0;
    final refresh = Completer<void>();
    late StateSetter setParentState;
    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            setParentState = setState;
            return RefreshingSummary(
              period: DateTime(2026, 1, 12),
              whoopConnected: connected,
              loadSummary: () async => totals(++reads == 1 ? 2000 : 2200),
              refreshWhoop: () => refresh.future,
              builder: (data) => Text('Saved out: ${data['calories_out']}'),
            );
          },
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    setParentState(() => connected = false);
    await tester.pumpAndSettle();
    expect(find.text('Saved out: 2200'), findsOneWidget);
    expect(find.text(disconnectedMessage), findsOneWidget);
    refresh.completeError(StateError('Old connection expired'));
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(find.text('Saved out: 2200'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
