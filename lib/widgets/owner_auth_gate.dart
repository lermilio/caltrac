import 'package:caltrac/screens/sign_in_screen.dart';
import 'package:caltrac/services/owner_account.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class OwnerAuthGate extends StatefulWidget {
  const OwnerAuthGate({super.key, this.auth, required this.builder});

  final FirebaseAuth? auth;
  final WidgetBuilder builder;

  @override
  State<OwnerAuthGate> createState() => _OwnerAuthGateState();
}

class _OwnerAuthGateState extends State<OwnerAuthGate> {
  late final FirebaseAuth _auth;
  late final Stream<User?> _session;
  bool _signingOut = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _auth = widget.auth ?? FirebaseAuth.instance;
    // Firebase restores the device session; no password is stored by this app.
    _session = _auth.authStateChanges();
  }

  Future<void> _signOut() async {
    setState(() {
      _signingOut = true;
      _error = null;
    });
    try {
      await _auth.signOut();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not sign out. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _signingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _session,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Scaffold(
            body: Center(
              child: Text(
                'Could not check sign-in status. Please restart CalTrac.',
              ),
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        final user = snapshot.data;
        if (user == null) {
          return SignInScreen(
            signIn: (email, password) async {
              await _auth.signInWithEmailAndPassword(
                email: email,
                password: password,
              );
            },
          );
        }
        if (user.uid != ownerAuthUid) {
          return Scaffold(
            body: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('This account does not have access to CalTrac.'),
                  if (_error != null) Text(_error!),
                  TextButton(
                    onPressed: _signingOut ? null : _signOut,
                    child: const Text('Use another account'),
                  ),
                ],
              ),
            ),
          );
        }
        // Data screens are constructed only after the owner is authenticated.
        return widget.builder(context);
      },
    );
  }
}
