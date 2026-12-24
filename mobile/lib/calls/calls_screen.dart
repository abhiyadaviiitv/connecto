import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import '../design/connecto_theme.dart';
import '../design/customer_activity.dart';
import '../design/guftagu_host_theme.dart';
import '../design/money.dart';
import '../discovery/online_host_search.dart';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import 'call_client.dart';
import 'call_room.dart';

class CallsScreen extends StatefulWidget {
  const CallsScreen({
    required this.account,
    this.request,
    this.onDiscover,
    this.initialCall,
    this.peerName,
    this.active = true,
    super.key,
  });
  final VoidCallback? onDiscover;
  final CallSession? initialCall;
  final String? peerName;
  final bool active;
  final SignedInAccount account;
  final ({String hostId, String brandId, String service, int rateVersion})?
  request;

  @override
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> with WidgetsBindingObserver {
  final _http = http.Client();
  late final _client = CallClient(_http);
  late final Timer _poll;
  Timer? _presence;
  bool _sendingPresence = false;
  String? _presenceError;
  CallSession? _call;
  String? _error;
  bool _busy = false;
  bool _checking = false;
  int _revision = 0;
  static final _openRooms = <String>{};
  String? _attemptedRoom;
  String? _peerName;

  bool get _isHost => widget.account.role == 'host';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _call = widget.initialCall;
    _peerName = widget.peerName;
    if (widget.request case final request?) {
      unawaited(_create(request.service));
    } else {
      unawaited(_refresh());
    }
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
    if (_isHost) {
      unawaited(_heartbeat());
      _presence = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _heartbeat(),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_isHost) unawaited(_heartbeat());
    unawaited(_refresh());
  }

  Future<void> _heartbeat() async {
    final state = WidgetsBinding.instance.lifecycleState;
    if (_sendingPresence ||
        (state != null && state != AppLifecycleState.resumed))
      return;
    _sendingPresence = true;
    try {
      await _client.refreshHostPresence();
      if (mounted && _presenceError != null)
        setState(() => _presenceError = null);
    } on CallFailure catch (error) {
      if (mounted) setState(() => _presenceError = error.message);
    } catch (_) {
      if (mounted)
        setState(() => _presenceError = 'Could not refresh host availability.');
    } finally {
      _sendingPresence = false;
    }
  }

  Future<void> _refresh() async {
    if (_busy || _checking) return;
    _checking = true;
    final revision = _revision;
    try {
      final previous = _call;
      final call = previous != null && previous.active
          ? await _client.getCall(previous.id)
          : await _client.activeCall();
      if (!mounted || revision != _revision) return;
      setState(() {
        if (call != null || previous == null || previous.active) _call = call;
      });
    } on CallFailure catch (error) {
      if (mounted && revision == _revision)
        setState(() => _error = error.message);
    } catch (_) {
      if (mounted && revision == _revision)
        setState(() => _error = 'Could not refresh calls.');
    } finally {
      _checking = false;
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    _revision++;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on CallFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted)
        setState(() => _error = 'Could not complete the call request.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        unawaited(_refresh());
      }
    }
  }

  Future<void> _create(
    String service, {
    String? selectedHost,
    ({String brandId, int rateVersion})? confirmedQuote,
  }) => _run(() async {
    final host = selectedHost ?? widget.request?.hostId;
    var rate = confirmedQuote?.rateVersion ?? widget.request?.rateVersion;
    var brandId = confirmedQuote?.brandId ?? widget.request?.brandId;
    if (host == null) throw const CallFailure('Choose an available host.');
    if (rate == null || brandId == null) {
      final token = widget.account.profileToken;
      if (token == null)
        throw const CallFailure('Sign in again before calling.');
      final details = await AuthClient(_http).hostDetails(token, host);
      _peerName = details.host.name;
      final rates = details.rates.where((item) => item.service == service);
      final quote = rates.firstOrNull;
      rate = quote?.rateVersion;
      brandId = details.brandId;
      if (rate == null ||
          brandId == null ||
          quote == null ||
          !details.availableServices.contains(service)) {
        throw const CallFailure('This host is unavailable for that call.');
      }
      if (!mounted) return;
      final accepted = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Start $service call with ${details.host.name}?'),
          content: Text('${formatPaise(quote.amountPaise)} / ${quote.unit}'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Call'),
            ),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
    }
    final key =
        'mobile-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
    _call = await _client.create(
      hostId: host,
      brandId: brandId,
      service: service,
      rateVersion: rate,
      key: key,
    );
  });

  Future<void> _act(String action) => _run(() async {
    final call = _call;
    if (call != null) {
      if (_isHost) _peerName = call.callerName ?? _peerName;
      _call = await _client.act(call.id, action);
    }
  });

  Future<void> _join(CallSession call) async {
    if (!mounted ||
        !widget.active ||
        _busy ||
        _call?.id != call.id ||
        _call?.readyToJoin != true ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused ||
        ModalRoute.of(context)?.isCurrent != true ||
        _attemptedRoom == call.id ||
        !_openRooms.add(call.id))
      return;
    _attemptedRoom = call.id;
    ({String brandId, int rateVersion})? upgrade;
    try {
      final upgraded = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => CallRoom(
            client: _client,
            call: call,
            host: _isHost,
            peerName: call.callerName ?? _peerName,
            confirmVideo:
                !_isHost &&
                    call.service == 'audio' &&
                    !kIsWeb &&
                    defaultTargetPlatform == TargetPlatform.android &&
                    call.hostId != null
                ? (roomContext) async {
                    final token = widget.account.profileToken;
                    if (token == null)
                      throw const CallFailure('Sign in again to start video.');
                    final details = await AuthClient(_http)
                        .hostDetails(token, call.hostId!);
                    final quote = details.rates
                        .where((rate) => rate.service == 'video')
                        .firstOrNull;
                    final brandId = details.brandId;
                    final version = quote?.rateVersion;
                    if (quote == null || brandId == null || version == null)
                      throw const CallFailure(
                        'Video is unavailable for this expert.',
                      );
                    if (!roomContext.mounted) return false;
                    final agreed = await showDialog<bool>(
                      context: roomContext,
                      builder: (dialog) => AlertDialog(
                        title: const Text('Switch to video?'),
                        content: Text(
                          'Your audio call will end. A new video call with ${details.host.name} costs ${formatPaise(quote.amountPaise)} / ${quote.unit}. The expert will need to accept it.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(dialog),
                            child: const Text('Keep audio'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(dialog, true),
                            child: const Text('Request video'),
                          ),
                        ],
                      ),
                    );
                    if (agreed != true) return false;
                    upgrade = (brandId: brandId, rateVersion: version);
                    _peerName = details.host.name;
                    return true;
                  }
                : null,
          ),
        ),
      );
      if (mounted && upgraded == true && upgrade != null) {
        await _create(
          'video',
          selectedHost: call.hostId,
          confirmedQuote: upgrade,
        );
      }
    } finally {
      _openRooms.remove(call.id);
      if (mounted) unawaited(_refresh());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll.cancel();
    _presence?.cancel();
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final call = _call;
    final ringing = call?.status == 'ringing';
    final accepted = call?.readyToJoin == true;
    if (widget.active &&
        call != null &&
        accepted &&
        !_busy &&
        _attemptedRoom != call.id) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(_join(call)),
      );
    }
    if (ringing && !_isHost) {
      return Scaffold(
        backgroundColor: const Color(0xFF112729),
        body: SafeArea(
          minimum: const EdgeInsets.all(22),
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CircleAvatar(
                  radius: 48,
                  backgroundColor: Color(0xFFBCEADD),
                  foregroundColor: Color(0xFF133A35),
                  child: Icon(Icons.person_outline, size: 46),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Calling?',
                  style: TextStyle(color: Color(0xFFBCEADD)),
                ),
                Text(
                  _peerName ?? 'Expert',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 48),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _act('end'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC33D54),
                  ),
                  icon: const Icon(Icons.call_end),
                  label: const Text('Cancel call'),
                ),
                if (_error case final error?)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      error,
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    final content = ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (call == null)
          EmptyActivity(
            icon: Icons.schedule_rounded,
            title: _isHost ? 'Waiting for calls' : 'Ready to talk?',
            subtitle: _isHost
                ? 'Incoming calls will appear here.'
                : 'Find an available expert to start a voice or video call.',
            onDiscover: widget.onDiscover,
          )
        else
          ScreenIntro(
            icon: Icons.call_outlined,
            title: 'Call status: ${call.status}',
          ),
        if (widget.request == null && !_isHost && !ringing && !accepted)
          OnlineHostSearch(
            account: widget.account,
            callsEnabled: !_busy,
            onCall: (host, service) => _create(service, selectedHost: host.id),
          ),
        if (widget.request case final request?)
          if (!ringing && !accepted && !_busy && _error != null)
            OutlinedButton(
              onPressed: () => _create(request.service),
              child: const Text('Retry call'),
            ),
        if (ringing && _isHost) ...[
          FilledButton.icon(
            style: guftaguActionStyle,
            icon: const Icon(Icons.call),
            onPressed: _busy ? null : () => _act('accept'),
            label: const Text('Accept'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF822631),
            ),
            onPressed: _busy ? null : () => _act('decline'),
            icon: const Icon(Icons.call_end),
            label: const Text('Decline'),
          ),
        ],
        if (accepted) ...[
          const Center(child: Text('Connecting to the room?')),
          OutlinedButton(
            onPressed: _busy ? null : () => _act('end'),
            child: const Text('End call'),
          ),
        ],
        if (_presenceError != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFFDBCA),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              _presenceError!,
              style: const TextStyle(color: Color(0xFF331200)),
            ),
          ),
        ],
        if (_error != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
            ),
          ),
        ],
      ],
    );
    return Scaffold(
      appBar: _isHost
          ? guftaguHostAppBar('Calls')
          : AppBar(title: const Text('Calls')),
      body: _isHost
          ? DecoratedBox(decoration: guftaguBackdrop, child: content)
          : content,
    );
  }
}
