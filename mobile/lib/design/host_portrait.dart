import 'package:flutter/material.dart';

class HostPortrait extends StatelessWidget {
  const HostPortrait({
    required this.name,
    this.avatarUrl,
    this.size = 64,
    super.key,
  });

  final String name;
  final String? avatarUrl;
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final url = Uri.tryParse(avatarUrl ?? '');
    final displayName = name.trim();
    final placeholder = ColoredBox(
      color: colors.secondaryContainer,
      child: Center(
        child: displayName.isEmpty
            ? Icon(Icons.person_outline, color: colors.onSecondaryContainer)
            : Text(
                displayName.characters.first.toUpperCase(),
                style: TextStyle(
                  color: colors.onSecondaryContainer,
                  fontSize: 24,
                ),
              ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox.square(
        dimension: size,
        child: url?.scheme == 'https'
            ? Image.network(
                url.toString(),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              )
            : placeholder,
      ),
    );
  }
}
