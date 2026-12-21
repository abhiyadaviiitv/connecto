import 'package:flutter/material.dart';

import '../auth/auth_client.dart';
import '../design/money.dart';
import '../design/customer_activity.dart';
import '../design/host_portrait.dart';

class DiscoveryHostCard extends StatelessWidget {
  const DiscoveryHostCard({
    required this.host,
    required this.onOpen,
    this.onCall,
    super.key,
  });

  final DiscoveredHost host;
  final VoidCallback onOpen;
  final VoidCallback? onCall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final age = host.age;
    final rating = host.rating;
    final status = switch (host.status) {
      'available' => 'Available',
      'busy' => 'Busy',
      'online' => 'Online',
      'offline' => 'Offline',
      _ => null,
    };
    final canCall =
        host.status == 'available' &&
        host.rates.any((rate) => rate.service == 'audio');
    return Card(
      color: Colors.white,
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HostPortrait(name: host.name, avatarUrl: host.avatarUrl),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          age == null ? host.name : '${host.name}, $age',
                          style: theme.textTheme.titleMedium,
                        ),
                        if (host.location.isNotEmpty)
                          Text(host.location, style: theme.textTheme.bodySmall),
                        if (host.languages.isNotEmpty)
                          Text(
                            host.languages.join(' · '),
                            style: theme.textTheme.bodySmall,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (status != null)
                    _label(
                      context,
                      status,
                      icon: Icons.circle,
                      color: host.status == 'available'
                          ? const Color(0xFFC2FFD2)
                          : colors.surfaceContainerHighest,
                    ),
                  if (host.featured)
                    _label(context, 'Featured', icon: Icons.auto_awesome),
                  if (rating != null)
                    _label(
                      context,
                      '${rating.toStringAsFixed(1)} (${host.ratingCount})',
                      icon: Icons.star_rounded,
                    ),
                  for (final category in host.categories)
                    _label(context, category),
                ],
              ),
              if (host.bio.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    host.bio,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final rate in host.rates)
                    _label(
                      context,
                      '${switch (rate.service) {
                        'audio' => 'Audio',
                        'video' => 'Video',
                        _ => 'Chat',
                      }} · ${formatPaise(rate.amountPaise)}/${rate.unit == 'minute' ? 'min' : 'msg'}',
                    ),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  style: activityButtonStyle,
                  onPressed: canCall ? onCall ?? onOpen : onOpen,
                  icon: const Icon(Icons.arrow_forward_rounded, size: 18),
                  label: Text(canCall ? 'Call Now' : 'View profile'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _label(
    BuildContext context,
    String text, {
    IconData? icon,
    Color? color,
  }) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Text.rich(
          TextSpan(
            children: [
              if (icon != null) ...[
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Icon(icon, size: 13),
                ),
                const TextSpan(text: ' '),
              ],
              TextSpan(text: text),
            ],
          ),
          style: theme.textTheme.labelSmall,
        ),
      ),
    );
  }
}
