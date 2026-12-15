import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';

class CustomerHome extends StatefulWidget {
  const CustomerHome({required this.token, super.key});

  final String token;

  @override
  State<CustomerHome> createState() => _CustomerHomeState();
}

class _CustomerHomeState extends State<CustomerHome> {
  final _http = http.Client();
  final _hosts = <String, DiscoveredHost>{};
  int? _nextPage;
  int _retryPage = 1;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(1);
  }

  Future<void> _load(int page) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await AuthClient(_http).discoverHosts(widget.token, page);
      if (!mounted) return;
      setState(() {
        if (page == 1) _hosts.clear();
        for (final host in result.hosts) {
          _hosts[host.id] = host;
        }
        _nextPage = result.nextPage;
      });
    } catch (error) {
      if (mounted)
        setState(() {
          _retryPage = page;
          _error = error is SignInFailure
              ? error.message
              : 'Could not load hosts. Try again.';
        });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nextPage = _nextPage;
    return RefreshIndicator(
      onRefresh: () => _load(1),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Discover hosts',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 12),
          if (!_loading && _error == null && _hosts.isEmpty)
            const Text('No hosts are available to browse right now.'),
          for (final host in _hosts.values)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      host.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    if (host.location.isNotEmpty) Text(host.location),
                    if (host.languages.isNotEmpty)
                      Text(host.languages.join(' · ')),
                    if (host.bio.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          host.bio,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (_error case final error?)
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error != null)
            TextButton(
              onPressed: () => _load(_retryPage),
              child: const Text('Retry'),
            )
          else if (nextPage != null)
            TextButton(
              onPressed: () => _load(nextPage),
              child: const Text('Load more'),
            ),
        ],
      ),
    );
  }
}
