import 'package:caltrac/screens/log_screen.dart';
import 'package:caltrac/services/calorie_log_parser.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const nutrition = {'calories': 200, 'protein': 30, 'carbs': 5, 'fat': 7};

class FakeResult<T> extends Fake implements HttpsCallableResult<T> {
  FakeResult(this.data);
  @override
  final T data;
}

class FakeCallable extends Fake implements HttpsCallable {
  FakeCallable(this.respond);
  final Future<dynamic> Function(dynamic) respond;
  int calls = 0;
  dynamic parameters;

  @override
  Future<HttpsCallableResult<T>> call<T>([dynamic parameters]) async {
    calls++;
    this.parameters = parameters;
    return FakeResult<T>(await respond(parameters) as T);
  }
}

class FakeFunctions extends Fake implements FirebaseFunctions {
  FakeFunctions(this.callable);
  final FakeCallable callable;
  @override
  HttpsCallable httpsCallable(String name, {HttpsCallableOptions? options}) {
    expect(name, 'parseNutrition');
    expect(options!.timeout, const Duration(seconds: 60));
    return callable;
  }
}

NutritionParser parserFor(FakeCallable callable) =>
    NutritionParser(functions: FakeFunctions(callable));

void main() {
  test(
    'uses the authenticated callable and sends only the food description',
    () async {
      final callable = FakeCallable((_) async => nutrition);
      expect(await parserFor(callable).parse('  Chicken breast  '), nutrition);
      expect(callable.parameters, {'input': 'Chicken breast'});
      expect(callable.calls, 1);
    },
  );

  test('blank or oversized inputs fail without a callable request', () async {
    final callable = FakeCallable((_) async => nutrition);
    for (final input in ['', '  ', 'x' * 2001]) {
      await expectLater(
        parserFor(callable).parse(input),
        throwsA(isA<NutritionParseException>()),
      );
    }
    expect(callable.calls, 0);
  });

  test('explicit zeros and maximum-length descriptions remain valid', () async {
    const zeros = {'calories': 0, 'protein': 0, 'carbs': 0, 'fat': 0};
    final callable = FakeCallable((_) async => zeros);
    expect(await parserFor(callable).parse('x' * 2000), zeros);
  });

  test('finite nonnegative decimals round to whole numbers', () async {
    final callable = FakeCallable(
      (_) async => {'calories': 200.6, 'protein': 30.4, 'carbs': 5.5, 'fat': 0},
    );
    expect(await parserFor(callable).parse('Chicken'), {
      'calories': 201,
      'protein': 30,
      'carbs': 6,
      'fat': 0,
    });
  });

  test(
    'every field is required and invalid numeric values are rejected',
    () async {
      for (final field in nutrition.keys) {
        for (final invalid in [
          null,
          true,
          false,
          -1,
          -0.1,
          '200',
          [],
          {},
          double.nan,
          double.infinity,
          1e100,
        ]) {
          final callable = FakeCallable(
            (_) async => <String, dynamic>{...nutrition, field: invalid},
          );
          await expectLater(
            parserFor(callable).parse('Chicken'),
            throwsA(isA<NutritionParseException>()),
          );
        }
        final incomplete = Map.of(nutrition)..remove(field);
        await expectLater(
          parserFor(FakeCallable((_) async => incomplete)).parse('Chicken'),
          throwsA(isA<NutritionParseException>()),
        );
      }
    },
  );

  test('non-object callable results are rejected', () async {
    for (final value in [null, [], 'invalid', 200]) {
      await expectLater(
        parserFor(FakeCallable((_) async => value)).parse('Chicken'),
        throwsA(isA<NutritionParseException>()),
      );
    }
  });

  final errorCases = [
    (
      'failed-precondition',
      'credit_balance_exhausted',
      'Nutrition service is out of API credits. Check OpenAI API billing.',
    ),
    (
      'failed-precondition',
      'api_quota',
      'Nutrition service billing or usage limit reached. Check OpenAI API billing and limits.',
    ),
    (
      'failed-precondition',
      'service_configuration',
      'Nutrition service is not configured. Contact the app owner.',
    ),
    (
      'resource-exhausted',
      'rate_limit',
      'Nutrition service is busy. Wait briefly and try again.',
    ),
    ('unauthenticated', null, 'Sign in again to estimate nutrition.'),
    ('permission-denied', null, 'This account cannot estimate nutrition.'),
    (
      'deadline-exceeded',
      null,
      'Nutrition request timed out. Please try again.',
    ),
    ('data-loss', null, 'Could not read nutrition data. Please try again.'),
    (
      'unavailable',
      null,
      'Nutrition service is unavailable. Please try again later.',
    ),
  ];
  for (final (code, reason, message) in errorCases) {
    test(
      '$code/$reason produces a safe UI message without automatic retries',
      () async {
        final callable = FakeCallable(
          (_) async => throw FirebaseFunctionsException(
            code: code,
            message: 'raw provider details',
            details: reason == null ? null : {'reason': reason},
          ),
        );
        await expectLater(
          parserFor(callable).parse('Chicken'),
          throwsA(predicate((error) => error.toString() == message)),
        );
        expect(callable.calls, 1);
      },
    );
  }

  for (final failure in [
    'invalid response',
    'exhausted credits',
    'rate limit',
  ]) {
    testWidgets(
      '$failure keeps food input and allows retry without a premature save',
      (tester) async {
        var calls = 0;
        final callable = FakeCallable((_) async {
          if (++calls == 1) {
            if (failure == 'invalid response') return {'calories': 200};
            throw FirebaseFunctionsException(
              code: failure == 'exhausted credits'
                  ? 'failed-precondition'
                  : 'resource-exhausted',
              message: 'raw provider details',
              details: {
                'reason': failure == 'exhausted credits'
                    ? 'credit_balance_exhausted'
                    : 'rate_limit',
              },
            );
          }
          return nutrition;
        });
        var saves = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: LogScreen(
              parseNutrition: parserFor(callable).parse,
              saveEntry:
                  ({required userId, required date, required entryData}) async {
                    saves++;
                    expect(Map.of(entryData)..remove('id'), {
                      'input': 'Chicken breast',
                      ...nutrition,
                    });
                  },
              entriesWidget: const SizedBox.shrink(),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField).first, 'Chicken breast');
        await tester.enterText(find.byType(TextField).last, '2026-11-30');
        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('Entry saved ✅'), findsNothing);
        expect(saves, 0);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          'Chicken breast',
        );
        expect(
          tester
              .widget<TextField>(find.byType(TextField).last)
              .controller!
              .text,
          '2026-11-30',
        );
        final message = failure == 'exhausted credits'
            ? 'Nutrition service is out of API credits. Check OpenAI API billing.'
            : failure == 'rate limit'
            ? 'Nutrition service is busy. Wait briefly and try again.'
            : 'Could not read nutrition data. Please try again.';
        expect(find.text('Error: $message'), findsOneWidget);

        await tester.tap(find.byType(FloatingActionButton));
        await tester.pumpAndSettle();
        expect(find.text('Confirm Entry'), findsOneWidget);
        await tester.tap(find.text('Submit'));
        await tester.pumpAndSettle();
        expect(calls, 2);
        expect(saves, 1);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).first)
              .controller!
              .text,
          isEmpty,
        );
      },
    );
  }

  testWidgets('valid zero nutrition still reaches confirmation', (
    tester,
  ) async {
    const zeros = {'calories': 0, 'protein': 0, 'carbs': 0, 'fat': 0};
    final callable = FakeCallable((_) async => zeros);
    await tester.pumpWidget(
      MaterialApp(
        home: LogScreen(
          parseNutrition: parserFor(callable).parse,
          entriesWidget: const SizedBox.shrink(),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField).first, 'Water');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Confirm Entry'), findsOneWidget);
    expect(find.text('Calories: 0 kcal'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });
}
