import 'dart:async';

import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';

class HostDashboard extends StatefulWidget {
  const HostDashboard({required this.token, super.key});

  final String token;

  @override
  State<HostDashboard> createState() => _HostDashboardState();
}

class _HostDashboardState extends State<HostDashboard>
    with WidgetsBindingObserver {
  final _http = http.Client();
  Timer? _heartbeat;
  HostAvailability? _availability;
  String? _error;
  bool _busy = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _refresh(heartbeat: _foreground);
    _syncTimer();
  }

  void _syncTimer() {
    _heartbeat?.cancel();
    _heartbeat = _foreground
        ? Timer.periodic(const Duration(seconds: 40), (_) {
            if (_availability?.online == true)
              _refresh(heartbeat: true, quiet: true);
          })
        : null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _syncTimer();
    if (_foreground) _refresh(heartbeat: true);
  }

  Future<void> _refresh({
    Map<String, bool>? changes,
    bool heartbeat = false,
    bool quiet = false,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      if (!quiet) _error = null;
    });
    try {
      final availability = await AuthClient(
        _http,
      ).hostAvailability(widget.token, changes: changes, heartbeat: heartbeat);
      if (mounted)
        setState(() {
          _availability = availability;
          _error = null;
        });
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not reach the backend. Try again.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _heartbeat?.cancel();
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final availability = _availability;
    return RefreshIndicator(
      onRefresh: () => _refresh(heartbeat: _foreground),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          const ScreenIntro(
            icon: Icons.sensors,
            title: 'Availability',
            description: 'Manage when customers can reach you.',
          ),
          if (availability == null && _busy)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (availability != null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: Chip(
                avatar: Icon(
                  _error != null
                      ? Icons.info_outline
                      : switch (availability.status) {
                          'available' => Icons.check_circle_outline,
                          'busy' => Icons.schedule,
                          'online' => Icons.check_circle_outline,
                          _ => Icons.pause_circle_outline,
                        },
                  size: 18,
                ),
                label: Text(
                  _error == null
                      ? switch (availability.status) {
                          'available' => 'Available',
                          'busy' => 'Busy',
                          'online' => 'Online · No services enabled',
                          _ => 'Offline',
                        }
                      : 'Status unavailable',
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Go online'),
              subtitle: !availability.canGoOnline
                  ? const Text(
                      'Age verification is required before you can go online.',
                    )
                  : const Text(
                      'Presence stays active while Connecto is in the foreground.',
                    ),
              value: availability.online && availability.canGoOnline,
              onChanged: _busy || !availability.canGoOnline
                  ? null
                  : (value) => _refresh(changes: {'online': value}),
            ),
            const Divider(),
            Text('Services', style: Theme.of(context).textTheme.titleMedium),
            for (final (label, icon, key, enabled) in [
              (
                'Chat',
                Icons.chat_bubble_outline,
                'chatEnabled',
                availability.chat,
              ),
              (
                'Audio calls',
                Icons.call_outlined,
                'audioEnabled',
                availability.audio,
              ),
              (
                'Video calls',
                Icons.videocam_outlined,
                'videoEnabled',
                availability.video,
              ),
            ])
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(icon),
                title: Text(label),
                value: enabled,
                onChanged: _busy
                    ? null
                    : (value) => _refresh(changes: {key: value}),
              ),
          ],
          if (_error case final error?) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _busy
                    ? null
                    : () => _refresh(heartbeat: _foreground),
                child: const Text('Refresh status'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
