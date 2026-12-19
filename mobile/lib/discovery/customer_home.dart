import 'package:flutter/material.dart';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import 'host_card.dart';
import 'host_detail_screen.dart';
import 'host_filters.dart';

class CustomerHome extends StatefulWidget {
  const CustomerHome({required this.token, required this.account, super.key});

  final String token;
  final SignedInAccount account;

  @override
  State<CustomerHome> createState() => _CustomerHomeState();
}

class _CustomerHomeState extends State<CustomerHome> {
  final _http = http.Client();
  final _hosts = <String, DiscoveredHost>{};
  Map<String, String> _filters = const {};
  DiscoveryOptions _options = (
    languages: {},
    categories: {},
    districtsByState: {},
  );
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
      final result = await AuthClient(_http)
          .discoverHosts(widget.token, page, filters: _filters);
      if (!mounted) return;
      setState(() {
        if (page == 1) _hosts.clear();
        for (final host in result.hosts) {
          _hosts[host.id] = host;
        }
        _nextPage = result.nextPage;
        _options = result.options;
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

  Future<void> _openFilters() async {
    final filters = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => HostFilters(options: _options, current: _filters),
    );
    if (!mounted || filters == null) return;
    await _applyFilters(filters);
  }

  Future<void> _applyFilters(Map<String, String> filters) async {
    if (_loading) return;
    setState(() {
      _filters = filters;
      _hosts.clear();
      _nextPage = null;
    });
    await _load(1);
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
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: _loading ? null : _openFilters,
                icon: const Icon(Icons.tune, size: 18),
                label: Text(
                  _filters.isEmpty ? 'Filters' : 'Filters (${_filters.length})',
                ),
              ),
              FilterChip(
                label: const Text('Available now'),
                selected: _filters['availableOnly'] == 'true',
                onSelected: _loading
                    ? null
                    : (selected) {
                        final filters = Map.of(_filters);
                        if (selected) {
                          filters['availableOnly'] = 'true';
                        } else {
                          filters.remove('availableOnly');
                        }
                        _applyFilters(filters);
                      },
              ),
              for (final item in _options.languages.entries.take(4))
                FilterChip(
                  label: Text(item.value),
                  selected: _filters['languageId'] == item.key,
                  onSelected: _loading
                      ? null
                      : (selected) {
                          final filters = Map.of(_filters);
                          if (selected) {
                            filters['languageId'] = item.key;
                          } else {
                            filters.remove('languageId');
                          }
                          _applyFilters(filters);
                        },
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (!_loading && _error == null && _hosts.isEmpty)
            Card(
              child: ListTile(
                leading: const Icon(Icons.search_off),
                title: Text(
                  _filters.isEmpty
                      ? 'No hosts to browse'
                      : 'No hosts match these filters',
                ),
                subtitle: Text(
                  _filters.isEmpty
                      ? 'Pull down to refresh.'
                      : 'Change your filters to broaden the search.',
                ),
                trailing: _filters.isEmpty
                    ? null
                    : TextButton(
                        onPressed: () {
                          _applyFilters(const {});
                        },
                        child: const Text('Clear'),
                      ),
              ),
            ),
          for (final host in _hosts.values)
            DiscoveryHostCard(
              host: host,
              onOpen: () async {
                final blocked = await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => HostDetailScreen(
                      token: widget.token,
                      hostId: host.id,
                      account: widget.account,
                    ),
                  ),
                );
                if (mounted && blocked == true) {
                  setState(() => _hosts.remove(host.id));
                  await _load(1);
                }
              },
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
