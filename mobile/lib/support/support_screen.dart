import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';
import '../design/customer_activity.dart';
import '../design/guftagu_host_theme.dart';

const _categories = {
  'recharge': (
    'Recharge related issues',
    Icons.account_balance_wallet_outlined,
  ),
  'safety': ('User report or block issues', Icons.shield_outlined),
  'cashback': ('Missing cashback or discount', Icons.local_offer_outlined),
  'takedown': ('Content takedown', Icons.flag_outlined),
  'other': ('Other issues', Icons.more_horiz),
  'grievance': (
    'Raise a concern with the Grievance Officer',
    Icons.gavel_outlined,
  ),
};

String _status(Object? value) => switch (value) {
  'in_progress' => 'In progress',
  'waiting_for_customer' => 'Waiting for customer',
  'resolved' => 'Resolved',
  'closed' => 'Closed',
  _ => 'Open',
};

String _requestId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

class _SupportApi {
  _SupportApi(this.client);

  final http.Client client;

  Future<http.Response> send(
    String method, {
    String? id,
    Map<String, String>? query,
    Object? body,
  }) async {
    final token = await (await NativeProviders.auth()).currentUser
        ?.getIdToken();
    if (token == null)
      throw const SignInFailure('Sign in again to access support.');
    final path = id == null
        ? '/api/account/support'
        : '/api/account/support/${Uri.encodeComponent(id)}';
    final request = http.Request(
      method,
      AuthClient.endpoint(path, query: query),
    )..headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await (() async => http.Response.fromStream(
      await client.send(request),
    ))().timeout(const Duration(seconds: 20));
    if (response.statusCode >= 200 && response.statusCode < 300)
      return response;
    try {
      final data = jsonDecode(response.body);
      final message = data['error']['message'];
      if (message is String) throw SignInFailure(message);
    } on SignInFailure {
      rethrow;
    } catch (_) {}
    throw const SignInFailure('Could not reach support. Try again.');
  }

  Future<Map<String, dynamic>> json(
    String method, {
    String? id,
    Map<String, String>? query,
    Object? body,
  }) async {
    final response = await send(method, id: id, body: body, query: query);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }
}

String _error(Object error) => error is SignInFailure
    ? error.message
    : 'Could not reach support. Try again.';

Future<Uint8List?> _pick(BuildContext context) async {
  try {
    final file = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 1440,
      maxHeight: 1440,
      imageQuality: 78,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    if (bytes.length <= 1_000_000) return bytes;
    throw const SignInFailure('Choose a screenshot smaller than 1 MB.');
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is SignInFailure
                ? error.message
                : 'Could not open the screenshot.',
          ),
        ),
      );
    }
    return null;
  }
}

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});
  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final _client = http.Client();
  late final _api = _SupportApi(_client);
  final _tickets = <Map<String, dynamic>>[];
  int? _nextPage;
  bool _loading = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  Future<void> _load([int page = 1]) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failure = null;
    });
    try {
      final result = await _api.json('GET', query: {'page': '$page'});
      if (!mounted) return;
      setState(() {
        if (page == 1) _tickets.clear();
        _tickets.addAll(
          (result['tickets'] as List).cast<Map<String, dynamic>>(),
        );
        _nextPage = result['nextPage'] as int?;
      });
    } catch (error) {
      if (mounted) setState(() => _failure = _error(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openTicket(String id) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _TicketThread(api: _api, id: id),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _raise(String category) async {
    final id = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => _RaiseTicket(api: _api, category: category),
      ),
    );
    if (mounted && id != null) await _openTicket(id);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: activityAppBar('Contact Us'),
    body: ActivityFeed(
      refresh: _load,
      children: [
        const ListTile(
          leading: Icon(Icons.support_agent, color: activityBlue),
          title: Text('How can we help you?'),
          subtitle: Text('Choose a topic to raise a support request.'),
        ),
        for (final entry in _categories.entries)
          Card(
            color: Colors.white,
            child: ListTile(
              leading: Icon(entry.value.$2, color: activityBlue),
              title: Text(entry.value.$1),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _raise(entry.key),
            ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(12, 16, 12, 4),
          child: Text('My tickets'),
        ),
        if (_loading) const LinearProgressIndicator(),
        if (_failure case final error?)
          ListTile(
            title: Text(error),
            trailing: TextButton(onPressed: _load, child: const Text('Retry')),
          ),
        if (!_loading && _failure == null && _tickets.isEmpty)
          const ListTile(title: Text('You haven’t submitted any tickets.')),
        for (final ticket in _tickets)
          Card(
            color: Colors.white,
            child: ListTile(
              title: Text(ticket['subject'] as String),
              subtitle: Text(_status(ticket['status'])),
              trailing: Icon(
                ticket['unread'] == true
                    ? Icons.mark_chat_unread_outlined
                    : Icons.chevron_right,
              ),
              onTap: () => _openTicket(ticket['id'] as String),
            ),
          ),
        if (_nextPage case final page?)
          TextButton(
            onPressed: _loading ? null : () => _load(page),
            child: const Text('Load more'),
          ),
      ],
    ),
  );
}

class _RaiseTicket extends StatefulWidget {
  const _RaiseTicket({required this.api, required this.category});
  final _SupportApi api;
  final String category;
  @override
  State<_RaiseTicket> createState() => _RaiseTicketState();
}

class _RaiseTicketState extends State<_RaiseTicket> {
  final _form = GlobalKey<FormState>();
  final _subject = TextEditingController();
  final _description = TextEditingController();
  final _transaction = TextEditingController();
  final _key = _requestId();
  Uint8List? _image;
  bool _busy = false;
  String? _failure;

  @override
  void dispose() {
    _subject.dispose();
    _description.dispose();
    _transaction.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _failure = null;
    });
    try {
      final result = await widget.api.json(
        'POST',
        body: {
          'requestId': _key,
          'category': widget.category,
          'subject': _subject.text.trim(),
          'description': _description.text.trim(),
          if (_transaction.text.trim().isNotEmpty)
            'transactionId': _transaction.text.trim(),
          if (_image case final image?) 'image': base64Encode(image),
        },
      );
      if (mounted) Navigator.pop(context, result['id'] as String);
    } catch (error) {
      if (mounted) setState(() => _failure = _error(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: activityAppBar('Raise a request'),
    body: DecoratedBox(
      decoration: guftaguBackdrop,
      child: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    color: Colors.white,
                    child: ListTile(
                      leading: Icon(
                        _categories[widget.category]!.$2,
                        color: activityBlue,
                      ),
                      title: Text(_categories[widget.category]!.$1),
                    ),
                  ),
                  TextFormField(
                    controller: _subject,
                    enabled: !_busy,
                    maxLength: 120,
                    decoration: const InputDecoration(labelText: 'Subject'),
                    validator: (input) => (input ?? '').trim().length < 3
                        ? 'Enter a subject.'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _description,
                    enabled: !_busy,
                    maxLines: 4,
                    maxLength: 2000,
                    decoration: const InputDecoration(
                      labelText: 'Describe your issue',
                    ),
                    validator: (input) => (input ?? '').trim().length < 5
                        ? 'Describe the problem.'
                        : null,
                  ),
                  if (const {'recharge', 'cashback'}.contains(widget.category))
                    TextFormField(
                      controller: _transaction,
                      enabled: !_busy,
                      maxLength: 128,
                      decoration: const InputDecoration(
                        labelText: 'Recharge order ID (optional)',
                      ),
                    ),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () async {
                            final selected = await _pick(context);
                            if (selected != null && mounted)
                              setState(() => _image = selected);
                          },
                    icon: const Icon(Icons.attach_file),
                    label: Text(
                      _image == null ? 'Add screenshot' : 'Replace screenshot',
                    ),
                  ),
                  if (_image case final image?)
                    Row(
                      children: [
                        Image.memory(
                          image,
                          width: 96,
                          height: 72,
                          fit: BoxFit.contain,
                        ),
                        IconButton(
                          onPressed: _busy
                              ? null
                              : () => setState(() => _image = null),
                          icon: const Icon(Icons.close),
                          tooltip: 'Remove screenshot',
                        ),
                      ],
                    ),
                  if (_failure case final error?)
                    Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: activityButtonStyle,
                    onPressed: _busy ? null : _submit,
                    icon: const Icon(Icons.send_outlined),
                    label: Text(_busy ? 'Submitting…' : 'Submit request'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _TicketThread extends StatefulWidget {
  const _TicketThread({required this.api, required this.id});
  final _SupportApi api;
  final String id;
  @override
  State<_TicketThread> createState() => _TicketThreadState();
}

class _TicketThreadState extends State<_TicketThread> {
  final _text = TextEditingController();
  late final Timer _timer;
  Map<String, dynamic>? _data;
  Uint8List? _attachment;
  String _messageKey = _requestId();
  String? _failure;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 12), (_) {
      if (ModalRoute.isCurrentOf(context) == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load({bool send = false, bool silent = false}) async {
    if (_busy || (send && _text.text.trim().isEmpty)) return;
    setState(() {
      _busy = true;
      if (!silent) _failure = null;
    });
    try {
      final data = await widget.api.json(
        send ? 'POST' : 'GET',
        id: widget.id,
        body: send
            ? {
                'requestId': _messageKey,
                'text': _text.text.trim(),
                if (_attachment case final bytes?) 'image': base64Encode(bytes),
              }
            : null,
      );
      if (!mounted) return;
      setState(() {
        _data = data;
        _failure = null;
        if (send) {
          _text.clear();
          _attachment = null;
          _messageKey = _requestId();
        }
      });
      final ticket = data['ticket'] as Map<String, dynamic>;
      if (ticket['unread'] == true) {
        unawaited(
          widget.api
              .send('PATCH', id: widget.id, body: data['readThrough'])
              .then<void>((_) {}, onError: (Object _) {}),
        );
      }
    } catch (error) {
      if (mounted && !silent) setState(() => _failure = _error(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openImage(String messageId) async {
    try {
      final image = await widget.api.send(
        'GET',
        id: widget.id,
        query: {'image': messageId},
      );
      if (mounted)
        await showDialog<void>(
          context: context,
          builder: (context) => Dialog(
            child: InteractiveViewer(child: Image.memory(image.bodyBytes)),
          ),
        );
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_error(error))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ticket = _data?['ticket'] as Map<String, dynamic>?;
    final entries =
        (_data?['entries'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final canReply =
        ticket != null &&
        !const {'closed', 'resolved'}.contains(ticket['status']);
    return Scaffold(
      appBar: activityAppBar(ticket?['subject'] as String? ?? 'Support ticket'),
      body: Column(
        children: [
          Expanded(
            child: ActivityFeed(
              refresh: _load,
              children: [
                if (ticket != null)
                  ListTile(
                    title: Text(_status(ticket['status'])),
                    subtitle: SelectableText(ticket['id'] as String),
                  ),
                if (_busy && ticket == null) const LinearProgressIndicator(),
                if (_failure case final error?)
                  ListTile(
                    title: Text(error),
                    trailing: TextButton(
                      onPressed: _load,
                      child: const Text('Retry'),
                    ),
                  ),
                if (ticket != null && entries.isEmpty)
                  ListTile(title: Text(ticket['latestMessage'] as String)),
                for (final message in entries)
                  Align(
                    alignment: message['author'] == 'customer'
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Card(
                      color: message['author'] == 'customer'
                          ? const Color(0xFFDFE8FF)
                          : Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              message['author'] == 'customer'
                                  ? 'You'
                                  : 'Guftagu Support',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(message['text'] as String),
                            if (message['attachment'] == true)
                              TextButton.icon(
                                onPressed: () =>
                                    _openImage(message['id'] as String),
                                icon: const Icon(Icons.image_outlined),
                                label: const Text('View screenshot'),
                              ),
                            if (DateTime.tryParse(
                                  message['createdAt'] as String,
                                )
                                case final time?)
                              Text(
                                '${MaterialLocalizations.of(context).formatShortDate(time.toLocal())} ${TimeOfDay.fromDateTime(time.toLocal()).format(context)}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (canReply)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: _attachment == null
                          ? 'Add screenshot'
                          : 'Remove screenshot',
                      icon: Icon(
                        _attachment == null ? Icons.attach_file : Icons.close,
                      ),
                      onPressed: _busy
                          ? null
                          : () async {
                              if (_attachment != null) {
                                setState(() => _attachment = null);
                                return;
                              }
                              final selected = await _pick(context);
                              if (selected != null && mounted)
                                setState(() => _attachment = selected);
                            },
                    ),
                    Expanded(
                      child: TextField(
                        controller: _text,
                        enabled: !_busy,
                        maxLength: 2000,
                        minLines: 1,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          hintText: 'Type a message',
                          counterText: '',
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _busy ? null : () => _load(send: true),
                      tooltip: 'Send',
                      icon: const Icon(Icons.send, color: activityBlue),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
