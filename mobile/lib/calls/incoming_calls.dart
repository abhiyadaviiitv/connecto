import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import 'call_client.dart';
import 'calls_screen.dart';

class IncomingCalls extends StatefulWidget {
  const IncomingCalls({
    required this.account,
    required this.child,
    this.client,
    super.key,
  });

  final SignedInAccount account;
  final Widget child;
  @visibleForTesting
  final CallClient? client;

  @override
  State<IncomingCalls> createState() => _IncomingCallsState();
}

class _IncomingCallsState extends State<IncomingCalls>
    with WidgetsBindingObserver {
  static const _android = MethodChannel('connecto/incoming_calls');
  final _http = http.Client();
  late final _client = widget.client ?? CallClient(_http);
  late final Timer _pollTimer;
  late final Timer _presenceTimer;
  StreamSubscription<RemoteMessage>? _pushes;
  Timer? _expiryTimer;
  OverlayEntry? _banner;
  String? _shownId;
  bool _foreground = true;
  bool _polling = false;
  bool _answering = false;
  bool _readingAction = false;

  bool get _androidDevice =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    if (_androidDevice) {
      _android.setMethodCallHandler((_) => _resume());
      _pushes = FirebaseMessaging.onMessage.listen((message) {
        if (message.data['event'] == 'incoming_call') unawaited(_poll());
      });
    }
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    _presenceTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refreshPresence(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_refreshPresence());
      unawaited(_resume());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(_refreshPresence());
      unawaited(_resume());
    } else {
      _removeBanner();
    }
  }

  Future<void> _refreshPresence() async {
    if (!mounted || !_foreground) return;
    try {
      await _client.refreshHostPresence();
    } catch (_) {
      // The next heartbeat retries independently of the incoming call lookup.
    }
  }

  Future<void> _resume() async {
    if (!mounted || !_foreground || _readingAction) return;
    if (_androidDevice) {
      _readingAction = true;
      try {
        final action = await _android.invokeMapMethod<String, String>(
          'takeAction',
        );
        final id = action?['id'];
        final choice = action?['choice'];
        if (mounted && id != null) {
          await _clearAndroid(id);
          if (choice == 'accept' || choice == 'decline') {
            await _answer(id, choice!);
          }
        }
      } on PlatformException {
        // A notification action failure should not stop the call banner.
      } finally {
        _readingAction = false;
      }
    }
    await _poll();
  }

  Future<void> _poll() async {
    if (!mounted || !_foreground || _polling || _answering) return;
    _polling = true;
    try {
      final call = await _client.activeCall();
      if (!mounted || !_foreground || _answering) return;
      if (call == null || call.status != 'ringing') {
        _removeBanner();
        return;
      }
      if (_shownId == call.id) return;
      _removeBanner();
      final remaining = call.ringingExpiresAt?.difference(DateTime.now());
      if (remaining != null && remaining <= Duration.zero) return;
      final overlay = Overlay.maybeOf(context, rootOverlay: true);
      if (overlay == null) return;
      final banner = OverlayEntry(
        builder: (context) => Positioned(
          top: 0,
          left: 12,
          right: 12,
          child: SafeArea(
            bottom: false,
            minimum: const EdgeInsets.only(top: 8),
            child: _CallBanner(
              call: call,
              accept: () => _answer(call.id, 'accept'),
              decline: () => _answer(call.id, 'decline'),
            ),
          ),
        ),
      );
      overlay.insert(banner);
      _banner = banner;
      _shownId = call.id;
      if (remaining != null) _expiryTimer = Timer(remaining, _removeBanner);
      unawaited(_clearAndroid(call.id, method: 'bannerPresented'));
    } on Exception {
      // Retry transient call lookup failures on the next poll.
    } finally {
      _polling = false;
    }
  }

  Future<void> _answer(String id, String action) async {
    if (!mounted || _answering) return;
    _answering = true;
    _removeBanner();
    try {
      final call = await _client.act(id, action);
      if (mounted && action == 'accept' && call.status == 'accepted') {
        unawaited(
          Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => CallsScreen(account: widget.account),
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not answer this call.')),
        );
      }
    } finally {
      _answering = false;
      unawaited(_poll());
    }
  }

  Future<void> _clearAndroid(String id, {String method = 'clear'}) async {
    if (!_androidDevice) return;
    try {
      await _android.invokeMethod<void>(method, {'id': id});
    } on PlatformException {
      // The notification will expire using its Android timeout.
    }
  }

  void _removeBanner() {
    _expiryTimer?.cancel();
    _banner?.remove();
    _banner?.dispose();
    _banner = null;
    _shownId = null;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_androidDevice) _android.setMethodCallHandler(null);
    unawaited(_pushes?.cancel());
    _pollTimer.cancel();
    _presenceTimer.cancel();
    _removeBanner();
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _CallBanner extends StatelessWidget {
  const _CallBanner({
    required this.call,
    required this.accept,
    required this.decline,
  });

  final CallSession call;
  final VoidCallback accept;
  final VoidCallback decline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      color: colors.surfaceContainerHigh,
      elevation: 8,
      borderRadius: BorderRadius.circular(40),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: colors.surfaceContainerHighest,
              foregroundColor: colors.onSurfaceVariant,
              child: const Icon(Icons.person),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    call.callerName ?? 'Connecto caller',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall,
                  ),
                  Text(
                    call.service == 'video'
                        ? 'Incoming video call'
                        : 'Incoming audio call',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            IconButton.filled(
              tooltip: 'Accept call',
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xff167443),
                foregroundColor: Colors.white,
              ),
              onPressed: accept,
              icon: const Icon(Icons.call),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              tooltip: 'Decline call',
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xffbb2c37),
                foregroundColor: Colors.white,
              ),
              onPressed: decline,
              icon: const Icon(Icons.call_end),
            ),
          ],
        ),
      ),
    );
  }
}
