import 'dart:async';

import 'package:caltrac/main.dart';
import 'package:caltrac/services/owner_account.dart';
import 'package:caltrac/widgets/owner_auth_gate.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class TestUser extends Fake implements User {
  TestUser(this.uid);
  @override
  final String uid;
}

class TestCredential extends Fake implements UserCredential {}

class TestAuth extends Fake implements FirebaseAuth {
  final sessions = StreamController<User?>.broadcast();
  Future<UserCredential> Function()? onSignIn;
  Future<void> Function()? onSignOut;
  int signIns = 0;
  int signOuts = 0;
  String? email;
  String? password;

  @override
  Stream<User?> authStateChanges() => sessions.stream;

  @override
  Future<UserCredential> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    signIns++;
    this.email = email;
    this.password = password;
    if (onSignIn != null) return onSignIn!();
    return TestCredential();
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    if (onSignOut != null) return onSignOut!();
    sessions.add(null);
  }
}

void main() {
  late TestAuth auth;
  var contentBuilds = 0;

  setUp(() {
    auth = TestAuth();
    contentBuilds = 0;
  });
  tearDown(() async {
    await auth.sessions.close();
  });

  Future<void> openGate(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OwnerAuthGate(
          auth: auth,
          builder: (_) {
            contentBuilds++;
            return const Scaffold(body: Text('Owner data screens'));
          },
        ),
      ),
    );
  }

  Future<void> signedOut(WidgetTester tester) async {
    await openGate(tester);
    auth.sessions.add(null);
    await tester.pumpAndSettle();
  }

  Future<void> enterCredentials(WidgetTester tester) async {
    await tester.enterText(
      find.widgetWithText(TextField, 'Email'),
      '  owner@example.test  ',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      ' dummy-password ',
    );
    await tester.tap(find.text('Sign in'));
    await tester.pump();
  }

  testWidgets(
    'waits for session restoration before constructing data screens',
    (tester) async {
      await openGate(tester);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(contentBuilds, 0);
      expect(auth.signIns, 0);
    },
  );

  testWidgets(
    'a restored owner session opens data screens without signing in again',
    (tester) async {
      await openGate(tester);
      auth.sessions.add(TestUser('e2aPtNbtaDSQZVcoRyCI5S49r0h2'));
      await tester.pumpAndSettle();
      expect(find.text('Owner data screens'), findsOneWidget);
      expect(contentBuilds, 1);
      expect(auth.signIns, 0);
      expect(find.text('Sign in'), findsNothing);
    },
  );

  testWidgets('signed-out users see sign-in without loading data', (
    tester,
  ) async {
    await signedOut(tester);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Email'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.widgetWithText(TextField, 'Password'))
          .obscureText,
      isTrue,
    );
    expect(contentBuilds, 0);
  });

  testWidgets(
    'sign-in trims email but preserves password and waits for authenticated session',
    (tester) async {
      await signedOut(tester);
      await enterCredentials(tester);
      expect(auth.email, 'owner@example.test');
      expect(auth.password, ' dummy-password ');
      expect(auth.signIns, 1);
      expect(
        contentBuilds,
        0,
      ); // A completed sign-in call alone is not our gate.
      auth.sessions.add(TestUser(ownerAuthUid));
      await tester.pumpAndSettle();
      expect(find.text('Owner data screens'), findsOneWidget);
    },
  );

  testWidgets('missing credentials are rejected without calling Firebase', (
    tester,
  ) async {
    await signedOut(tester);
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your email and password.'), findsOneWidget);
    expect(auth.signIns, 0);
    expect(contentBuilds, 0);
  });

  testWidgets('invalid credentials show an error and allow another attempt', (
    tester,
  ) async {
    auth.onSignIn = () async =>
        throw FirebaseAuthException(code: 'invalid-credential');
    await signedOut(tester);
    await enterCredentials(tester);
    await tester.pumpAndSettle();
    expect(
      find.text('Could not sign in. Check your email and password.'),
      findsOneWidget,
    );
    expect(contentBuilds, 0);
    auth.onSignIn = () async => TestCredential();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(auth.signIns, 2);
    expect(
      find.text('Could not sign in. Check your email and password.'),
      findsNothing,
    );
  });

  testWidgets('a pending sign-in disables duplicate submissions', (
    tester,
  ) async {
    final pending = Completer<UserCredential>();
    auth.onSignIn = () => pending.future;
    await signedOut(tester);
    await enterCredentials(tester);
    expect(find.text('Signing in…'), findsOneWidget);
    expect(
      tester.widget<ElevatedButton>(find.byType(ElevatedButton)).onPressed,
      isNull,
    );
    pending.complete(TestCredential());
    await tester.pumpAndSettle();
    expect(auth.signIns, 1);
  });

  testWidgets('a different account is blocked and can return to sign-in', (
    tester,
  ) async {
    await openGate(tester);
    auth.sessions.add(TestUser('stranger'));
    await tester.pumpAndSettle();
    expect(
      find.text('This account does not have access to CalTrac.'),
      findsOneWidget,
    );
    expect(contentBuilds, 0);
    await tester.tap(find.text('Use another account'));
    await tester.pumpAndSettle();
    expect(auth.signOuts, 1);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('the legacy data path ID is not an authorized Auth account', (
    tester,
  ) async {
    await openGate(tester);
    auth.sessions.add(TestUser('e2aPNbtabDSQZVcoRyCIS549reh2'));
    await tester.pumpAndSettle();
    expect(
      find.text('This account does not have access to CalTrac.'),
      findsOneWidget,
    );
    expect(contentBuilds, 0);
  });

  testWidgets(
    'failed sign-out keeps other accounts blocked with a retryable message',
    (tester) async {
      auth.onSignOut = () async => throw StateError('Offline');
      await openGate(tester);
      auth.sessions.add(TestUser('stranger'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use another account'));
      await tester.pumpAndSettle();
      expect(
        find.text('Could not sign out. Please try again.'),
        findsOneWidget,
      );
      expect(contentBuilds, 0);
    },
  );

  testWidgets('signing out removes the owner data screens', (tester) async {
    await openGate(tester);
    auth.sessions.add(TestUser(ownerAuthUid));
    await tester.pumpAndSettle();
    auth.sessions.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Owner data screens'), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('a session stream error fails closed', (tester) async {
    await openGate(tester);
    auth.sessions.addError(StateError('Session failure'));
    await tester.pumpAndSettle();
    expect(
      find.text('Could not check sign-in status. Please restart CalTrac.'),
      findsOneWidget,
    );
    expect(contentBuilds, 0);
  });

  testWidgets('the real app does not mount Firestore screens for a non-owner', (
    tester,
  ) async {
    await tester.pumpWidget(CalTracApp(auth: auth));
    auth.sessions.add(TestUser('stranger'));
    await tester.pumpAndSettle();
    expect(
      find.text('This account does not have access to CalTrac.'),
      findsOneWidget,
    );
    expect(find.byType(BottomNavigationBar), findsNothing);
    expect(
      tester.takeException(),
      isNull,
    ); // No default Firebase app is initialized.
  });

  for (final fail in [false, true]) {
    testWidgets(
      'closing sign-in safely handles pending ${fail ? 'failure' : 'success'}',
      (tester) async {
        final pending = Completer<UserCredential>();
        auth.onSignIn = () => pending.future;
        await signedOut(tester);
        await enterCredentials(tester);
        await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
        if (fail) {
          pending.completeError(
            FirebaseAuthException(code: 'invalid-credential'),
          );
        } else {
          pending.complete(TestCredential());
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
