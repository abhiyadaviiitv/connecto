import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';
import '../design/guftagu_host_theme.dart';

class NotificationInboxButton extends StatelessWidget {
  const NotificationInboxButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Notifications',
    icon: const Icon(Icons.notifications_outlined),
    onPressed: () => Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => const _NotificationInbox())),
  );
}

class _NotificationInbox extends StatefulWidget {
  const _NotificationInbox();

  @override
  State<_NotificationInbox> createState() => _NotificationInboxState();
}

class _NotificationInboxState extends State<_NotificationInbox> {
  late Future<List<Map<String, dynamic>>> _notifications = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final auth = await NativeProviders.auth();
    final token = await auth.currentUser?.getIdToken();
    if (token == null) throw const SignInFailure('Sign in again.');
    final response = await http
        .get(
          AuthClient.endpoint('/api/notifications/recent'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw const SignInFailure('Could not load notifications.');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (data['notifications'] as List).cast<Map<String, dynamic>>();
  }

  Future<void> _refresh() async {
    setState(() => _notifications = _load());
    try {
      await _notifications;
    } catch (_) {
      // The inbox displays the request error.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: guftaguHostAppBar('Notifications'),
    body: DecoratedBox(
      decoration: guftaguBackdrop,
      child: FutureBuilder(
        future: _notifications,
        builder: (context, snapshot) {
          final entries = snapshot.data ?? [];
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [
                if (snapshot.connectionState == ConnectionState.waiting)
                  const Center(child: CircularProgressIndicator())
                else if (snapshot.hasError)
                  ListTile(
                    title: const Text('Could not load notifications'),
                    trailing: TextButton(
                      onPressed: _refresh,
                      child: const Text('Retry'),
                    ),
                  )
                else if (entries.isEmpty)
                  const ListTile(title: Text('No recent notifications')),
                for (final entry in entries) _NotificationTile(entry),
              ],
            ),
          );
        },
      ),
    ),
  );
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile(this.entry);

  final Map<String, dynamic> entry;

  @override
  Widget build(BuildContext context) {
    final icon = switch (entry['type']) {
      'incoming_call' => Icons.call_received,
      'new_message' => Icons.chat_bubble_outline,
      'withdrawal_status' => Icons.account_balance_wallet_outlined,
      _ => Icons.notifications_outlined,
    };
    final created = DateTime.tryParse(entry['createdAt'] as String? ?? '');
    final local = created?.toLocal();
    final format = MaterialLocalizations.of(context);
    return Card(
      child: ListTile(
        leading: Icon(icon),
        title: Text(entry['title'] as String),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(entry['body'] as String),
            if (local != null)
              Text(
                '${format.formatShortDate(local)} · '
                '${format.formatTimeOfDay(TimeOfDay.fromDateTime(local))}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}
