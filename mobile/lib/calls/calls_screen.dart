import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';
import '../design/guftagu_host_theme.dart';
import '../design/money.dart';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import 'call_client.dart';
import 'call_room.dart';

class CallsScreen extends StatefulWidget {
  const CallsScreen({required this.account, this.request, super.key});
  final SignedInAccount account;
  final ({String hostId, String brandId, String service, int rateVersion})?
  request;

  @override
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> with WidgetsBindingObserver {
  final _http = http.Client();
  late final _client = CallClient(_http);
  final _host = TextEditingController(text: 'day5_host');
  late final Timer _poll;
  Timer? _presence;
  bool _sendingPresence = false;
  String? _presenceError;
  CallSession? _call;
  String? _error;
  bool _busy = false;
  bool _checking = false;
  int _revision = 0;

  bool get _isHost => widget.account.role == 'host';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
    if (state == AppLifecycleState.resumed && _isHost) unawaited(_heartbeat());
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

  Future<void> _create(String service) => _run(() async {
    final host = widget.request?.hostId ?? _host.text.trim();
    var rate = widget.request?.rateVersion;
    var brandId = widget.request?.brandId;
    if (host.isEmpty) throw const CallFailure('Enter a host ID.');
    if (rate == null || brandId == null) {
      final token = widget.account.profileToken;
      if (token == null)
        throw const CallFailure('Sign in again before calling.');
      final details = await AuthClient(_http).hostDetails(token, host);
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
          title: Text('Start $service call?'),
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
    if (call != null) _call = await _client.act(call.id, action);
  });

  Future<void> _join() => _run(() async {
    final call = _call;
    if (call == null ||
        (call.status != 'accepted' && call.status != 'connected'))
      return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CallRoom(client: _client, call: call, host: _isHost),
      ),
    );
  });

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll.cancel();
    _presence?.cancel();
    _host.dispose();
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final call = _call;
    final ringing = call?.status == 'ringing';
    final accepted = call?.status == 'accepted' || call?.status == 'connected';
    final content = ListView(
      padding: const EdgeInsets.all(24),
      children: [
        ScreenIntro(
          icon: Icons.call_outlined,
          title: call != null
              ? 'Call status: ${call.status}'
              : 'No active call',
          description: call == null && _isHost
              ? 'Waiting for incoming calls.'
              : null,
        ),
        if (kDebugMode &&
            widget.request == null &&
            !_isHost &&
            !ringing &&
            !accepted) ...[
          TextField(
            controller: _host,
            decoration: const InputDecoration(labelText: 'Test host ID'),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : () => _create('audio'),
            child: const Text('Request audio call'),
          ),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            OutlinedButton(
              onPressed: _busy ? null : () => _create('video'),
              child: const Text('Request video call'),
            ),
        ],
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
        if (ringing && !_isHost)
          OutlinedButton(
            onPressed: _busy ? null : () => _act('end'),
            child: const Text('Cancel call'),
          ),
        if (accepted) ...[
          FilledButton(
            style: _isHost ? guftaguActionStyle : null,
            onPressed: _busy ? null : _join,
            child: const Text('Join call'),
          ),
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
          ? DecoratedBox(
              decoration: const BoxDecoration(gradient: guftaguBackdrop),
              child: content,
            )
          : content,
    );
  }
}
