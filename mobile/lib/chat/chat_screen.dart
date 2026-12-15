import 'dart:async';

import 'package:agora_chat_sdk/agora_chat_sdk.dart' hide ChatConversation;
import 'package:flutter/material.dart';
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
    return Scaffold(
      appBar: AppBar(
        title: const Text('Chats'),
        actions: [
          IconButton(
            tooltip: 'Refresh chats',
            onPressed: _opening ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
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
                            () =>
                                _api.open(widget.account.brandIds.first, host),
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
                if (chats.isEmpty) return const Text('No conversations yet.');
                return Column(
                  children: [
                    for (final chat in chats)
                      ListTile(
                        leading: const Icon(Icons.chat_bubble_outline),
                        title: Text(chat.peerDisplayName),
                        onTap: _opening ? null : () => _open(() async => chat),
                      ),
                  ],
                );
              },
            ),
          ],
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
    super.key,
  });
  final ChatApi api;
  final ChatConversation conversation;
  final String peerLabel;

  @override
  State<ChatThread> createState() => _ChatThreadState();
}

class _ChatThreadState extends State<ChatThread> {
  static Future<void> _previousSession = Future.value();
  final _sdk = ChatClient.getInstance;
  final _draft = TextEditingController();
  final _messages = <String, ChatMessage>{};
  final _sessionEnded = Completer<void>();
  late final _handlerId = 'connecto-chat-${identityHashCode(this)}';
  late final Future<void> _session;
  ChatCredentials? _credentials;
  Timer? _renewal;
  String? _error;
  String? _cursor;
  bool _starting = true;
  bool _ready = false;
  bool _loadingHistory = false;
  bool _sending = false;
  String? _pendingMessage;

  @override
  void initState() {
    super.initState();
    _session = _previousSession.then((_) => _runConnection());
    _previousSession = _session;
  }

  Future<void> _runConnection() async {
    if (!mounted) return;
    try {
      await _connect();
      await _sessionEnded.future;
    } finally {
      _sdk.chatManager.removeEventHandler(_handlerId);
      _sdk.chatManager.removeMessageEvent(_handlerId);
      try {
        if (_credentials != null) await _sdk.logout();
      } catch (_) {
        // The next connection checks and clears any remaining SDK login.
      }
    }
  }

  Future<void> _connect() async {
    try {
      final credentials = await widget.api.credentials(widget.conversation.id);
      if (!mounted) return;
      _credentials = credentials;
      await _sdk.init(
        ChatOptions.withAppId(credentials.appId, autoLogin: false),
      );
      await _sdk.startCallback();
      if (await _sdk.isLoginBefore()) await _sdk.logout();
      if (!mounted) return;
      _sdk.chatManager.addEventHandler(
        _handlerId,
        ChatEventHandler(onMessagesReceived: _mergeMessages),
      );
      _sdk.chatManager.addMessageEvent(
        _handlerId,
        ChatMessageEvent(
          onSuccess: (id, message) {
            if (!mounted || id != _pendingMessage) return;
            _mergeMessages([message]);
            _draft.clear();
            _finishSend();
          },
          onError: (id, message, error) {
            if (mounted && id == _pendingMessage) {
              _finishSend('Message could not be sent.');
            }
          },
        ),
      );
      await _sdk.loginWithToken(credentials.userId, credentials.token);
      if (!mounted) return;
      _scheduleRenewal(credentials);
      setState(() {
        _ready = true;
        _error = null;
      });
      await _history();
    } on SignInFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Could not connect to chat. Reopen this conversation to retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  void _scheduleRenewal(ChatCredentials credentials) {
    _renewal?.cancel();
    _renewal = Timer(
      credentials.expiresAt.difference(DateTime.now()) -
          const Duration(seconds: 45),
      _renew,
    );
  }

  Future<void> _renew() async {
    if (!mounted) return;
    try {
      final credentials = await widget.api.credentials(widget.conversation.id);
      if (!mounted) return;
      await _sdk.renewAgoraToken(credentials.token);
      if (mounted) _scheduleRenewal(credentials);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _ready = false;
        _error =
            'Chat connection expired. Reopen this conversation to reconnect.';
      });
      _sessionEnded.complete();
    }
  }

  void _mergeMessages(List<ChatMessage> messages) {
    if (!mounted) return;
    final credentials = _credentials!;
    setState(() {
      for (final message in messages) {
        final fromPeer =
            message.from == credentials.peerUserId &&
            message.to == credentials.userId;
        final toPeer =
            message.from == credentials.userId &&
            message.to == credentials.peerUserId;
        if ((fromPeer || toPeer) && message.body is ChatTextMessageBody) {
          _messages[message.msgId] = message;
        }
      }
    });
  }

  Future<void> _history({bool older = false}) async {
    if (_loadingHistory) return;
    setState(() => _loadingHistory = true);
    try {
      final page = await _sdk.chatManager.fetchHistoryMessagesByOption(
        _credentials!.peerUserId,
        ChatConversationType.Chat,
        cursor: older ? _cursor : null,
      );
      if (!mounted) return;
      _cursor = page.cursor;
      _mergeMessages(page.data);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load message history.');
    } finally {
      if (mounted) setState(() => _loadingHistory = false);
    }
  }

  void _finishSend([String? error]) {
    setState(() {
      _pendingMessage = null;
      _sending = false;
      _error = error;
    });
  }

  Future<void> _send() async {
    final text = _draft.text.trim();
    if (!_ready || _sending || text.isEmpty) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final message = ChatMessage.createTxtSendMessage(
        targetId: _credentials!.peerUserId,
        content: text,
      );
      _pendingMessage = message.msgId;
      await _sdk.chatManager.sendMessage(message);
    } catch (_) {
      if (mounted) _finishSend('Message could not be sent.');
    }
  }

  @override
  void dispose() {
    _renewal?.cancel();
    if (!_sessionEnded.isCompleted) _sessionEnded.complete();
    _draft.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final messages = _messages.values.toList()
      ..sort((a, b) => b.serverTime.compareTo(a.serverTime));
    final showOlder = _cursor?.isNotEmpty ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(widget.peerLabel)),
      body: SafeArea(
        child: Column(
          children: [
            if (_starting || _loadingHistory) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(_error!, style: TextStyle(color: colors.error)),
              ),
            Expanded(
              child: messages.isEmpty && _ready && !_loadingHistory
                  ? const Center(child: Text('No messages yet.'))
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(16),
                      itemCount: messages.length + (showOlder ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == messages.length) {
                          return TextButton(
                            onPressed: _loadingHistory || !_ready
                                ? null
                                : () => _history(older: true),
                            child: const Text('Load earlier messages'),
                          );
                        }
                        final message = messages[index];
                        final mine = message.from == _credentials?.userId;
                        return Align(
                          alignment: mine
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.sizeOf(context).width * .74,
                            ),
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: mine
                                  ? colors.primaryContainer
                                  : colors.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              (message.body as ChatTextMessageBody).content,
                              style: TextStyle(
                                color: mine
                                    ? colors.onPrimaryContainer
                                    : colors.onSurface,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _draft,
                      enabled: _ready && !_sending,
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
                    onPressed: _ready && !_sending ? _send : null,
                    tooltip: 'Send message',
                    icon: const Icon(Icons.send),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
