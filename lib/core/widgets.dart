import 'package:flutter/material.dart';

import 'theme.dart';

/// Profile picture: the image if there is one, otherwise the first letter on a color that is fixed per name
/// + a green dot if the user is online
class Avatar extends StatelessWidget {
  const Avatar({super.key, required this.name, this.url, this.radius = 24, this.online = false, this.isGroup = false});

  final String name;
  final String? url;
  final double radius;
  final bool online;
  final bool isGroup;

  // A fixed color per name: hashCode gives the same number for the same name, and the remainder over the number of colors picks one
  static const _palette = [
    Color(0xFF5B3CC4),
    Color(0xFF0EA5E9),
    Color(0xFF14B8A6),
    Color(0xFFF97316),
    Color(0xFFE11D48),
    Color(0xFF84CC16),
    Color(0xFFA855F7),
    Color(0xFFEAB308),
  ];

  @override
  Widget build(BuildContext context) {
    final color = _palette[name.hashCode.abs() % _palette.length];
    final initial = name.isEmpty ? '?' : String.fromCharCode(name.runes.first).toUpperCase();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        CircleAvatar(
          radius: radius,
          backgroundColor: color.withValues(alpha: 0.18),
          foregroundImage: url != null ? NetworkImage(url!) : null,
          child: isGroup
              ? Icon(Icons.groups_rounded, color: color, size: radius)
              : Text(initial, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: radius * 0.8)),
        ),
        if (online)
          PositionedDirectional(
            end: 0,
            bottom: 0,
            child: Container(
              // The dot is about a quarter of the avatar's diameter so it looks right at every size
              width: radius * 0.55,
              height: radius * 0.55,
              decoration: BoxDecoration(
                color: const Color(0xFF22C55E),
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2),
              ),
            ),
          ),
      ],
    );
  }
}

/// Number badge (unread message count)
class CountBadge extends StatelessWidget {
  const CountBadge(this.count, {super.key});
  final int count;

  @override
  Widget build(BuildContext context) {
    if (count <= 0) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      constraints: const BoxConstraints(minWidth: 22),
      decoration: BoxDecoration(color: AppTheme.accent, borderRadius: BorderRadius.circular(12)),
      child: Text(
        count > 99 ? '99+' : '$count',
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// A friendly empty state
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.subtitle});
  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 64, color: scheme.primary.withValues(alpha: 0.5)),
          const SizedBox(height: 12),
          Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
          if (subtitle != null) ...[
            const SizedBox(height: 6),
            Text(subtitle!, style: TextStyle(color: scheme.onSurfaceVariant), textAlign: TextAlign.center),
          ],
        ]),
      ),
    );
  }
}
