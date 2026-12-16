import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';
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
    super.key,
  });

  final String token;
  final String hostId;
  final SignedInAccount account;

  @override
  State<HostDetailScreen> createState() => _HostDetailScreenState();
}

class _HostDetailScreenState extends State<HostDetailScreen> {
  final _http = http.Client();
  late var _details = _load();
  bool _openingChat = false;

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
                ScreenIntro(
                  icon: Icons.person_outline,
                  title: host.name,
                  description: host.location.isEmpty ? null : host.location,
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
                            !details.availableServices.contains('chat')
                        ? null
                        : () => _openChat(host, brandId),
                    icon: const Icon(Icons.chat_bubble_outline),
                    label: const Text('Chat'),
                  ),
                Text(
                  'Approved rates',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (details.rates.isEmpty)
                  const Text('No approved rates are currently listed.'),
                for (final rate in details.rates)
                  ListTile(
                    enabled: details.availableServices.contains(rate.service),
                    onTap:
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
              ],
            );
          },
        ),
      ),
    );
  }
}
