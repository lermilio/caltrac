import 'dart:async';

import 'package:caltrac/screens/weight_screen.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const successMessage = 'Weight logged successfully ✅';

Future<void> openForm(
  WidgetTester tester,
  WeightEntrySaver save, {
  Future<List<Map<String, dynamic>>> Function()? loadWeights,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: WeightScreen(
        saveWeight: save,
        loadWeights: loadWeights ?? () async => [],
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).first, '170.5');
  await tester.enterText(find.byType(TextField).last, '2026-11-30');
}

String weightInput(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField).first).controller!.text;

void main() {
  for (final input in ['-1', '0', 'NaN', 'Infinity', '1e309', 'ABCD']) {
    testWidgets('invalid weight $input is rejected before saving', (
      tester,
    ) async {
      var saves = 0;
      await openForm(tester, ({
        required userId,
        required date,
        required weight,
      }) async {
        saves++;
      });
      await tester.enterText(find.byType(TextField).first, input);
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(saves, 0);
      expect(
        find.text('Weight must be a number greater than 0'),
        findsOneWidget,
      );
      expect(weightInput(tester), input);
      expect(find.text('Saving…'), findsNothing);
    });
  }

  testWidgets('an impossible weight date is rejected before saving', (
    tester,
  ) async {
    var saves = 0;
    await openForm(tester, ({
      required userId,
      required date,
      required weight,
    }) async {
      saves++;
    });
    await tester.enterText(find.byType(TextField).last, '2026-02-30');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(saves, 0);
    expect(
      find.text('Enter a valid date in YYYY-MM-DD format'),
      findsOneWidget,
    );
    expect(weightInput(tester), '170.5');
  });

  testWidgets('repeated taps send one save and success refreshes history', (
    tester,
  ) async {
    final pending = Completer<void>();
    var saves = 0;
    var loads = 0;
    await openForm(
      tester,
      ({required userId, required date, required weight}) {
        expect(date, DateTime(2026, 11, 30));
        expect(weight, 170.5);
        saves++;
        return pending.future;
      },
      loadWeights: () async => ++loads == 1
          ? []
          : [
              {'id': '2026-11-30', 'weight': 170.5},
            ],
    );

    // Both taps arrive before the button rebuilds as disabled.
    await tester.tap(find.byType(FloatingActionButton));
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pump();
    expect(saves, 1);
    expect(loads, 1);
    expect(find.text('Saving…'), findsOneWidget);
    expect(find.text(successMessage), findsNothing);
    expect(weightInput(tester), '170.5');
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .onPressed,
      isNull,
    );
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.enabled, isFalse);
    }
    await tester.tap(find.byType(FloatingActionButton));
    expect(saves, 1);

    pending.complete();
    await tester.pumpAndSettle();
    expect(find.text(successMessage), findsOneWidget);
    expect(find.text('Saving…'), findsNothing);
    expect(weightInput(tester), isEmpty);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '2026-11-30',
    );
    expect(loads, 2);
    expect(find.text('170.5 lbs'), findsOneWidget);
    expect(
      tester
          .widget<FloatingActionButton>(find.byType(FloatingActionButton))
          .onPressed,
      isNotNull,
    );
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.enabled, isTrue);
    }
  });

  for (final duplicate in [false, true]) {
    testWidgets(
      '${duplicate ? 'duplicate date' : 'save failure'} preserves input and allows retry',
      (tester) async {
        final pending = Completer<void>();
        var saves = 0;
        var loads = 0;
        await openForm(
          tester,
          ({required userId, required date, required weight}) {
            saves++;
            return saves == 1 ? pending.future : Future<void>.value();
          },
          loadWeights: () async {
            loads++;
            return [];
          },
        );
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pump();
        pending.completeError(
          duplicate
              ? FirebaseFunctionsException(
                  code: 'already-exists',
                  message: 'A weight entry already exists for this date',
                )
              : StateError('Save failed'),
        );
        await tester.pumpAndSettle();
        expect(
          duplicate
              ? find.text('⚠️ Weight already logged for that date')
              : find.textContaining('Save failed'),
          findsOneWidget,
        );
        expect(find.text(successMessage), findsNothing);
        expect(find.text('Saving…'), findsNothing);
        expect(weightInput(tester), '170.5');
        expect(
          tester
              .widget<TextField>(find.byType(TextField).last)
              .controller!
              .text,
          '2026-11-30',
        );
        expect(loads, 1);
        for (final field in tester.widgetList<TextField>(
          find.byType(TextField),
        )) {
          expect(field.enabled, isTrue);
        }
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(saves, 2);
        expect(loads, 2);
        expect(weightInput(tester), isEmpty);
      },
    );
  }

  for (final outcome in ['success', 'duplicate', 'failure']) {
    testWidgets('leaving during a save safely handles $outcome', (
      tester,
    ) async {
      final pending = Completer<void>();
      await openForm(
        tester,
        ({required userId, required date, required weight}) => pending.future,
      );
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump();
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      if (outcome == 'success') {
        pending.complete();
      } else {
        pending.completeError(
          outcome == 'duplicate'
              ? FirebaseFunctionsException(
                  code: 'already-exists',
                  message: 'A weight entry already exists for this date',
                )
              : StateError('Save failed'),
        );
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  testWidgets('invalid input does not save or leave the form disabled', (
    tester,
  ) async {
    var saves = 0;
    await openForm(tester, ({
      required userId,
      required date,
      required weight,
    }) async {
      saves++;
    });
    await tester.enterText(find.byType(TextField).first, '');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(saves, 0);
    expect(find.text('Please fill in both fields'), findsOneWidget);
    expect(find.text('Saving…'), findsNothing);
    await tester.enterText(find.byType(TextField).first, '170.5');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(saves, 1);
    expect(weightInput(tester), isEmpty);
  });
}
