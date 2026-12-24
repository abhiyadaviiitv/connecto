import 'package:flutter/material.dart';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../design/customer_activity.dart';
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
  bool _matching = false;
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
    final filters = await Navigator.of(context).push<Map<String, String>>(
      MaterialPageRoute(
        builder: (_) => HostFilters(options: _options, current: _filters),
      ),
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

  Future<void> _openHost(DiscoveredHost host, {bool audioFirst = false}) async {
    final blocked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => HostDetailScreen(
          token: widget.token,
          hostId: host.id,
          avatarUrl: host.avatarUrl,
          account: widget.account,
          audioFirst: audioFirst,
        ),
      ),
    );
    if (mounted && (blocked == true || _filters['favoritesOnly'] == 'true')) {
      setState(() => _hosts.remove(host.id));
      await _load(1);
    }
  }

  Future<void> _match() async {
    if (_matching) return;
    setState(() => _matching = true);
    try {
      final result = await AuthClient(_http)
          .discoverHosts(widget.token, 1, filters: const {'random': 'true'});
      if (!mounted) return;
      final match = result.hosts.firstOrNull;
      if (match == null)
        throw const SignInFailure(
          'No experts are available for an audio call right now.',
        );
      await _openHost(match, audioFirst: true);
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is SignInFailure
                  ? error.message
                  : 'Could not find an available expert.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _matching = false);
    }
  }

  void _category(String? id, {bool featured = false}) {
    final filters = Map.of(_filters)
      ..remove('categoryId')
      ..remove('featuredOnly')
      ..remove('favoritesOnly')
      ..remove('myInterests');
    if (id != null) filters['categoryId'] = id;
    if (featured) filters['featuredOnly'] = 'true';
    _applyFilters(filters);
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nextPage = _nextPage;
    return ActivityFeed(
      refresh: () => _load(1),
      children: [
        Card(
          color: const Color(0xFFF4DBFA),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Connect & Make Friends',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: activityInk,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'See the rate before you call.',
                        style: TextStyle(color: activityMuted),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  style: activityButtonStyle,
                  onPressed: _matching ? null : _match,
                  icon: const Icon(Icons.shuffle, size: 18),
                  label: Text(_matching ? 'Matching...' : 'Random Call'),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _filters['favoritesOnly'] == 'true'
                      ? 'Favorites'
                      : _filters['myInterests'] == 'true'
                      ? 'My Interests'
                      : _filters['featuredOnly'] == 'true'
                      ? 'Featured Experts'
                      : 'Discover Experts',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    color: activityInk,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : _openFilters,
                icon: const Icon(Icons.tune, size: 18),
                label: const Text('Filters'),
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('All'),
                selected:
                    !_filters.containsKey('categoryId') &&
                    _filters['featuredOnly'] != 'true' &&
                    _filters['favoritesOnly'] != 'true' &&
                    _filters['myInterests'] != 'true',
                onSelected: _loading ? null : (_) => _category(null),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Featured'),
                selected: _filters['featuredOnly'] == 'true',
                onSelected: _loading
                    ? null
                    : (_) => _category(null, featured: true),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('Favorites'),
                avatar: const Icon(Icons.favorite_border, size: 16),
                selected: _filters['favoritesOnly'] == 'true',
                onSelected: _loading
                    ? null
                    : (_) => _applyFilters(const {'favoritesOnly': 'true'}),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('My Interests'),
                selected: _filters['myInterests'] == 'true',
                onSelected: _loading
                    ? null
                    : (_) => _applyFilters(const {'myInterests': 'true'}),
              ),
              for (final item in _options.categories.entries) ...[
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(item.value),
                  selected: _filters['categoryId'] == item.key,
                  onSelected: _loading ? null : (_) => _category(item.key),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 8),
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
                    : _filters['myInterests'] == 'true'
                    ? 'Add interests in Edit Profile to find hosts with matching tags.'
                    : _filters['favoritesOnly'] == 'true'
                    ? 'Save a host using the heart on their profile.'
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
            onOpen: () => _openHost(host),
            onCall: () => _openHost(host, audioFirst: true),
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
    );
  }
}
