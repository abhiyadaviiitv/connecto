import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design/host_portrait.dart';
import '../design/money.dart';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../calls/calls_screen.dart';
import '../chat/chat_api.dart';
import '../chat/chat_screen.dart';

class HostDetailScreen extends StatefulWidget {
  const HostDetailScreen({
    required this.token,
    required this.hostId,
    required this.account,
    this.avatarUrl,
    super.key,
  });

  final String token;
  final String hostId;
  final String? avatarUrl;
  final SignedInAccount account;

  @override
  State<HostDetailScreen> createState() => _HostDetailScreenState();
}

class _HostDetailScreenState extends State<HostDetailScreen> {
  final _http = http.Client();
  late var _details = _load();
  bool _openingChat = false;
  bool _safetyBusy = false;

  Future<
    ({
      DiscoveredHost host,
      List<String> categories,
      double? rating,
      int ratingCount,
      List<HostRate> rates,
      String? brandId,
      Set<String> availableServices,
    })
  >
  _load() => AuthClient(_http).hostDetails(widget.token, widget.hostId);

  Future<void> _safetyAction(String action, String hostName) async {
    setState(() => _safetyBusy = true);
    final report = action == 'report';
    final form = GlobalKey<FormState>();
    var reason = '';
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(report ? 'Report $hostName' : 'Block $hostName?'),
          scrollable: true,
          content: report
              ? Form(
                  key: form,
                  child: TextFormField(
                    decoration: const InputDecoration(
                      labelText: 'What happened?',
                    ),
                    maxLength: 500,
                    maxLines: 4,
                    onChanged: (value) => reason = value.trim(),
                    validator: (_) => reason.length < 5
                        ? 'Enter at least 5 characters.'
                        : null,
                  ),
                )
              : const Text(
                  'This prevents new calls and chats between your accounts.',
                ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (report && !form.currentState!.validate()) return;
                Navigator.pop(context, true);
              },
              child: Text(report ? 'Submit report' : 'Block'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      final response = await _http
          .post(
            AuthClient.endpoint('/api/safety'),
            headers: {
              'Authorization': 'Bearer ${widget.token}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'action': action,
              'targetId': widget.hostId,
              if (report) 'reason': reason,
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 204) {
        throw const SignInFailure('Could not save the request. Try again.');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(report ? 'Report sent for review.' : 'Host blocked.'),
        ),
      );
      if (!report) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not save the request. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _safetyBusy = false);
    }
  }

  Future<void> _openChat(DiscoveredHost host, String brandId) async {
    setState(() => _openingChat = true);
    final api = ChatApi(_http);
    try {
      final conversation = await api.open(brandId, host.id);
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ChatThread(
            api: api,
            conversation: conversation,
            peerLabel: conversation.peerDisplayName,
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is SignInFailure
          ? error.message
          : 'Could not start chat.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _openingChat = false);
    }
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Host profile')),
      body: SafeArea(
        child: FutureBuilder(
          future: _details,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting)
              return const Center(child: CircularProgressIndicator());
            final details = snapshot.data;
            if (details == null) {
              final error = snapshot.error;
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      error is SignInFailure
                          ? error.message
                          : 'Could not load the host profile.',
                    ),
                    TextButton(
                      onPressed: () => setState(() => _details = _load()),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              );
            }
            final host = details.host;
            final brandId = details.brandId;
            final android =
                !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        HostPortrait(
                          name: host.name,
                          avatarUrl: widget.avatarUrl,
                          size: 72,
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                host.name,
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineSmall,
                              ),
                              if (host.location.isNotEmpty) Text(host.location),
                              const SizedBox(height: 4),
                              Text(
                                details.availableServices.isEmpty
                                    ? 'Currently unavailable'
                                    : 'Available now',
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (host.languages.isNotEmpty) Text(host.languages.join(' · ')),
                if (details.categories.isNotEmpty)
                  Text(details.categories.join(' · ')),
                if (details.rating case final rating?)
                  Text(
                    '${rating.toStringAsFixed(1)} / 5 (${details.ratingCount})',
                  ),
                if (host.bio.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(host.bio),
                  ),
                if (brandId != null && android && kDebugMode)
                  FilledButton.icon(
                    onPressed:
                        _openingChat ||
                            _safetyBusy ||
                            !details.availableServices.contains('chat')
                        ? null
                        : () => _openChat(host, brandId),
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Chat'),
                  ),
                Text(
                  'Start a conversation',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (details.rates.isEmpty)
                  const Text('No approved rates are currently listed.'),
                for (final rate in details.rates)
                  ListTile(
                    enabled: details.availableServices.contains(rate.service),
                    onTap:
                        !_safetyBusy &&
                            brandId != null &&
                            rate.rateVersion != null &&
                            details.availableServices.contains(rate.service) &&
                            (rate.service == 'audio' ||
                                (rate.service == 'video' && android))
                        ? () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => CallsScreen(
                                account: widget.account,
                                request: (
                                  hostId: host.id,
                                  brandId: brandId,
                                  service: rate.service,
                                  rateVersion: rate.rateVersion!,
                                ),
                              ),
                            ),
                          )
                        : null,
                    contentPadding: EdgeInsets.zero,
                    title: Text(switch (rate.service) {
                      'audio' => 'Audio call',
                      'video' => 'Video call',
                      _ => 'Chat',
                    }),
                    trailing: Text(
                      '${formatPaise(rate.amountPaise)} / ${rate.unit}',
                    ),
                  ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _safetyBusy
                          ? null
                          : () => _safetyAction('report', host.name),
                      icon: const Icon(Icons.flag_outlined),
                      label: const Text('Report host'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _safetyBusy
                          ? null
                          : () => _safetyAction('block', host.name),
                      icon: const Icon(Icons.block),
                      label: const Text('Block host'),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
