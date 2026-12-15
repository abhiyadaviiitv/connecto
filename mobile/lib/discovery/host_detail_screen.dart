import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';

class HostDetailScreen extends StatefulWidget {
  const HostDetailScreen({
    required this.token,
    required this.hostId,
    super.key,
  });

  final String token;
  final String hostId;

  @override
  State<HostDetailScreen> createState() => _HostDetailScreenState();
}

class _HostDetailScreenState extends State<HostDetailScreen> {
  final _http = http.Client();
  late var _details = _load();

  Future<
    ({
      DiscoveredHost host,
      List<String> categories,
      double? rating,
      int ratingCount,
      List<HostRate> rates,
    })
  >
  _load() => AuthClient(_http).hostDetails(widget.token, widget.hostId);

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
            return ListView(
              padding: const EdgeInsets.all(24),
              children: [
                Text(
                  host.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (host.location.isNotEmpty) Text(host.location),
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
                Text(
                  'Approved rates',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                if (details.rates.isEmpty)
                  const Text('No approved rates are currently listed.'),
                for (final rate in details.rates)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(switch (rate.service) {
                      'audio' => 'Audio call',
                      'video' => 'Video call',
                      _ => 'Chat',
                    }),
                    trailing: Text(
                      '₹${rate.amountPaise ~/ 100}.${(rate.amountPaise % 100).toString().padLeft(2, '0')} / ${rate.unit}',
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
