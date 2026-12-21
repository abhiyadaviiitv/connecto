import 'package:flutter/material.dart';

const activityBlue = Color(0xFF4778F5);
const activityInk = Color(0xFF101B3A);
const activityMuted = Color(0xFF625E75);
const activityGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFF8DDE8), Color(0xFFF0E8FF), Color(0xFFE5EBFF)],
  stops: [0, .42, .72],
);

AppBar activityAppBar(
  String title, {
  List<Widget>? actions,
  VoidCallback? onBack,
}) => AppBar(
  leading: onBack == null ? null : BackButton(onPressed: onBack),
  title: Text(title),
  actions: actions,
  backgroundColor: const Color(0xFFF8DDE8),
  foregroundColor: activityInk,
  surfaceTintColor: Colors.transparent,
);

ButtonStyle get activityButtonStyle => FilledButton.styleFrom(
  backgroundColor: activityBlue,
  foregroundColor: Colors.white,
  minimumSize: const Size(0, 48),
  shape: const StadiumBorder(),
);

class ActivityFeed extends StatelessWidget {
  const ActivityFeed({
    super.key,
    required this.refresh,
    required this.children,
    this.empty,
  });

  final Future<void> Function() refresh;
  final List<Widget> children;
  final Widget? empty;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(gradient: activityGradient),
    child: SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: RefreshIndicator(
            onRefresh: refresh,
            child: CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (empty case final content?)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: content),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    sliver: SliverList.list(children: children),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class EmptyActivity extends StatelessWidget {
  const EmptyActivity({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onDiscover,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onDiscover;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 112, color: activityInk),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(color: activityInk),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(color: activityMuted),
        ),
        if (onDiscover != null) ...[
          const SizedBox(height: 24),
          FilledButton.icon(
            style: activityButtonStyle,
            onPressed: onDiscover,
            icon: const Icon(Icons.phone_in_talk_outlined),
            label: const Text('Call Experts'),
          ),
        ],
      ],
    ),
  );
}
