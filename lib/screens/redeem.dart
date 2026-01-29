import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

class RedeemScreen extends StatefulWidget {
  const RedeemScreen({super.key, required this.junkshopId});

  final String junkshopId;

  @override
  State<RedeemScreen> createState() => _RedeemScreenState();
}

class _RedeemScreenState extends State<RedeemScreen> {
  // Theme Colors
  static const Color _kPrimaryColor = Color(0xFF103A14);
  static const Color _kBackgroundColor = Color(0xFFF8F9FA);

  // 1. Stream to fetch Active Rewards
  Stream<QuerySnapshot> _rewardsStream() {
    return FirebaseFirestore.instance
        .collection('rewards')
        .where('active', isEqualTo: true)
        .orderBy('cost', descending: false)
        .snapshots();
  }

  // 2. Stream to fetch User's current points
  Stream<DocumentSnapshot> _userStream() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return const Stream.empty();
    return FirebaseFirestore.instance.collection('users').doc(uid).snapshots();
  }

  // 3. Redemption Logic
  Future<void> _redeemItem(String rewardId, String itemName, int cost) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    // Show loading
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator(color: _kPrimaryColor)),
    );

    try {
      await FirebaseFirestore.instance.runTransaction((transaction) async {
        final userRef =
        FirebaseFirestore.instance.collection('users').doc(user.uid);
        final rewardRef =
        FirebaseFirestore.instance.collection('rewards').doc(rewardId);

        final userSnap = await transaction.get(userRef);
        final rewardSnap = await transaction.get(rewardRef);

        if (!userSnap.exists || !rewardSnap.exists) {
          throw Exception("Data not found");
        }

        final currentPoints = (userSnap.data()?['totalPoints'] ?? 0) as int;
        final currentStock = (rewardSnap.data()?['stock'] ?? 0) as int;

        if (currentStock <= 0) {
          throw Exception("Sorry, this item is out of stock!");
        }

        if (currentPoints < cost) {
          throw Exception("Insufficient points!");
        }

        // Deduct points
        transaction.update(userRef, {
          'totalPoints': currentPoints - cost,
        });

        // Decrease stock
        transaction.update(rewardRef, {
          'stock': currentStock - 1,
        });

        // Record the transaction
        final historyRef =
        FirebaseFirestore.instance.collection('redemptions').doc();
        transaction.set(historyRef, {
          'userId': user.uid,
          'userEmail': user.email,
          'rewardId': rewardId,
          'itemName': itemName,
          'cost': cost,
          'junkshopId': widget.junkshopId,
          'timestamp': FieldValue.serverTimestamp(),
          'status': 'pending',
        });
      });

      if (mounted) {
        Navigator.pop(context); // Close loading
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully redeemed $itemName!'),
            backgroundColor: _kPrimaryColor,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.pop(context); // Close loading
        String msg = e.toString().replaceAll('Exception:', '').trim();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _confirmRedemption(String id, String name, int cost) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Confirm Redemption'),
        content: Text('Redeem "$name" for $cost points?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _redeemItem(id, name, cost);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: _kPrimaryColor,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('Redeem'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBackgroundColor,
      appBar: AppBar(
        title: const Text(
          'Rewards',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22, color: Colors.white),
        ),
        centerTitle: false, // Left aligned like the screenshot
        backgroundColor: Colors.green.shade900,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          StreamBuilder<DocumentSnapshot>(
            stream: _userStream(),
            builder: (context, snapshot) {
              int points = 0;
              if (snapshot.hasData && snapshot.data!.data() != null) {
                final data = snapshot.data!.data() as Map<String, dynamic>;
                points = data['totalPoints'] ?? 0;
              }
              return Container(
                margin: const EdgeInsets.only(right: 20, top: 10, bottom: 10),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.grey[200], // Light grey pill background
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Center(
                  child: Text(
                    '$points pts',
                    style: const TextStyle(
                      color: _kPrimaryColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: _rewardsStream(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: _kPrimaryColor));
          }

          final docs = snapshot.data?.docs ?? [];

          if (docs.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.card_giftcard, size: 60, color: Colors.grey[300]),
                  const SizedBox(height: 10),
                  const Text('No rewards available yet.',
                      style: TextStyle(color: Colors.grey, fontSize: 16)),
                ],
              ),
            );
          }

          return GridView.builder(
            padding: const EdgeInsets.all(20),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              childAspectRatio: 0.68, // Taller aspect ratio for product cards
              crossAxisSpacing: 16,
              mainAxisSpacing: 16,
            ),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>;
              final id = docs[index].id;

              final name = data['name'] ?? 'Item';
              final cost = data['cost'] ?? 0;
              final stock = data['stock'] ?? 0;
              final imageUrl = data['imageUrl'] ?? '';
              final isOutOfStock = stock <= 0;

              return Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20), // More rounded corners
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 10,
                      offset: const Offset(0, 4), // Soft shadow
                    )
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // --- 1. Image Section ---
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: imageUrl.isNotEmpty
                            ? Image.network(
                          imageUrl,
                          fit: BoxFit.contain, // Contain keeps whole product visible
                          errorBuilder: (c, e, s) => Container(
                            decoration: BoxDecoration(color: Colors.grey[100], borderRadius: BorderRadius.circular(12)),
                            child: const Icon(Icons.broken_image, color: Colors.grey),
                          ),
                        )
                            : Container(
                          decoration: BoxDecoration(color: Colors.grey[100], borderRadius: BorderRadius.circular(12)),
                          child: Icon(Icons.image_not_supported, size: 40, color: Colors.grey[400]),
                        ),
                      ),
                    ),

                    // --- 2. Details Section ---
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                              color: Colors.black87,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '$cost pts',
                            style: const TextStyle(
                              color: _kPrimaryColor, // Green color for price
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                            ),
                          ),
                        ],
                      ),
                    ),

                    // --- 3. Button Section ---
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        width: double.infinity,
                        height: 40, // Consistent height
                        child: ElevatedButton(
                          onPressed: isOutOfStock
                              ? null
                              : () => _confirmRedemption(id, name, cost),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _kPrimaryColor,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            padding: EdgeInsets.zero,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10), // Rounded button
                            ),
                            disabledBackgroundColor: Colors.grey[300],
                            disabledForegroundColor: Colors.grey[500],
                          ),
                          child: Text(
                            isOutOfStock ? 'Out of Stock' : 'Redeem',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    )
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}