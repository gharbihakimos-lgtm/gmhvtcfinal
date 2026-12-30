import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../theme/app_theme.dart';
import 'support_screen.dart';

class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: context.bg,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          foregroundColor: context.textPrimary,
          title: const Text(
            'Boîte de réception',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          bottom: TabBar(
            labelColor: context.primary,
            unselectedLabelColor: context.textSecondary,
            indicatorColor: context.primary,
            tabs: const [
              Tab(text: 'Notifications'),
              Tab(text: 'Assistance'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            user == null
                ? const Center(child: Text('Non connecté'))
                : StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('drivers')
                        .doc(user.uid)
                        .collection('notifications')
                        .orderBy('createdAt', descending: true)
                        .limit(50)
                        .snapshots(),
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return Center(
                          child: CircularProgressIndicator(
                            color: context.primary,
                          ),
                        );
                      }
                      final docs = snapshot.data?.docs ?? [];
                      if (docs.isEmpty) {
                        return Center(
                          child: Text(
                            'Aucune notification pour le moment.',
                            style: TextStyle(color: context.textSecondary),
                          ),
                        );
                      }
                      final fmt = DateFormat('dd/MM HH:mm');
                      return ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: docs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final doc = docs[index];
                          final data = doc.data() as Map<String, dynamic>;
                          final isRead = data['read'] == true;
                          final ts = (data['createdAt'] as Timestamp?)?.toDate();
                          return ListTile(
                            tileColor: isRead
                                ? context.surface
                                : context.primary.withAlpha(25),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: context.divider),
                            ),
                            leading: Icon(
                              isRead
                                  ? Icons.notifications_none
                                  : Icons.notifications_active,
                              color: isRead
                                  ? context.textSecondary
                                  : context.primary,
                            ),
                            title: Text(
                              (data['title'] ?? 'Notification').toString(),
                              style: TextStyle(
                                color: context.textPrimary,
                                fontWeight: isRead
                                    ? FontWeight.w600
                                    : FontWeight.w900,
                              ),
                            ),
                            subtitle: Text(
                              '${data['body'] ?? ''}${ts != null ? '\n${fmt.format(ts)}' : ''}',
                              style: TextStyle(
                                color: context.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                            onTap: isRead
                                ? null
                                : () => doc.reference.update({'read': true}),
                          );
                        },
                      );
                    },
                  ),
            const SupportScreen(),
          ],
        ),
      ),
    );
  }
}
