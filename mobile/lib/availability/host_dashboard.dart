import 'dart:async';

import 'package:flutter/material.dart';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../design/guftagu_host_theme.dart';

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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final eligible = availability?.canGoOnline ?? false;
    final isOnline = eligible && (availability?.online ?? false);
    final (status, background, foreground, statusIcon) = switch ((
      _error != null,
      availability?.status,
      eligible,
    )) {
      (true, _, _) => (
        'Unavailable',
        colors.errorContainer,
        colors.onErrorContainer,
        Icons.cloud_off_outlined,
      ),
      (false, _, false) => (
        availability == null ? 'Checking status' : 'Verification required',
        guftaguCoral,
        guftaguInk,
        Icons.info_outline,
      ),
      (false, 'busy', _) => ('Busy', guftaguCoral, guftaguInk, Icons.schedule),
      (false, 'available', _) => (
        'Available',
        guftaguMint,
        guftaguTeal,
        Icons.check_circle_outline,
      ),
      (false, 'online', _) => (
        'Online · No services',
        guftaguMint,
        guftaguTeal,
        Icons.wifi_tethering,
      ),
      _ => (
        'Offline',
        guftaguCream,
        guftaguInk,
        Icons.do_not_disturb_on_outlined,
      ),
    };
    final services = [
      (
        'Chat',
        Icons.chat_bubble_outline,
        'chatEnabled',
        availability?.chat ?? false,
      ),
      (
        'Audio calls',
        Icons.call_outlined,
        'audioEnabled',
        availability?.audio ?? false,
      ),
      (
        'Video calls',
        Icons.videocam_outlined,
        'videoEnabled',
        availability?.video ?? false,
      ),
    ];
    return Theme(
      data: theme.copyWith(
        colorScheme: colors.copyWith(
          primary: guftaguTeal,
          onPrimary: Colors.white,
          primaryContainer: guftaguMint,
        ),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(gradient: guftaguBackdrop),
        child: RefreshIndicator(
          color: guftaguTeal,
          onRefresh: () => _refresh(heartbeat: _foreground),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 28),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          gradient: guftaguPanel,
                          borderRadius: BorderRadius.circular(26),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x24133632),
                              blurRadius: 24,
                              offset: Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Semantics(
                              liveRegion: true,
                              child: Chip(
                                visualDensity: VisualDensity.compact,
                                side: BorderSide.none,
                                backgroundColor: background,
                                avatar: Icon(
                                  statusIcon,
                                  size: 17,
                                  color: foreground,
                                ),
                                label: Text(
                                  status,
                                  style: text.labelMedium?.copyWith(
                                    color: foreground,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Availability',
                              style: text.headlineMedium?.copyWith(
                                color: guftaguCream,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -.7,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Manage when customers can reach you.',
                              style: text.bodyMedium?.copyWith(
                                color: guftaguMint,
                              ),
                            ),
                            if (availability != null) ...[
                              const SizedBox(height: 14),
                              const Divider(color: Color(0x447DADA2)),
                              Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Go online',
                                          style: text.titleMedium?.copyWith(
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          !eligible
                                              ? 'Age verification is required before you can go online.'
                                              : 'Presence refreshes while Guftagu is open.',
                                          style: text.bodySmall?.copyWith(
                                            color: guftaguMint,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Semantics(
                                    label: 'Go online',
                                    child: Switch(
                                      value: isOnline,
                                      activeThumbColor: guftaguTeal,
                                      activeTrackColor: guftaguMint,
                                      onChanged: _busy || !eligible
                                          ? null
                                          : (value) => _refresh(
                                              changes: {'online': value},
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (availability == null && _busy)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Center(
                            child: CircularProgressIndicator(
                              color: guftaguTeal,
                            ),
                          ),
                        ),
                      if (availability != null) ...[
                        const SizedBox(height: 24),
                        Text(
                          'Service availability',
                          style: text.titleMedium?.copyWith(color: guftaguInk),
                        ),
                        const SizedBox(height: 10),
                        Material(
                          color: Colors.white,
                          shape: RoundedRectangleBorder(
                            side: const BorderSide(color: guftaguBorder),
                            borderRadius: BorderRadius.circular(22),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (final (index, (label, icon, key, enabled))
                                  in services.indexed) ...[
                                if (index > 0)
                                  const Divider(
                                    height: 1,
                                    indent: 16,
                                    endIndent: 16,
                                    color: guftaguBorder,
                                  ),
                                SwitchListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 3,
                                  ),
                                  activeThumbColor: guftaguTeal,
                                  activeTrackColor: guftaguMint,
                                  secondary: AnimatedContainer(
                                    duration:
                                        MediaQuery.disableAnimationsOf(context)
                                        ? Duration.zero
                                        : const Duration(milliseconds: 180),
                                    width: 42,
                                    height: 42,
                                    decoration: BoxDecoration(
                                      color: enabled
                                          ? guftaguMint
                                          : guftaguCream,
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: Icon(
                                      icon,
                                      color: enabled ? guftaguTeal : guftaguInk,
                                    ),
                                  ),
                                  title: Text(
                                    label,
                                    style: text.titleSmall?.copyWith(
                                      color: guftaguInk,
                                    ),
                                  ),
                                  subtitle: Text(enabled ? 'Enabled' : 'Off'),
                                  value: enabled,
                                  onChanged: _busy
                                      ? null
                                      : (value) =>
                                            _refresh(changes: {key: value}),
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
                              TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _refresh(heartbeat: _foreground),
                                child: const Text('Refresh status'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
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
