import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';
import '../design/guftagu_host_theme.dart';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import 'chat_api.dart';

class ChatInbox extends StatefulWidget {
  const ChatInbox({required this.account, super.key});
  final SignedInAccount account;

  @override
  State<ChatInbox> createState() => _ChatInboxState();
}

class _ChatInboxState extends State<ChatInbox> {
  final _http = http.Client();
  late final _api = ChatApi(_http);
  final _host = TextEditingController(text: 'day5_host');
  late Future<List<ChatConversation>> _conversations = _api.list();
  bool _opening = false;
  String? _error;

  void _refresh() => setState(() => _conversations = _api.list());

  Future<void> _open(
    Future<ChatConversation> Function() getConversation,
  ) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _error = null;
    });
    try {
      final conversation = await getConversation();
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ChatThread(
            api: _api,
            conversation: conversation,
            peerLabel: conversation.peerDisplayName,
            host: widget.account.role == 'host',
          ),
        ),
      );
      if (mounted) _refresh();
    } on SignInFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not open the conversation.');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  void dispose() {
    _http.close();
    _host.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isCustomer = widget.account.role == 'customer';
    final host = widget.account.role == 'host';
    return Scaffold(
      appBar: AppBar(
        backgroundColor: host ? guftaguCream : null,
        title: host
            ? const Row(
                children: [GuftaguMark(), SizedBox(width: 8), Text('Chats')],
              )
            : const Text('Chats'),
        actions: [
          IconButton(
            tooltip: 'Refresh chats',
            onPressed: _opening ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: host ? guftaguBackdrop : null),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (host)
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: guftaguPanel,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.chat_bubble_outline,
                        color: guftaguCoral,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Conversations',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(color: guftaguCream),
                        ),
                      ),
                    ],
                  ),
                )
              else
                const ScreenIntro(
                  icon: Icons.chat_bubble_outline,
                  title: 'Conversations',
                ),
              if (isCustomer && widget.account.brandIds.isNotEmpty) ...[
                TextField(
                  controller: _host,
                  decoration: const InputDecoration(labelText: 'Host ID'),
                ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _opening
                      ? null
                      : () {
                          final host = _host.text.trim();
                          if (host.isEmpty) {
                            setState(() => _error = 'Enter a host ID.');
                            return;
                          }
                          unawaited(
                            _open(
                              () => _api.open(
                                widget.account.brandIds.first,
                                host,
                              ),
                            ),
                          );
                        },
                  child: const Text('Start chat'),
                ),
              ],
              if (_error != null) Text(_error!),
              FutureBuilder(
                future: _conversations,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError) {
                    return const Text(
                      'Could not load chats. Tap Refresh to retry.',
                    );
                  }
                  final chats = snapshot.data ?? [];
                  if (chats.isEmpty) {
                    return Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: host
                              ? Colors.white
                              : Theme.of(context)
                                    .colorScheme
                                    .surfaceContainerLow,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Text('No conversations yet.'),
                      ),
                    );
                  }
                  final colors = Theme.of(context).colorScheme;
                  return Card(
                    margin: const EdgeInsets.only(top: 12),
                    color: host ? Colors.white : colors.surfaceContainerLowest,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: host ? guftaguBorder : colors.outlineVariant,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (final (i, chat) in chats.indexed) ...[
                          if (i > 0)
                            Divider(height: 1, color: colors.outlineVariant),
                          ListTile(
                            leading: CircleAvatar(
                              backgroundColor: host
                                  ? guftaguMint
                                  : colors.primaryContainer,
                              child: Icon(
                                Icons.chat_bubble_outline,
                                color: host
                                    ? guftaguTeal
                                    : colors.onPrimaryContainer,
                                size: 18,
                              ),
                            ),
                            title: Text(chat.peerDisplayName),
                            trailing: Icon(
                              Icons.chevron_right,
                              color: colors.onSurfaceVariant,
                            ),
                            onTap: _opening
                                ? null
                                : () => _open(() async => chat),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ChatThread extends StatefulWidget {
  const ChatThread({
    required this.api,
    required this.conversation,
    required this.peerLabel,
    this.host = false,
    super.key,
  });
  final ChatApi api;
  final ChatConversation conversation;
  final String peerLabel;
  final bool host;

  @override
  State<ChatThread> createState() => _ChatThreadState();
}

class _ChatThreadState extends State<ChatThread> {
  final _draft = TextEditingController();
  final _messages = <int, ThreadMessage>{};
  final _images = <String, Future<Uint8List>>{};
  late final Timer _poll;
  int? _before;
  bool _started = false;
  bool _ended = false;
  bool _loading = false;
  bool _busy = false;
  String? _error;
  Map<String, String>? _pending;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    _poll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!_busy) unawaited(_load());
    });
  }

  Future<void> _load({bool older = false}) async {
    if (_loading || (_ended && !older) || (older && _before == null)) return;
    _loading = true;
    try {
      final page = await widget.api.messages(
        widget.conversation.id,
        before: older ? _before : null,
      );
      if (!mounted) return;
      setState(() {
        if (older || !_started) _before = page.nextBefore;
        _started = true;
        _ended = _ended || page.ended;
        for (final message in page.messages) {
          _messages[message.sequence] = message;
        }
        final pending = _pending;
        if (pending != null &&
            page.messages.any(
              (message) =>
                  message.mine &&
                  message.clientMessageId == pending['clientMessageId'],
            )) {
          _confirmSend(pending);
        }
        if (_error == 'Could not refresh the conversation.') _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _error = error is SignInFailure
            ? error.message
            : 'Could not refresh the conversation.',
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _newMessageId() {
    final random = Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 15) | 64;
    bytes[8] = (bytes[8] & 63) | 128;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  Future<void> _send(Map<String, String> content) async {
    if (_busy || _ended) return;
    final pending = _pending ??= {
      ...content,
      'clientMessageId': _newMessageId(),
    };
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await widget.api.send(widget.conversation.id, pending);
      if (!mounted) return;
      setState(() {
        _messages[message.sequence] = message;
        _confirmSend(pending);
      });
    } catch (error) {
      if (mounted && identical(_pending, pending))
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not confirm the send. Retry the same message.',
        );
      unawaited(_load());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _confirmSend(Map<String, String> pending) {
    if (!identical(_pending, pending)) return;
    if (pending['type'] == 'text') _draft.clear();
    _pending = null;
    _error = null;
  }

  Future<void> _pickImage() async {
    if (_busy || _ended || _pending != null) return;
    setState(() => _busy = true);
    Uint8List? bytes;
    try {
      final picked = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 80,
        requestFullMetadata: false,
      );
      if (picked == null || !mounted) return;
      if (await picked.length() > 2 * 1024 * 1024) {
        throw const SignInFailure('Choose an image smaller than 2 MB.');
      }
      bytes = await picked.readAsBytes();
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not open the image.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && bytes != null)
      await _send({'type': 'image', 'image': base64Encode(bytes)});
  }

  Future<void> _end() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('End this chat?'),
        content: const Text(
          'Both people can still read this conversation. Sending will be disabled.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Keep chatting'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('End chat'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy || _ended) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.api.end(widget.conversation.id);
      if (mounted) setState(() => _ended = true);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not end chat.',
        );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        unawaited(_load());
      }
    }
  }

  @override
  void dispose() {
    _poll.cancel();
    _draft.dispose();
    super.dispose();
  }

  Widget _image(ThreadMessage message) {
    final image = _images[message.id];
    if (image == null) {
      return TextButton.icon(
        icon: const Icon(Icons.image_outlined),
        label: const Text('Show image'),
        onPressed: () => setState(
          () => _images[message.id] = widget.api.image(
            widget.conversation.id,
            message.id,
          ),
        ),
      );
    }
    return FutureBuilder(
      future: image,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return TextButton(
            onPressed: () => setState(() => _images.remove(message.id)),
            child: const Text('Image unavailable. Retry'),
          );
        }
        if (!snapshot.hasData) return const CircularProgressIndicator();
        return Image.memory(
          snapshot.data!,
          fit: BoxFit.contain,
          semanticLabel: 'Chat image',
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final messages = _messages.values.toList()
      ..sort((a, b) => b.sequence.compareTo(a.sequence));
    final canSend = _started && !_busy && !_ended && _pending == null;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: widget.host ? guftaguCream : null,
        title: widget.host
            ? Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: guftaguMint,
                    foregroundColor: guftaguTeal,
                    child: Icon(Icons.person_outline),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      widget.peerLabel,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              )
            : Text(widget.peerLabel),
        actions: [
          IconButton(
            onPressed: _started && !_busy && !_ended ? _end : null,
            tooltip: 'End chat',
            icon: const Icon(Icons.stop_circle_outlined),
          ),
        ],
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: widget.host ? guftaguBackdrop : null,
        ),
        child: SafeArea(
          child: Column(
            children: [
              if (_loading && !_started) const LinearProgressIndicator(),
              if (_error case final error?)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.errorContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        style: TextStyle(color: colors.onErrorContainer),
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: messages.isEmpty && _started
                    ? const Center(child: Text('No messages yet.'))
                    : ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(16),
                        itemCount: messages.length + (_before == null ? 0 : 1),
                        itemBuilder: (context, index) {
                          if (index == messages.length) {
                            return TextButton(
                              onPressed: _loading
                                  ? null
                                  : () => _load(older: true),
                              child: const Text('Load earlier messages'),
                            );
                          }
                          final message = messages[index];
                          return Align(
                            alignment: message.mine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.sizeOf(context).width * .74,
                              ),
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: message.mine
                                    ? (widget.host
                                          ? guftaguTeal
                                          : colors.primaryContainer)
                                    : (widget.host
                                          ? Colors.white
                                          : colors.surfaceContainerHigh),
                                borderRadius: widget.host
                                    ? BorderRadius.only(
                                        topLeft: const Radius.circular(18),
                                        topRight: const Radius.circular(18),
                                        bottomLeft: Radius.circular(
                                          message.mine ? 18 : 5,
                                        ),
                                        bottomRight: Radius.circular(
                                          message.mine ? 5 : 18,
                                        ),
                                      )
                                    : BorderRadius.circular(16),
                              ),
                              child: message.text == null
                                  ? _image(message)
                                  : Text(
                                      message.text!,
                                      style: TextStyle(
                                        color: message.mine
                                            ? (widget.host
                                                  ? Colors.white
                                                  : colors.onPrimaryContainer)
                                            : colors.onSurface,
                                      ),
                                    ),
                            ),
                          );
                        },
                      ),
              ),
              if (_ended)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Chat ended'),
                )
              else if (_pending != null && _busy)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Sending…'),
                )
              else if (_pending != null)
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    TextButton(
                      onPressed: _busy ? null : () => _send(_pending!),
                      child: const Text('Retry message'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _pending = null),
                      child: const Text('Dismiss'),
                    ),
                  ],
                )
              else
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 12),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: canSend ? _pickImage : null,
                        tooltip: 'Attach image',
                        icon: const Icon(Icons.attach_file),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _draft,
                          enabled: canSend,
                          maxLength: 1000,
                          maxLines: 3,
                          minLines: 1,
                          decoration: const InputDecoration(
                            labelText: 'Message',
                            counterText: '',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: canSend
                            ? () {
                                final text = _draft.text.trim();
                                if (text.isNotEmpty)
                                  unawaited(
                                    _send({'type': 'text', 'text': text}),
                                  );
                              }
                            : null,
                        tooltip: 'Send message',
                        color: widget.host ? guftaguTeal : null,
                        icon: const Icon(Icons.send),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
