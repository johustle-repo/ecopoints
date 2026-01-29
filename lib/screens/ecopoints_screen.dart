import 'package:ecopoints_apk/screens/redeem.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// One-page EcoPoints screen with tabs.
class EcoPointsHome extends StatefulWidget {
  const EcoPointsHome({super.key, this.junkshopId = 'lingayen_001'});
  final String junkshopId;

  @override
  State<EcoPointsHome> createState() => _EcoPointsHomeState();
}

class _EcoPointsHomeState extends State<EcoPointsHome> {
  // ------ Streams ------
  Stream<int> _totalPointsStream(String uid) => FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .snapshots()
      .map((d) => (d.data()?['totalPoints'] ?? 0) as int);

  Stream<Map<String, int>> _activeRulesStream() => FirebaseFirestore.instance
      .collection('junkshops')
      .doc(widget.junkshopId)
      .collection('pointRules')
      .doc('current')
      .snapshots()
      .map((d) {
    final raw = Map<String, dynamic>.from(d.data()?['points'] ?? {});
    final map = <String, int>{};
    for (final e in raw.entries) {
      final v = e.value;
      if (v is num) map[e.key] = v.toInt();
    }
    return map;
  });

  /// Recent user activity (claims logged by the kiosk).
  Stream<QuerySnapshot<Map<String, dynamic>>> _recentClaims(String uid,
      {int limit = 20}) =>
      FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('pointClaims')
          .orderBy('createdAt', descending: true)
          .limit(limit)
          .snapshots();

  IconData _iconFor(String label) {
    final l = label.toLowerCase();
    if (l.contains('plastic') || l.contains('bottle')) return Icons.liquor;
    if (l.contains('metal') || l.contains('alum') || l.contains('tin')) {
      return Icons.coffee_maker_outlined;
    }
    if (l.contains('paper') || l.contains('carton') || l.contains('cardboard')) {
      return Icons.article_outlined;
    }
    if (l.contains('glass')) return Icons.wine_bar_outlined;
    if (l.contains('ewaste') || l.contains('elect')) return Icons.memory_outlined;
    return Icons.recycling;
  }

  Future<void> _refresh() async =>
      Future<void>.delayed(const Duration(milliseconds: 400));

  String _fmtTs(dynamic ts) {
    if (ts is Timestamp) {
      final d = ts.toDate().toLocal();
      return '${d.year}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')} '
          '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      return const Scaffold(
        body: Center(child: Text('Please sign in.')),
      );
    }

    final who = (user.displayName?.trim().isNotEmpty ?? false)
        ? user.displayName!.trim()
        : (user.email ?? 'User');

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        backgroundColor: const Color(0xFFF7F8FC),
        appBar: AppBar(
          title: const Text('EcoPoints', style: TextStyle(color: Colors.white),),
          backgroundColor: Colors.green.shade900,
          centerTitle: true,
          elevation: 0,
          bottom: const TabBar(
            tabs: [
              Tab(icon: Icon(Icons.dashboard_outlined, color: Colors.white,), child: Text('Overview', style: TextStyle(color: Colors.white),),),
              Tab(icon: Icon(Icons.rule_outlined, color: Colors.white), child: Text('Rules', style: TextStyle(color: Colors.white),),),
              Tab(icon: Icon(Icons.history, color: Colors.white), child: Text('History', style: TextStyle(color: Colors.white),),),
            ],
          ),
          actions: [
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (v) async {
                if (v == 'signout') await FirebaseAuth.instance.signOut();
              },
              itemBuilder: (ctx) => [
                PopupMenuItem(
                  enabled: false,
                  child:
                  Text(who, style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'signout', child: Text('Sign out')),
              ],
            ),
          ],
        ),
        body: RefreshIndicator(
          onRefresh: _refresh,
          child: TabBarView(
            children: [
              // ---------- OVERVIEW ----------
              ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  StreamBuilder<int>(
                    stream: _totalPointsStream(user.uid),
                    builder: (_, snap) =>
                        _ScoreCard(total: snap.data ?? 0, junkshopId: widget.junkshopId),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: const [
                      Text('Latest activity',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      SizedBox(width: 8),
                      Icon(Icons.info_outline, size: 16, color: Colors.black38),
                    ],
                  ),
                  const SizedBox(height: 8),
                  StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: _recentClaims(user.uid, limit: 5),
                    builder: (_, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const _RecentSkeleton();
                      }
                      final docs = snap.data?.docs ?? [];
                      if (docs.isEmpty) {
                        return _EmptyCard(message: 'No recent activity.');
                      }
                      return Column(
                        children: docs.map((d) => _ClaimCard(d.data(), _fmtTs)).toList(),
                      );
                    },
                  ),
                ],
              ),

              // ---------- RULES ----------
              ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  Row(
                    children: const [
                      Text('Earn points',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      SizedBox(width: 8),
                      Icon(Icons.info_outline, size: 16, color: Colors.black38),
                    ],
                  ),
                  const SizedBox(height: 8),
                  StreamBuilder<Map<String, int>>(
                    stream: _activeRulesStream(),
                    builder: (_, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const _SkeletonRules();
                      }
                      if (!snap.hasData || snap.data!.isEmpty) {
                        return _EmptyRules(
                          onRefresh: _refresh,
                          junkshopId: widget.junkshopId,
                        );
                      }
                      final map = snap.data!;
                      final labels = map.keys.toList()
                        ..sort((a, b) {
                          final cmp = (map[b] ?? 0).compareTo(map[a] ?? 0);
                          return cmp != 0 ? cmp : a.compareTo(b);
                        });

                      return Column(
                        children: [
                          for (final label in labels)
                            Card(
                              elevation: 0,
                              margin: const EdgeInsets.only(bottom: 10),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: BorderSide(
                                  color: Colors.black12.withOpacity(0.06),
                                ),
                              ),
                              child: ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: const Color(0xFFEFF3FF),
                                  child: Icon(_iconFor(label),
                                      color: const Color(0xFF0D1D50)),
                                ),
                                title: Text(label,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w600)),
                                subtitle: Text('${map[label]} pts / piece'),
                                trailing: const SizedBox.shrink(), // read-only
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),

              // ---------- HISTORY ----------
              ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  Row(
                    children: const [
                      Text('Recent scans',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      SizedBox(width: 8),
                      Icon(Icons.history, size: 16, color: Colors.black38),
                    ],
                  ),
                  const SizedBox(height: 8),
                  StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                    stream: _recentClaims(user.uid),
                    builder: (_, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const _RecentSkeleton();
                      }
                      final docs = snap.data?.docs ?? [];
                      if (docs.isEmpty) {
                        return _EmptyCard(message: 'No recent scans yet.');
                      }
                      return Column(
                        children: docs.map((d) => _ClaimCard(d.data(), _fmtTs)).toList(),
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ------- Inline widgets (same file) -------

class _ScoreCard extends StatelessWidget {
  const _ScoreCard({required this.total, required this.junkshopId});
  final int total;
  final String junkshopId;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF123500), Color(0xFF389102)],
        ),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(color: Colors.black12, blurRadius: 16, offset: Offset(0, 8))
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.15),
              borderRadius: BorderRadius.circular(14),
            ),
            padding: const EdgeInsets.all(12),
            child: const Icon(Icons.stars_rounded, color: Colors.white, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Total points',
                    style: TextStyle(
                        color: Colors.white70, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(
                  '$total pts',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.2,
                  ),
                ),
                const SizedBox(height: 6),
                Text('Shop: $junkshopId',
                    style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            onPressed: ()=> Navigator.push(context, MaterialPageRoute(builder: (context)=>RedeemScreen(junkshopId: junkshopId))),// reserved for future "Redeem"
            style: FilledButton.styleFrom(backgroundColor: Colors.white24),
            child: const Text('Redeem', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }
}

class _EmptyRules extends StatelessWidget {
  const _EmptyRules({required this.onRefresh, required this.junkshopId});
  final Future<void> Function() onRefresh;
  final String junkshopId;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 260,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.black12.withOpacity(0.06)),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.rule_folder_outlined, size: 44, color: Colors.black38),
            const SizedBox(height: 10),
            const Text('No active labels/rules.',
                style: TextStyle(fontWeight: FontWeight.w600, color: Colors.black87)),
            const SizedBox(height: 6),
            Text('Ask an admin to publish rules for "$junkshopId".',
                style: const TextStyle(fontSize: 12.5, color: Colors.black54)),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRefresh,
              icon: const Icon(Icons.refresh),
              label: const Text('Refresh'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonRules extends StatelessWidget {
  const _SkeletonRules();
  @override
  Widget build(BuildContext context) {
    Widget bar() => Container(
      height: 68,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black12.withOpacity(0.06)),
      ),
    );
    return Column(children: [bar(), bar(), bar()]);
  }
}

class _RecentSkeleton extends StatelessWidget {
  const _RecentSkeleton();
  @override
  Widget build(BuildContext context) {
    Widget row() => Container(
      height: 74,
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black12.withOpacity(0.06)),
      ),
    );
    return Column(children: [row(), row(), row()]);
  }
}



class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.black12.withOpacity(0.06)),
      ),
      child: Center(child: Text(message)),
    );
  }
}

/// Renders a single claim card using the same style everywhere.
class _ClaimCard extends StatelessWidget {
  const _ClaimCard(this.data, this.formatTs);
  final Map<String, dynamic> data;
  final String Function(dynamic) formatTs;

  @override
  Widget build(BuildContext context) {
    final pts = (data['points'] ?? 0) as num;
    final ts = formatTs(data['createdAt']);
    final source = (data['source'] ?? 'kiosk').toString();
    final breakdown = Map<String, dynamic>.from(data['breakdown'] ?? {});
    final chips = <Widget>[];
    breakdown.forEach((label, count) {
      final c = (count is num) ? count.toInt() : 0;
      chips.add(
        Chip(
          label: Text('$label ×$c'),
          visualDensity: VisualDensity.compact,
        ),
      );
    });

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: Colors.black12.withOpacity(0.06)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.qr_code_2, size: 18, color: Colors.black54),
                const SizedBox(width: 6),
                Text(ts, style: const TextStyle(color: Colors.black87)),
                const Spacer(),
                Text(
                  '+${pts.toInt()} pts',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: Colors.green,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (chips.isNotEmpty) Wrap(spacing: 6, runSpacing: 6, children: chips),
            const SizedBox(height: 6),
            Text('Source: $source',
                style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ],
        ),
      ),
    );
  }
}
