import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

// Logs a nutrition or calorie entry to Firestore via a Firebase Function.
Future<void> logEntryToFirebase({
  required String userId,
  required DateTime date,
  required Map entryData,
  FirebaseFunctions? functions,
}) async {
  final String dateStr =
      "${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}";

  final callable = (functions ?? FirebaseFunctions.instance).httpsCallable(
    'addEntryLog',
  );

  // Let the caller handle failures; completion means the save succeeded.
  await callable.call({
    'userId': userId,
    'dateString': dateStr,
    'entryData': entryData,
  });
}

// Adds or updates extra calories burned for a given date.
Future<void> logCalsOutToFirebase({
  required String userId,
  required DateTime date,
  required int extraCals,
  FirebaseFirestore? firestore,
}) async {
  if (extraCals < 0) {
    throw ArgumentError.value(extraCals, 'extraCals', 'Must be 0 or more');
  }
  final dateKey = date.toIso8601String().split('T').first;
  final db = firestore ?? FirebaseFirestore.instance;
  final docRef = db
      .collection('users')
      .doc(userId)
      .collection('dailyLogs')
      .doc(dateKey);

  // Firestore retries with a fresh snapshot if another save changes this day.
  await db.runTransaction((transaction) async {
    final snapshot = await transaction.get(docRef);
    if (!snapshot.exists) {
      transaction.set(docRef, {
        'whoop_cals': 0,
        'extra_cals': extraCals,
        'calories_out': extraCals,
        'calories_in': 0,
        'net_calories': 0,
        'protein': 0,
        'carbs': 0,
        'fat': 0,
        'meals': [],
        'date': dateKey,
      });
    } else {
      final int whoopCalories = snapshot.data()?['whoop_cals'] ?? 0;
      transaction.update(docRef, {
        'extra_cals': extraCals,
        'calories_out': whoopCalories + extraCals,
      });
    }
  });
}

// Logs a weight entry to Firestore via a Firebase Function.
Future<void> logWeightToFirebase({
  required String userId,
  required DateTime date,
  required double weight,
}) async {
  final String dateStr =
      "${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}";

  final HttpsCallable callable = FirebaseFunctions.instance.httpsCallable(
    'addWeightLog',
  );

  await callable.call({
    'userId': userId,
    'dateString': dateStr,
    'weight': weight,
  });
}
