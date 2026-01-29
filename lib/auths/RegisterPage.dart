import 'dart:convert';
import 'package:crypto/crypto.dart';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:cloud_firestore/cloud_firestore.dart'; // <-- add

class RegisterPage extends StatefulWidget {
  final VoidCallback? onLoginTap;
  const RegisterPage({super.key, this.onLoginTap});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _displayName = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  bool _busy = false;
  bool _obscurePwd = true;
  bool _obscureCnf = true;

  // —— RTDB paths (match your DB) ——
  static const String kRfidLatestPath = 'rfid-latest';
  static const String kRfidBindingsPath = 'rfid-bindings';

  // —— Firestore paths ——
  static const String kUsersCol = 'users';
  static const String kUserRfidSubcol = 'rfidTags';

  // UI hint for the scanned tag
  String? _lastUidShown;
  bool _pairing = false;

  @override
  void dispose() {
    _displayName.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _createAccount() async {
    if (!_formKey.currentState!.validate()) return;
    if (_password.text != _confirm.text) {
      _toast('Passwords do not match');
      return;
    }

    setState(() => _busy = true);
    try {
      // 1) Create account
      final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: _email.text.trim(),
        password: _password.text,
      );

      // 2) Display name
      final name = _displayName.text.trim().isNotEmpty
          ? _displayName.text.trim()
          : _email.text.split('@').first;
      await cred.user?.updateDisplayName(name);

      // 3) Save profile to Firestore
      await _ensureUserProfile(cred.user!, displayName: name);

      // 4) Verification email (best-effort)
      try { await cred.user?.sendEmailVerification(); } catch (_) {}

      _toast('Account created. You can pair an RFID now or later.');
      if (!mounted) return;

    } on FirebaseAuthException catch (e) {
      _toast(_mapAuthError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Creates/updates /users/{uid} with base fields and role=user.
  Future<void> _ensureUserProfile(User user, {required String displayName}) async {
    final doc = FirebaseFirestore.instance.collection(kUsersCol).doc(user.uid);
    await doc.set({
      'uid'           : user.uid,
      'displayName'   : displayName,
      'email'         : user.email ?? _email.text.trim(),
      'photoURL'      : user.photoURL,
      'user-role'     : 'user',
      'emailVerified' : user.emailVerified,
      'totalPoints'   : FieldValue.increment(0), // ensure field exists
      'createdAt'     : FieldValue.serverTimestamp(),
      'updatedAt'     : FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // ====== RFID pairing ======
  Future<void> _scanAndPairRfid() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _toast('Create the account first, then pair the RFID.');
      return;
    }

    setState(() { _pairing = true; });
    try {
      // 1) Read latest scan
      final latestSnap = await FirebaseDatabase.instance.ref(kRfidLatestPath).get();
      if (!latestSnap.exists) {
        _toast('No RFID scan found. Tap your card on the reader, then try again.');
        return;
      }
      final latest = Map<String, dynamic>.from(latestSnap.value as Map);
      final raw = (latest['uid'] ?? latest['uidRaw'] ?? '').toString().trim();
      final tsStr = (latest['timestamp'] ?? latest['ts'] ?? '').toString();
      _lastUidShown = raw;

      // 2) Normalize & hash (sha256 of lowercased hex w/o separators)
      final normalized = raw.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toLowerCase();
      if (normalized.isEmpty) {
        _toast('RFID UID invalid. Scan again.');
        return;
      }
      final uidHash = sha256.convert(utf8.encode(normalized)).toString();

      // 3) Check if already bound (RTDB)
      final bindRef = FirebaseDatabase.instance.ref('$kRfidBindingsPath/$uidHash');
      final existing = await bindRef.get();
      if (existing.exists) {
        final m = Map<String, dynamic>.from(existing.value as Map);
        final boundTo = (m['uid'] ?? '').toString();
        if (boundTo.isNotEmpty && boundTo != user.uid) {
          _toast('That RFID is already in use.');
          return;
        }
        _toast('RFID already paired to your account.');
        // still mirror to Firestore if missing there:
        await _writeTagToFirestore(user.uid, uidHash, normalized, raw, tsStr);
        return;
      }

      // 4) Claim it in RTDB
      await bindRef.set({
        'uid'      : user.uid,
        'active'   : true,
        'pairedAt' : ServerValue.timestamp,
        'uidRaw'   : normalized,
        'uidShown' : raw,
        'email'    : user.email ?? '',
        'source'   : 'register',
        if (tsStr.isNotEmpty) 'lastSeen': tsStr,
      });

      // 5) Mirror the tag in Firestore under /users/{uid}/rfidTags/{uidHash}
      await _writeTagToFirestore(user.uid, uidHash, normalized, raw, tsStr);

      _toast('RFID paired successfully.');
    } catch (e) {
      _toast('RFID pairing failed: $e');
    } finally {
      if (mounted) setState(() { _pairing = false; });
    }
  }

  /// Writes the tag into:
  ///  - /users/{uid}/rfidTags/{uidHash} (doc with details)
  ///  - /users/{uid} (array field rfidHashes += uidHash, updatedAt)
  Future<void> _writeTagToFirestore(
      String uid, String uidHash, String normalized, String raw, String tsStr) async {
    final userDoc = FirebaseFirestore.instance.collection(kUsersCol).doc(uid);
    final tagDoc  = userDoc.collection(kUserRfidSubcol).doc(uidHash);

    await FirebaseFirestore.instance.runTransaction((tx) async {
      tx.set(tagDoc, {
        'uidHash'   : uidHash,
        'uidRaw'    : normalized,
        'uidShown'  : raw,
        'active'    : true,
        'pairedAt'  : FieldValue.serverTimestamp(),
        'source'    : 'register',
        if (tsStr.isNotEmpty) 'lastSeen': tsStr,
      }, SetOptions(merge: true));

      tx.set(userDoc, {
        'rfidHashes': FieldValue.arrayUnion([uidHash]),
        'updatedAt' : FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    });
  }

  @override
  Widget build(BuildContext context) {
    final maxWidth = MediaQuery.of(context).size.width > 560 ? 480.0 : 420.0;

    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Card(
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Column(
                        children:  [
                          SizedBox(height: 6),
                          Image.asset("images/logo.png", width: 180),
                          SizedBox(height: 10),
                          // Text('EcoPoints (Web)',
                          //     style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
                        ],
                      ),
                      const SizedBox(height: 16),

                      TextFormField(
                        controller: _displayName,
                        decoration: const InputDecoration(
                          labelText: 'Display name',
                          prefixIcon: Icon(Icons.badge_outlined),
                        ),
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 12),

                      TextFormField(
                        controller: _email,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                        ),
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.username, AutofillHints.email],
                        validator: (v) =>
                        (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 12),

                      TextFormField(
                        controller: _password,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock_outline),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _obscurePwd = !_obscurePwd),
                            icon: Icon(_obscurePwd ? Icons.visibility_off : Icons.visibility),
                          ),
                        ),
                        obscureText: _obscurePwd,
                        autofillHints: const [AutofillHints.newPassword],
                        validator: (v) => (v == null || v.length < 6) ? 'Min 6 characters' : null,
                        textInputAction: TextInputAction.next,
                      ),
                      const SizedBox(height: 12),

                      TextFormField(
                        controller: _confirm,
                        decoration: InputDecoration(
                          labelText: 'Confirm password',
                          prefixIcon: const Icon(Icons.lock_reset),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => _obscureCnf = !_obscureCnf),
                            icon: Icon(_obscureCnf ? Icons.visibility_off : Icons.visibility),
                          ),
                        ),
                        obscureText: _obscureCnf,
                        validator: (v) => (v == null || v.length < 6) ? 'Min 6 characters' : null,
                        onFieldSubmitted: (_) => _createAccount(),
                      ),
                      const SizedBox(height: 16),

                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _busy ? null : _createAccount,
                          child: _busy
                              ? const SizedBox(
                              width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Text('Create account'),
                        ),
                      ),

                      // const SizedBox(height: 18),
                      // const Divider(),
                      // const SizedBox(height: 8),
                      // const Text('Pair your RFID tag.', style: TextStyle(fontWeight: FontWeight.w600)),
                      // const SizedBox(height: 8),
                      // SizedBox(
                      //   width: double.infinity,
                      //   child: OutlinedButton.icon(
                      //     onPressed: _pairing ? null : _scanAndPairRfid,
                      //     icon: _pairing
                      //         ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      //         : const Icon(Icons.sensors),
                      //     label: Text(_pairing ? 'Pairing…' : 'Scan & pair RFID'),
                      //   ),
                      // ),
                      // if (_lastUidShown != null) ...[
                      //   const SizedBox(height: 6),
                      //   Text('Last scanned: $_lastUidShown',
                      //       textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
                      // ],

                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _busy ? null : (widget.onLoginTap ?? () => Navigator.of(context).pop()),
                        child: const Text('Already have an account? Sign in'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

String _mapAuthError(FirebaseAuthException e) {
  switch (e.code) {
    case 'invalid-email': return 'Invalid email address.';
    case 'email-already-in-use': return 'Email already in use.';
    case 'weak-password': return 'Password is too weak.';
    case 'operation-not-allowed': return 'Operation not allowed.';
    default: return 'Auth error: ${e.message}';
  }
}
