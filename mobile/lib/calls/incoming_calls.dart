import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../brand.dart';
import '../design/guftagu_host_theme.dart';
import 'call_client.dart';
import 'calls_screen.dart';

class IncomingCalls extends StatefulWidget {
  const IncomingCalls({
    required this.account,
    required this.child,
    this.client,
    this.brand,
    super.key,
  });

  final SignedInAccount account;
  final Widget child;
  @visibleForTesting
  final CallClient? client;
  final Brand? brand;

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
      final brand = widget.brand ?? Brand.current;
      final banner = OverlayEntry(
        builder: (context) {
          final panel = _CallBanner(
            brand: brand,
            call: call,
            accept: () => _answer(call.id, 'accept', peerName: call.callerName),
            decline: () => _answer(call.id, 'decline'),
          );
          if (brand == Brand.connecto) {
            return Positioned(
              top: 0,
              left: 12,
              right: 12,
              child: SafeArea(
                bottom: false,
                minimum: const EdgeInsets.only(top: 8),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: panel,
                  ),
                ),
              ),
            );
          }
          return Positioned.fill(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const ModalBarrier(dismissible: false, color: Colors.black54),
                SafeArea(
                  minimum: const EdgeInsets.all(16),
                  child: Align(
                    alignment: brand == Brand.demoB
                        ? Alignment.bottomCenter
                        : Alignment.center,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460),
                      child: SingleChildScrollView(child: panel),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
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

  Future<void> _answer(String id, String action, {String? peerName}) async {
    if (!mounted || _answering) return;
    _answering = true;
    _removeBanner();
    try {
      final call = await _client.act(id, action);
      if (mounted && action == 'accept' && call.status == 'accepted') {
        unawaited(
          Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => CallsScreen(
                account: widget.account,
                initialCall: call,
                peerName: peerName,
              ),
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
    required this.brand,
    required this.call,
    required this.accept,
    required this.decline,
  });

  final Brand brand;
  final CallSession call;
  final VoidCallback accept;
  final VoidCallback decline;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final video = call.service == 'video';
    final compact = brand == Brand.connecto;
    final avatar = CircleAvatar(
      radius: compact ? 19 : 31,
      backgroundColor: brand == Brand.demoB ? guftaguCoral : guftaguMint,
      foregroundColor: guftaguTeal,
      child: const Icon(Icons.person),
    );
    final details = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: compact
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        Text(
          call.callerName ?? 'Guftagu caller',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: compact ? TextAlign.start : TextAlign.center,
          style: text.titleMedium?.copyWith(
            color: compact ? guftaguCream : guftaguInk,
          ),
        ),
        Text(
          video ? 'Incoming video call' : 'Incoming audio call',
          textAlign: compact ? TextAlign.start : TextAlign.center,
          style: text.bodySmall?.copyWith(
            color: compact ? guftaguMint : guftaguInk,
          ),
        ),
      ],
    );
    final acceptIcon = video ? Icons.videocam : Icons.call;
    final radius = BorderRadius.circular(compact ? 28 : 26);
    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        color: guftaguCream,
        elevation: 8,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: DecoratedBox(
          decoration: compact
              ? const BoxDecoration(gradient: guftaguPanel)
              : guftaguBackdrop,
          child: Padding(
            padding: compact
                ? const EdgeInsets.all(10)
                : const EdgeInsets.all(20),
            child: compact
                ? Row(
                    children: [
                      avatar,
                      const SizedBox(width: 8),
                      Expanded(child: details),
                      IconButton.filled(
                        tooltip: 'Accept call',
                        style: IconButton.styleFrom(
                          backgroundColor: guftaguMint,
                          foregroundColor: guftaguTeal,
                        ),
                        onPressed: accept,
                        icon: Icon(acceptIcon),
                      ),
                      const SizedBox(width: 4),
                      IconButton.filled(
                        tooltip: 'Decline call',
                        style: IconButton.styleFrom(
                          backgroundColor: guftaguCoral,
                          foregroundColor: const Color(0xFF822631),
                        ),
                        onPressed: decline,
                        icon: const Icon(Icons.call_end),
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(child: avatar),
                      const SizedBox(height: 10),
                      details,
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        style: guftaguActionStyle,
                        onPressed: accept,
                        icon: Icon(acceptIcon),
                        label: const Text('Accept call'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF822631),
                          minimumSize: const Size(0, 48),
                        ),
                        onPressed: decline,
                        icon: const Icon(Icons.call_end),
                        label: const Text('Decline call'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
