import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design/host_portrait.dart';
import '../design/customer_activity.dart';
import '../support/support_screen.dart';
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
    this.audioFirst = false,
    super.key,
  });

  final String token;
  final String hostId;
  final String? avatarUrl;
  final bool audioFirst;
  final SignedInAccount account;

  @override
  State<HostDetailScreen> createState() => _HostDetailScreenState();
}

class _HostDetailScreenState extends State<HostDetailScreen> {
  final _http = http.Client();
  late var _details = _load();
  bool _openingChat = false;
  bool _safetyBusy = false;
  bool _confirming = false;
  bool? _favorite;
  bool _savingFavorite = false;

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

  Future<void> _toggleFavorite(bool saved) async {
    setState(() => _savingFavorite = true);
    try {
      await AuthClient(_http).setFavorite(widget.token, widget.hostId, !saved);
      if (mounted) setState(() => _favorite = !saved);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not update Favorites. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _savingFavorite = false);
    }
  }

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
  void initState() {
    super.initState();
    if (widget.audioFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          final details = await _details;
          if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
          final rate = details.rates
              .where((item) => item.service == 'audio')
              .firstOrNull;
          final brand = details.brandId;
          if (rate != null &&
              brand != null &&
              details.availableServices.contains('audio')) {
            await _startService(details.host, rate, brand);
          }
        } catch (_) {
          // The profile reports its own loading or availability error.
        }
      });
    }
  }

  String _serviceName(String service) => switch (service) {
    'chat' => 'Chat',
    'video' => 'Video call',
    _ => 'Audio call',
  };

  Future<void> _startService(
    DiscoveredHost host,
    HostRate rate,
    String brandId,
  ) async {
    if (_confirming || _openingChat || _safetyBusy) return;
    setState(() => _confirming = true);
    try {
      final latest = await _load();
      final current = latest.rates
          .where((item) => item.service == rate.service)
          .firstOrNull;
      if (!mounted) return;
      if (!latest.availableServices.contains(rate.service) ||
          current == null ||
          latest.brandId != brandId ||
          current.rateVersion != rate.rateVersion ||
          current.amountPaise != rate.amountPaise ||
          current.unit != rate.unit) {
        final refreshed = Future.value(latest);
        setState(() {
          _details = refreshed;
        });
        throw const SignInFailure(
          'Availability or pricing changed. Review the expert profile and try again.',
        );
      }
      final chat = rate.service == 'chat';
      if (!chat) {
        final response = await _http
            .get(
              AuthClient.endpoint('/api/wallet/balance'),
              headers: {'Authorization': 'Bearer ${widget.token}'},
            )
            .timeout(const Duration(seconds: 12));
        if (response.statusCode != 200)
          throw const SignInFailure('Could not check your wallet balance.');
        final balance =
            (jsonDecode(response.body) as Map<String, dynamic>)['paidPaise'];
        if (balance is! int || balance < (current.minimumPaidPaise ?? 1)) {
          throw const SignInFailure(
            'Add balance to your wallet before starting a call.',
          );
        }
      }
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(_serviceName(rate.service) + ' with ' + host.name + '?'),
          content: Text(
            chat
                ? 'Chat is available in this development build.'
                : '${formatPaise(rate.amountPaise)} / ${rate.unit}. Billed from your paid wallet balance.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      if (chat) {
        await _openChat(host, brandId);
      } else if (rate.rateVersion case final version?) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => CallsScreen(
              account: widget.account,
              peerName: host.name,
              request: (
                hostId: host.id,
                brandId: brandId,
                service: rate.service,
                rateVersion: version,
              ),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is SignInFailure
                  ? error.message
                  : 'Could not prepare the conversation.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _confirming = false);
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
      appBar: activityAppBar(
        'Expert Profile',
        actions: [
          FutureBuilder(
            future: _details,
            builder: (context, snapshot) {
              final host = snapshot.data?.host;
              if (host == null) return const SizedBox.shrink();
              final saved = _favorite ?? host.favorite;
              return IconButton(
                tooltip: saved ? 'Remove from Favorites' : 'Save to Favorites',
                onPressed: _savingFavorite
                    ? null
                    : () => _toggleFavorite(saved),
                icon: Icon(saved ? Icons.favorite : Icons.favorite_border),
              );
            },
          ),
        ],
      ),
      body: FutureBuilder(
        future: _details,
        builder: (context, snapshot) {
          final details = snapshot.data;
          Future<void> reload() async {
            final next = _load();
            setState(() {
              _details = next;
            });
            await next.then<void>((_) {}, onError: (Object _) {});
          }

          if (details == null) {
            return ActivityFeed(
              refresh: reload,
              children: const [],
              empty: snapshot.connectionState != ConnectionState.done
                  ? const CircularProgressIndicator()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          snapshot.error is SignInFailure
                              ? (snapshot.error as SignInFailure).message
                              : 'Could not load the expert profile.',
                        ),
                        TextButton(
                          onPressed: reload,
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
          final rates = [...details.rates];
          if (widget.audioFirst) {
            rates.sort(
              (a, b) => (a.service == 'audio' ? 0 : 1).compareTo(
                b.service == 'audio' ? 0 : 1,
              ),
            );
          }
          return ActivityFeed(
            refresh: reload,
            children: [
              Card(
                color: Colors.white,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      HostPortrait(
                        name: host.name,
                        avatarUrl: host.avatarUrl ?? widget.avatarUrl,
                        size: 92,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        host.name,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      if (host.age != null || host.location.isNotEmpty)
                        Text(
                          [
                            if (host.age != null) '${host.age} years',
                            if (host.location.isNotEmpty) host.location,
                          ].join(', '),
                        ),
                      if (host.languages.isNotEmpty)
                        Text(
                          host.languages.join(', '),
                          textAlign: TextAlign.center,
                        ),
                      const SizedBox(height: 4),
                      const Chip(
                        avatar: Icon(
                          Icons.verified,
                          size: 17,
                          color: activityBlue,
                        ),
                        label: Text('Approved expert'),
                      ),
                      Text(
                        details.availableServices.isEmpty
                            ? 'Currently unavailable'
                            : 'Available now',
                      ),
                    ],
                  ),
                ),
              ),
              if (host.bio.isNotEmpty)
                Card(
                  color: Colors.white,
                  child: ListTile(
                    title: const Text('About Me'),
                    subtitle: Text(host.bio),
                  ),
                ),
              if (details.categories.isNotEmpty)
                Card(
                  color: Colors.white,
                  child: ListTile(
                    title: const Text('Expertise'),
                    subtitle: Text(details.categories.join(', ')),
                  ),
                ),
              Card(
                color: Colors.white,
                child: ListTile(
                  leading: const Icon(Icons.star_outline, color: activityBlue),
                  title: const Text('Reviews'),
                  subtitle: Text(
                    details.rating == null
                        ? 'No ratings yet.'
                        : '${details.rating!.toStringAsFixed(1)} / 5 from ${details.ratingCount} ratings',
                  ),
                ),
              ),
              if (host.reviews.isNotEmpty)
                Card(
                  color: Colors.white,
                  child: ExpansionTile(
                    title: const Text('Recent ratings'),
                    children: [
                      for (final review in host.reviews)
                        ListTile(
                          dense: true,
                          leading: const Icon(
                            Icons.star_outline,
                            color: activityBlue,
                          ),
                          title: Text('${review.stars} / 5'),
                          trailing: Text(
                            MaterialLocalizations.of(context)
                                .formatShortDate(review.date.toLocal()),
                          ),
                        ),
                    ],
                  ),
                ),
              const Padding(
                padding: EdgeInsets.fromLTRB(12, 14, 12, 4),
                child: Text('Services & Charges'),
              ),
              if (rates.isEmpty)
                const ListTile(
                  title: Text('No approved rates are currently listed.'),
                ),
              for (final rate in rates)
                Card(
                  color: Colors.white,
                  child: ListTile(
                    leading: Icon(switch (rate.service) {
                      'chat' => Icons.chat_bubble_outline,
                      'video' => Icons.videocam_outlined,
                      _ => Icons.call_outlined,
                    }, color: activityBlue),
                    title: Text(_serviceName(rate.service)),
                    subtitle: Text(
                      '${formatPaise(rate.amountPaise)} / ${rate.unit}',
                    ),
                    trailing: FilledButton(
                      style: activityButtonStyle,
                      onPressed:
                          brandId == null ||
                              _openingChat ||
                              _safetyBusy ||
                              _confirming ||
                              !details.availableServices.contains(
                                rate.service,
                              ) ||
                              (rate.service == 'chat' &&
                                  (!android || !kDebugMode)) ||
                              (rate.service == 'video' && !android) ||
                              (rate.service != 'chat' &&
                                  rate.rateVersion == null)
                          ? null
                          : () => _startService(host, rate, brandId),
                      child: Text(_serviceName(rate.service)),
                    ),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => const SupportScreen()),
                ),
                icon: const Icon(Icons.support_agent),
                label: const Text('Contact Us'),
              ),
              Wrap(
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: _safetyBusy
                        ? null
                        : () => _safetyAction('report', host.name),
                    icon: const Icon(Icons.flag_outlined),
                    label: const Text('Report host'),
                  ),
                  TextButton.icon(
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
    );
  }
}
