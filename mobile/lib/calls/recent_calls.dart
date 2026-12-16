import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';

import 'package:http/http.dart' as http;

import 'call_client.dart';

class RecentCalls extends StatefulWidget {
  const RecentCalls({super.key});

  @override
  State<RecentCalls> createState() => _RecentCallsState();
}

class _RecentCallsState extends State<RecentCalls> {
  final _http = http.Client();
  late final _client = CallClient(_http);
  List<CallHistoryEntry> _calls = [];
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
    final localizations = MaterialLocalizations.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          const ScreenIntro(icon: Icons.history, title: 'Recent calls'),
          if (_loading) const LinearProgressIndicator(),
          if (_calls.isEmpty && !_loading && _error == null)
            const ListTile(title: Text('No recent calls.')),
          for (final call in _calls)
            ListTile(
              key: ValueKey(call.id),
              leading: Icon(
                call.service == 'video' ? Icons.videocam : Icons.call,
              ),
              title: Text(call.hostId),
              subtitle: Text(
                '${_status(call.status)} · ${localizations.formatShortDate(call.createdAt.toLocal())}',
              ),
            ),
          if (_error != null)
            ListTile(
              title: Text(_error!, semanticsLabel: _error),
              trailing: TextButton(
                onPressed: _load,
                child: const Text('Retry'),
              ),
            ),
          if (_cursor != null)
            Center(
              child: TextButton(
                onPressed: _loading ? null : () => _load(more: true),
                child: const Text('Load more'),
              ),
            ),
        ],
      ),
    );
  }
}
