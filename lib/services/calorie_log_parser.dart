import 'package:cloud_functions/cloud_functions.dart';

class NutritionParseException implements Exception {
  const NutritionParseException([
    this.message = 'Could not read nutrition data. Please try again.',
  ]);

  final String message;

  @override
  String toString() => message;
}

// The backend owns the OpenAI request and key. The client validates its result
// before showing the existing food confirmation dialog.
class NutritionParser {
  NutritionParser({FirebaseFunctions? functions}) : _functions = functions;

  final FirebaseFunctions? _functions;

  Future<Map<String, int>> parse(String userInput) async {
    final input = userInput.trim();
    if (input.isEmpty || input.length > 2000) {
      throw const NutritionParseException(
        'Enter a food description of 1–2000 characters.',
      );
    }
    late final dynamic values;
    try {
      final callable = (_functions ?? FirebaseFunctions.instance).httpsCallable(
        'parseNutrition',
        options: HttpsCallableOptions(timeout: const Duration(seconds: 60)),
      );
      values = (await callable.call({'input': input})).data;
    } on FirebaseFunctionsException catch (error) {
      final details = error.details;
      final reason = details is Map ? details['reason'] : null;
      final message = switch (error.code) {
        'failed-precondition' when reason == 'credit_balance_exhausted' =>
          'Nutrition service is out of API credits. Check OpenAI API billing.',
        'failed-precondition' when reason == 'api_quota' =>
          'Nutrition service billing or usage limit reached. Check OpenAI API billing and limits.',
        'failed-precondition' =>
          'Nutrition service is not configured. Contact the app owner.',
        'resource-exhausted' =>
          'Nutrition service is busy. Wait briefly and try again.',
        'unauthenticated' => 'Sign in again to estimate nutrition.',
        'permission-denied' => 'This account cannot estimate nutrition.',
        'deadline-exceeded' => 'Nutrition request timed out. Please try again.',
        'data-loss' => 'Could not read nutrition data. Please try again.',
        _ => 'Nutrition service is unavailable. Please try again later.',
      };
      throw NutritionParseException(message);
    }
    if (values is! Map) throw const NutritionParseException();
    final nutrition = <String, int>{};
    for (final field in ['calories', 'protein', 'carbs', 'fat']) {
      final value = values[field];
      if (value is! num ||
          !value.isFinite ||
          value < 0 ||
          value > 9007199254740991) {
        throw const NutritionParseException();
      }
      nutrition[field] = value.round();
    }
    return nutrition;
  }
}
