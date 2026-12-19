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
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Recents')),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: profileBackdrop(colors)),
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              if (_loading) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
              ],
              if (_calls.isEmpty && !_loading && _error == null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 96),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.schedule,
                        size: 96,
                        color: colors.onSurface.withValues(alpha: 0.78),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'No Calls yet.',
                        style: text.headlineSmall?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Make more friends now!',
                        style: text.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              if (_calls.isNotEmpty)
                Container(
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerLowest,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: colors.outlineVariant),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final (i, call) in _calls.indexed) ...[
                        if (i > 0)
                          Divider(height: 1, color: colors.outlineVariant),
                        ListTile(
                          key: ValueKey(call.id),
                          leading: CircleAvatar(
                            backgroundColor: colors.primaryContainer,
                            child: Icon(
                              call.service == 'video'
                                  ? Icons.videocam_outlined
                                  : Icons.call_outlined,
                              color: colors.onPrimaryContainer,
                              size: 20,
                            ),
                          ),
                          title: Text(call.hostId, style: text.titleMedium),
                          subtitle: Text(
                            localizations.formatShortDate(
                              call.createdAt.toLocal(),
                            ),
                            style: text.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: switch (call.status) {
                                'completed' => const Color(0xFFC2FFD2),
                                'missed' || 'failed' => colors.errorContainer,
                                _ => colors.surfaceContainerHigh,
                              },
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              _status(call.status),
                              style: text.labelSmall?.copyWith(
                                color: switch (call.status) {
                                  'completed' => const Color(0xFF00210F),
                                  'missed' ||
                                  'failed' => colors.onErrorContainer,
                                  _ => colors.onSurfaceVariant,
                                },
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _error!,
                          semanticsLabel: _error,
                          style: text.bodyMedium?.copyWith(
                            color: colors.onErrorContainer,
                          ),
                        ),
                      ),
                      TextButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                ),
              ],
              if (_cursor != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Center(
                    child: OutlinedButton(
                      onPressed: _loading ? null : () => _load(more: true),
                      child: const Text('Load more'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
