import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../design/host_portrait.dart';
import 'host_detail_screen.dart';

class OnlineHostSearch extends StatefulWidget {
  const OnlineHostSearch({
    required this.account,
    this.onCall,
    this.callsEnabled = true,
    this.emptyQueryContent,
    this.onProfileReturn,
    super.key,
  });

  final SignedInAccount account;
  final void Function(DiscoveredHost host, String service)? onCall;
  final Widget? emptyQueryContent;
  final bool callsEnabled;
  final VoidCallback? onProfileReturn;

  @override
  State<OnlineHostSearch> createState() => _OnlineHostSearchState();
}

class _OnlineHostSearchState extends State<OnlineHostSearch> {
  final _http = http.Client();
  final _name = TextEditingController();
  final _hosts = <DiscoveredHost>[];
  Timer? _debounce;
  String _query = '';
  String? _error;
  int? _nextPage;
  int _version = 0;
  bool _loading = false;

  bool get _isHistory => widget.emptyQueryContent != null && _query.isEmpty;

  @override
  void initState() {
    super.initState();
    if (!_isHistory) unawaited(_load());
  }

  void _search(String value) {
    final query = value.trim();
    if (query == _query) return;
    _debounce?.cancel();
    final version = ++_version;
    setState(() {
      _query = query;
      _hosts.clear();
      _error = null;
      _nextPage = null;
      _loading = !_isHistory;
    });
    if (!_isHistory) {
      _debounce = Timer(const Duration(milliseconds: 300), () {
        if (mounted && _version == version) unawaited(_load());
      });
    }
  }

  Future<void> _load({int page = 1}) async {
    final version = ++_version;
    final token = widget.account.profileToken;
    setState(() {
      _loading = token != null;
      _error = token == null ? 'Sign in again to find hosts.' : null;
    });
    if (token == null) return;
    try {
      final result = await AuthClient(_http).discoverHosts(
        token,
        page,
        filters: {
          'availableOnly': 'true',
          if (widget.onCall != null) 'callsOnly': 'true',
          if (_query.isNotEmpty) 'name': _query,
        },
      );
      if (!mounted || version != _version) return;
      setState(() {
        if (page == 1) _hosts.clear();
        for (final host in result.hosts) {
          if (!_hosts.any((existing) => existing.id == host.id))
            _hosts.add(host);
        }
        _nextPage = result.nextPage;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || version != _version) return;
      setState(() {
        _error = error is SignInFailure
            ? error.message
            : 'Could not load hosts.';
        _loading = false;
      });
    }
  }

  Future<void> _open(DiscoveredHost host) async {
    final token = widget.account.profileToken;
    if (token == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => HostDetailScreen(
          token: token,
          hostId: host.id,
          avatarUrl: host.avatarUrl,
          account: widget.account,
        ),
      ),
    );
    if (mounted) widget.onProfileReturn?.call();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _http.close();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onCall = widget.onCall;
    final supportsVideo =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          maxLength: 100,
          onChanged: _search,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            labelText: 'Search hosts by name',
            counterText: '',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      _name.clear();
                      _search('');
                    },
                    icon: const Icon(Icons.close),
                  ),
          ),
        ),
        const SizedBox(height: 12),
        if (_isHistory)
          widget.emptyQueryContent!
        else ...[
          Row(
            children: [
              const Expanded(child: Text('Available hosts')),
              IconButton(
                tooltip: 'Refresh available hosts',
                onPressed: _loading ? null : () => _load(),
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          for (final host in _hosts)
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: HostPortrait(
                      name: host.name,
                      avatarUrl: host.avatarUrl,
                      size: 42,
                    ),
                    title: Text(host.name),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(host),
                  ),
                  if (onCall != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          for (final (service, label, icon) in [
                            ('audio', 'Audio call', Icons.call_outlined),
                            ('video', 'Video call', Icons.videocam_outlined),
                          ])
                            OutlinedButton.icon(
                              onPressed:
                                  widget.callsEnabled &&
                                      host.availableServices.contains(
                                        service,
                                      ) &&
                                      host.rates.any(
                                        (rate) => rate.service == service,
                                      ) &&
                                      (service != 'video' || supportsVideo)
                                  ? () => onCall(host, service)
                                  : null,
                              icon: Icon(icon),
                              label: Text(label),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          if (_loading) const LinearProgressIndicator(),
          if (_error case final message?)
            TextButton(
              onPressed: () => _load(page: _hosts.isEmpty ? 1 : _nextPage ?? 1),
              child: Text('$message Retry'),
            ),
          if (!_loading && _error == null && _hosts.isEmpty)
            const Text('No available hosts match your search.'),
          if (!_loading && _error == null)
            if (_nextPage case final int page)
              TextButton(
                onPressed: () => _load(page: page),
                child: const Text('Show more hosts'),
              ),
        ],
      ],
    );
  }
}
