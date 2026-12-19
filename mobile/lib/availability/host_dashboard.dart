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
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isOnline =
        availability != null && availability.online && availability.canGoOnline;
    final (badgeBg, badgeFg, dotColor, badgeLabel) = switch ((
      _error != null,
      availability?.status,
    )) {
      (true, _) => (
        colors.errorContainer,
        colors.onErrorContainer,
        colors.error,
        'Status unavailable',
      ),
      (false, 'available') => (
        const Color(0xFFC2FFD2),
        const Color(0xFF00210F),
        const Color(0xFF006D3E),
        'Available',
      ),
      (false, 'busy') => (
        const Color(0xFFFFDBCA),
        const Color(0xFF331200),
        const Color(0xFF9B4500),
        'Busy',
      ),
      (false, 'online') => (
        colors.primaryContainer,
        colors.onPrimaryContainer,
        colors.primary,
        'Online · No services',
      ),
      _ => (
        colors.surfaceContainerHigh,
        colors.onSurfaceVariant,
        colors.outline,
        'Offline',
      ),
    };

    return DecoratedBox(
      decoration: BoxDecoration(gradient: profileBackdrop(colors)),
      child: RefreshIndicator(
      onRefresh: () => _refresh(heartbeat: _foreground),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Host Dashboard', style: text.titleLarge),
                    const SizedBox(height: 2),
                    Text(
                      'Manage when customers can reach you.',
                      style: text.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (availability != null)
                Semantics(
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: dotColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          badgeLabel,
                          style: text.labelSmall?.copyWith(
                            color: badgeFg,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          if (availability == null && _busy)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (availability != null) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isOnline
                    ? colors.primaryContainer
                    : colors.surfaceContainerLow,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isOnline ? colors.primary : colors.outlineVariant,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Accepting sessions',
                          style: text.titleMedium?.copyWith(
                            color: isOnline
                                ? colors.onPrimaryContainer
                                : colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          !availability.canGoOnline
                              ? 'Age verification is required before you can go online.'
                              : isOnline
                              ? 'Customers can see you in Discover while Connecto is open.'
                              : 'Presence stays active while Connecto is in the foreground.',
                          style: text.bodySmall?.copyWith(
                            color: isOnline
                                ? colors.onPrimaryContainer
                                : colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Switch(
                    value: isOnline,
                    onChanged: _busy || !availability.canGoOnline
                        ? null
                        : (value) => _refresh(changes: {'online': value}),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Service availability',
              style: text.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: colors.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: [
                  for (final (index, label, icon, key, enabled) in [
                    (
                      0,
                      'Chat',
                      Icons.chat_bubble_outline,
                      'chatEnabled',
                      availability.chat,
                    ),
                    (
                      1,
                      'Audio calls',
                      Icons.call_outlined,
                      'audioEnabled',
                      availability.audio,
                    ),
                    (
                      2,
                      'Video calls',
                      Icons.videocam_outlined,
                      'videoEnabled',
                      availability.video,
                    ),
                  ]) ...[
                    if (index > 0)
                      Divider(height: 1, color: colors.outlineVariant),
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      secondary: Icon(
                        icon,
                        color: enabled
                            ? colors.primary
                            : colors.onSurfaceVariant,
                      ),
                      title: Text(
                        label,
                        style: text.labelLarge?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                      subtitle: Text(
                        enabled ? 'Enabled' : 'Off',
                        style: text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      value: enabled,
                      onChanged: _busy
                          ? null
                          : (value) => _refresh(changes: {key: value}),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (_error case final error?) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: colors.errorContainer,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: text.bodyMedium?.copyWith(
                        color: colors.onErrorContainer,
                      ),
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
              ),
            ),
          ],
        ],
      ),
      ),
    );
  }
}
