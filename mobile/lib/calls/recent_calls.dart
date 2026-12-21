import 'package:flutter/material.dart';

import '../auth/auth_client.dart';
import '../design/customer_activity.dart';
import '../discovery/host_detail_screen.dart';

import 'package:http/http.dart' as http;

import 'call_client.dart';

class RecentCalls extends StatefulWidget {
  const RecentCalls({
    super.key,
    this.token,
    this.account,
    this.onDiscover,
    this.onBack,
  });

  final String? token;
  final SignedInAccount? account;
  final VoidCallback? onDiscover;
  final VoidCallback? onBack;

  @override
  State<RecentCalls> createState() => _RecentCallsState();
}

class _RecentCallsState extends State<RecentCalls> {
  final _http = http.Client();
  late final _client = CallClient(_http);
  List<CallHistoryEntry> _calls = [];
  final _hosts = <String, DiscoveredHost>{};
  String? _cursor;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await _client.history(cursor: more ? _cursor : null);
      if (!mounted) return;
      setState(() {
        _calls = more ? [..._calls, ...page.calls] : page.calls;
        _cursor = page.nextCursor;
      });
      if (widget.token case final token?) {
        final ids = page.calls.map((call) => call.hostId).toSet();
        await Future.wait(
          ids.difference(_hosts.keys.toSet()).map((id) async {
            try {
              final details = await AuthClient(_http).hostDetails(token, id);
              if (mounted) setState(() => _hosts[id] = details.host);
            } catch (_) {
              // A past call remains visible if its expert can no longer be opened.
            }
          }),
        );
      }
    } on CallFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load recent calls.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _status(String status) => switch (status) {
    'missed' => 'Missed',
    'failed' => 'Failed',
    'rejected' => 'Declined',
    'cancelled' => 'Cancelled',
    'completed' => 'Completed',
    _ => status,
  };

  @override
  Widget build(BuildContext context) {
    final date = MaterialLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: activityAppBar(
        'Recents',
        onBack: widget.onBack,
        actions: [
          PopupMenuButton<String>(
            onSelected: (_) => _load(),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'refresh', child: Text('Refresh')),
            ],
          ),
        ],
      ),
      body: ActivityFeed(
        refresh: _load,
        empty: _calls.isEmpty && !_loading && _error == null
            ? EmptyActivity(
                icon: Icons.schedule,
                title: 'No Calls yet.',
                subtitle: 'Make more friends now!',
                onDiscover: widget.onDiscover,
              )
            : null,
        children: [
          if (_loading) const LinearProgressIndicator(),
          for (final call in _calls) _callTile(call, date, colors),
          if (_error case final error?)
            Card(
              child: ListTile(
                title: Text(error),
                trailing: TextButton(
                  onPressed: _load,
                  child: const Text('Retry'),
                ),
              ),
            ),
          if (_cursor != null)
            TextButton(
              onPressed: _loading ? null : () => _load(more: true),
              child: const Text('Load more'),
            ),
        ],
      ),
    );
  }

  Widget _callTile(
    CallHistoryEntry call,
    MaterialLocalizations date,
    ColorScheme colors,
  ) {
    final host = _hosts[call.hostId];
    final avatar = host?.avatarUrl;
    final token = widget.token;
    final account = widget.account;
    final time = call.createdAt.toLocal();
    final duration = Duration(seconds: call.connectedSeconds);
    final canOpen = host != null && token != null && account != null;
    return Card(
      color: Colors.white,
      child: ListTile(
        key: ValueKey(call.id),
        leading: CircleAvatar(
          foregroundImage: avatar == null ? null : NetworkImage(avatar),
          child: Icon(
            call.service == 'video' ? Icons.videocam_outlined : Icons.call_made,
          ),
        ),
        title: Text(host?.name ?? 'Expert'),
        subtitle: Text(
          [
            '${date.formatMediumDate(time)} · ${date.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
            '${call.service == 'video' ? 'Video' : 'Audio'} · Outgoing',
            if (duration.inSeconds > 0)
              '${duration.inMinutes}m ${duration.inSeconds % 60}s',
          ].join('\n'),
        ),
        trailing: Text(
          _status(call.status),
          style: TextStyle(
            color: call.status == 'completed'
                ? Colors.green.shade800
                : (call.status == 'failed' || call.status == 'missed')
                ? colors.error
                : activityMuted,
          ),
        ),
        onTap: canOpen
            ? () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => HostDetailScreen(
                    token: token,
                    account: account,
                    hostId: call.hostId,
                    avatarUrl: avatar,
                  ),
                ),
              )
            : null,
      ),
    );
  }
}
