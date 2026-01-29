import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../main.dart';
import '../screens/ecopoints_screen.dart';
import 'LoginPage.dart';
import 'RegisterPage.dart';
import 'VerifyEmail.dart';


class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    // userChanges() also fires on profile updates like emailVerified after reload()
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.userChanges(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Center(child: CircularProgressIndicator()));
        }

        final user = snap.data;

        // Not signed in → show Login (with link to Register)
        if (user == null) {
          return LoginPage(
            onRegisterTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => RegisterPage(
                    onLoginTap: () => Navigator.of(context).pop(),
                  ),
                ),
              );
            },
          );
        }

        // Signed in but using email/password and NOT verified → verify screen
        final usesEmailPassword = user.providerData.any((p) => p.providerId == 'password');
        if (usesEmailPassword && !(user.emailVerified)) {
          return VerifyEmailPage(email: user.email);
        }

        // Signed in & verified (or non-password provider) → home
        return EcoPointsHome();
      },
    );
  }
}
