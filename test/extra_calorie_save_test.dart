// Firestore marks references and snapshots sealed. These test-only fakes
// replace the SDK boundary without adding a dependency or using a live project.
// ignore_for_file: subtype_of_sealed_class

import 'package:caltrac/services/firebase_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

// Substitute only Firestore's transaction boundary. The retry test explicitly
// models Firestore rerunning the callback after another writer commits.
class MemoryFirestore extends Fake implements FirebaseFirestore {
  MemoryFirestore({this.document, this.concurrentDocument});
  Map<String, dynamic>? document;
  Map<String, dynamic>? concurrentDocument;
  int attempts = 0;
  Object? error;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      MemoryCollection(path);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    if (error != null) throw error!;
    var transaction = MemoryTransaction(document);
    attempts++;
    var result = await transactionHandler(transaction);
    if (concurrentDocument != null) {
      document = Map.of(concurrentDocument!);
      concurrentDocument = null;
      transaction = MemoryTransaction(document);
      attempts++;
      result = await transactionHandler(transaction);
    }
    document = transaction.pending;
    return result;
  }
}

class MemoryCollection extends Fake
    implements CollectionReference<Map<String, dynamic>> {
  MemoryCollection(this.path);
  @override
  final String path;
  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) =>
      MemoryDocument('${this.path}/$path');
}

class MemoryDocument extends Fake
    implements DocumentReference<Map<String, dynamic>> {
  MemoryDocument(this.path);
  @override
  final String path;
  @override
  CollectionReference<Map<String, dynamic>> collection(String path) =>
      MemoryCollection('${this.path}/$path');
}

class MemorySnapshot<T> extends Fake implements DocumentSnapshot<T> {
  MemorySnapshot(this.value);
  final T? value;
  @override
  bool get exists => value != null;
  @override
  T? data() => value;
}

class MemoryTransaction extends Fake implements Transaction {
  MemoryTransaction(this.document);
  final Map<String, dynamic>? document;
  Map<String, dynamic>? pending;

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> reference,
  ) async {
    expect(reference.path, 'users/test-user/dailyLogs/2026-11-30');
    return MemorySnapshot<T>(document == null ? null : Map.of(document!) as T);
  }

  @override
  Transaction set<T>(
    DocumentReference<T> reference,
    T data, [
    SetOptions? options,
  ]) {
    pending = Map<String, dynamic>.from(data as Map);
    return this;
  }

  @override
  Transaction update(DocumentReference reference, Map<String, dynamic> data) {
    pending = {...document!, ...data};
    return this;
  }
}

Future<void> save(MemoryFirestore db, int extraCals) => logCalsOutToFirebase(
  userId: 'test-user',
  date: DateTime(2026, 11, 30),
  extraCals: extraCals,
  firestore: db,
);

const existing = {
  'date': '2026-11-30',
  'meals': [
    {'id': 'meal', 'input': 'Chicken breast', 'calories': 200},
  ],
  'calories_in': 200,
  'protein': 30,
  'carbs': 5,
  'fat': 7,
  'whoop_cals': 1800,
  'extra_cals': 100,
  'calories_out': 1900,
};

void main() {
  test('first extra-calorie save initializes a usable empty day', () async {
    final db = MemoryFirestore();
    await save(db, 300);
    expect(db.document, {
      'date': '2026-11-30',
      'whoop_cals': 0,
      'extra_cals': 300,
      'calories_out': 300,
      'calories_in': 0,
      'net_calories': 0,
      'protein': 0,
      'carbs': 0,
      'fat': 0,
      'meals': [],
    });
  });

  test(
    'saving replaces extra calories and preserves food and WHOOP values',
    () async {
      final db = MemoryFirestore(document: Map.of(existing));
      await save(db, 300);
      expect(db.document, {
        ...existing,
        'extra_cals': 300,
        'calories_out': 2100,
      });
      await save(db, 300);
      expect(db.document!['calories_out'], 2100); // Repeating is not additive.
      await save(db, 0);
      expect(db.document, {...existing, 'extra_cals': 0, 'calories_out': 1800});
    },
  );

  test(
    'transaction retry preserves a day created after the first read',
    () async {
      final db = MemoryFirestore(concurrentDocument: Map.of(existing));
      await save(db, 300);
      expect(db.attempts, 2);
      expect(db.document, {
        ...existing,
        'extra_cals': 300,
        'calories_out': 2100,
      });
    },
  );

  test('transaction retry uses the latest WHOOP calories', () async {
    final db = MemoryFirestore(
      document: Map.of(existing),
      concurrentDocument: {
        ...existing,
        'whoop_cals': 2000,
        'calories_out': 2100,
      },
    );
    await save(db, 300);
    expect(db.attempts, 2);
    expect(db.document, {
      ...existing,
      'whoop_cals': 2000,
      'extra_cals': 300,
      'calories_out': 2300,
    });
  });

  test('negative calories fail before database work', () async {
    final db = MemoryFirestore(document: Map.of(existing));
    await expectLater(save(db, -1), throwsArgumentError);
    expect(db.attempts, 0);
    expect(db.document, existing);
  });

  test('save failures propagate without changing the day', () async {
    final error = StateError('Database unavailable');
    final db = MemoryFirestore(document: Map.of(existing))..error = error;
    await expectLater(save(db, 300), throwsA(same(error)));
    expect(db.document, existing);
  });
}
