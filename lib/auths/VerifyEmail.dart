import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

class VerifyEmailPage extends StatefulWidget {
  final String? email;
  const VerifyEmailPage({super.key, this.email});

  @override
  State<VerifyEmailPage> createState() => _VerifyEmailPageState();
}

class _VerifyEmailPageState extends State<VerifyEmailPage> {
  bool _sending = false;
  bool _cooldown = false;
  int _secondsLeft = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _sendVerification() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    setState(() {
      _sending = true;
    });
    try {
      await user.sendEmailVerification();
      _startCooldown(45); // chill for 45s to avoid spam
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Verification email sent. Check your inbox/spam.')),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_mapAuthError(e))),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _startCooldown(int seconds) {
    setState(() {
      _cooldown = true;
      _secondsLeft = seconds;
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() {
        _secondsLeft--;
        if (_secondsLeft <= 0) {
          _cooldown = false;
          t.cancel();
        }
      });
    });
  }

  Future<void> _reloadAndCheck() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await user.reload();
    // AuthGate uses userChanges(); after reload(), it will rebuild automatically if verified.
    if (!mounted) return;
    if (FirebaseAuth.instance.currentUser?.emailVerified == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Email verified. Nice.')),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Not verified yet—check your inbox then tap again.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final email = widget.email ?? '(your email)';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Verify your email'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: () async => FirebaseAuth.instance.signOut(),
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: const [
                        Icon(Icons.mark_email_read_outlined, size: 28, color: Color(0xFF0D1D50)),
                        SizedBox(width: 8),
                        Text('Confirm your email',
                            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'We sent a verification link to:\n$email',
                      style: const TextStyle(height: 1.3),
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: (_sending || _cooldown) ? null : _sendVerification,
                      icon: _sending
                          ? const SizedBox(
                          width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.email_outlined),
                      label: Text(_cooldown ? 'Resend in $_secondsLeft s' : 'Resend verification email'),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _reloadAndCheck,
                      icon: const Icon(Icons.refresh),
                      label: const Text("I've verified, refresh status"),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Tips:\n• Open your mailbox (check Spam/Promotions too).\n'
                          '• Click the link, then come back and tap “refresh status”.\n'
                          '• If you mistyped your email, sign out and create a new account.',
                      style: TextStyle(fontSize: 12.5, color: Colors.black87),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _mapAuthError(FirebaseAuthException e) {
  switch (e.code) {
    case 'too-many-requests':
      return 'Too many requests. Try again later.';
    case 'network-request-failed':
      return 'Network error. Check your connection.';
    default:
      return 'Error: ${e.message}';
  }
}
