import 'package:material_ui/material_ui.dart';

abstract final class CampusSpacing {
  static const field = 16.0;
  static const section = 24.0;
  static const cardRadius = 16.0;
  static const pagePadding = EdgeInsets.fromLTRB(20, 16, 20, 24);
}

abstract final class CampusColors {
  static const purple = Color(0xFF7026A8);
  static const purpleDark = Color(0xFF492078);
  static const purpleLight = Color(0xFF9333EA);
  static const ink = Color(0xFF191229);
  static const inkMuted = Color(0xFF625B73);
  static const canvas = Color(0xFFFAF9FC);
  static const line = Color(0xFFE7DDF2);
  static const lavender = Color(0xFFF2E8FC);
  static const lavenderActive = Color(0xFFE8D5F7);
  static const greenBg = Color(0xFFDDF4E6);
  static const greenFg = Color(0xFF14552F);
  static const amberBg = Color(0xFFFFF0D4);
  static const amberFg = Color(0xFF8A5400);
  static const redBg = Color(0xFFFFE4EA);
  static const redFg = Color(0xFF8F2243);

  static const gradient = LinearGradient(
    colors: [Color(0xFF492078), Color(0xFF7026A8), Color(0xFF9333C7)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const cardGradient = LinearGradient(
    colors: [Color(0xFF7026A8), Color(0xFF9333C7)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const softGradient = LinearGradient(
    colors: [lavenderActive, canvas, Colors.white],
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
  );
}

class CampusBrandLockup extends StatelessWidget {
  const CampusBrandLockup({
    this.inverse = false,
    this.icon = Icons.school_rounded,
    this.logoSize = 42,
    this.fontSize = 22,
    super.key,
  });

  final bool inverse;
  final IconData icon;
  final double logoSize;
  final double fontSize;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'CampusConnect university student hub',
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          icon,
          size: logoSize,
          color: inverse ? Colors.white : CampusColors.purple,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text.rich(
            TextSpan(
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                letterSpacing: -fontSize * 0.045,
                color: inverse ? Colors.white : CampusColors.ink,
              ),
              children: [
                const TextSpan(text: 'Campus'),
                TextSpan(
                  text: 'Connect',
                  style: TextStyle(
                    color: inverse ? Colors.white : CampusColors.purple,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class CampusBrandTopBar extends StatelessWidget {
  const CampusBrandTopBar({
    this.trailing,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      children: [
        const Expanded(child: CampusBrandLockup(logoSize: 32, fontSize: 18)),
        ?trailing,
      ],
    ),
  );
}

class CampusPhotoBanner extends StatelessWidget {
  const CampusPhotoBanner({
    required this.imageAsset,
    required this.imageDescription,
    required this.child,
    this.height = 176,
    this.padding = const EdgeInsets.all(20),
    this.radius = 22,
    super.key,
  });

  final String imageAsset;
  final String imageDescription;
  final Widget child;
  final double height;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            imageAsset,
            fit: BoxFit.cover,
            alignment: Alignment.center,
            semanticLabel: imageDescription,
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Color(0xF2492078),
                  Color(0xCC63288D),
                  Color(0x356B2A93),
                ],
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: [0, 0.58, 1],
              ),
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    ),
  );
}

/// A reusable purple role/banner surface for screens that do not need a photo.
class CampusGradientBanner extends StatelessWidget {
  const CampusGradientBanner({
    required this.child,
    this.height = 176,
    this.padding = const EdgeInsets.all(20),
    this.radius = 22,
    super.key,
  });

  final Widget child;
  final double height;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(gradient: CampusColors.gradient),
          ),
          Positioned(
            top: -54,
            right: -18,
            child: Container(
              width: 154,
              height: 154,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.13),
                  width: 1.5,
                ),
              ),
            ),
          ),
          Positioned(
            right: 64,
            bottom: -68,
            child: Container(
              width: 136,
              height: 136,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.055),
              ),
            ),
          ),
          Padding(padding: padding, child: child),
        ],
      ),
    ),
  );
}

class CampusQuickAction extends StatelessWidget {
  const CampusQuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: CampusColors.lavender,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x142F1054),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
                child: Icon(icon, color: CampusColors.purple, size: 23),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: CampusColors.ink,
                  fontSize: 11,
                  height: 1.15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

IconData categoryIcon(String category) {
  final lower = category.toLowerCase();
  if (lower.contains('tech') ||
      lower.contains('code') ||
      lower.contains('software')) {
    return Icons.code_rounded;
  }
  if (lower.contains('eng')) {
    return Icons.settings_suggest_rounded;
  }
  if (lower.contains('art') ||
      lower.contains('photo') ||
      lower.contains('music')) {
    return Icons.palette_outlined;
  }
  if (lower.contains('sport') || lower.contains('fit')) {
    return Icons.sports_basketball_outlined;
  }
  if (lower.contains('entrepreneur') ||
      lower.contains('busin') ||
      lower.contains('innovat')) {
    return Icons.trending_up_rounded;
  }
  if (lower.contains('game')) {
    return Icons.sports_esports_outlined;
  }
  if (lower.contains('media')) {
    return Icons.camera_alt_outlined;
  }
  if (lower.contains('robot')) {
    return Icons.precision_manufacturing_outlined;
  }
  if (lower.contains('ai') || lower.contains('chip')) {
    return Icons.memory_rounded;
  }
  return Icons.groups_outlined;
}

class CampusVerifiedBadge extends StatelessWidget {
  const CampusVerifiedBadge({super.key, this.size = 18});

  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: CampusColors.purple,
      shape: BoxShape.circle,
    ),
    child: Icon(Icons.check, size: size * 0.7, color: Colors.white),
  );
}

class CampusHeader extends StatelessWidget {
  const CampusHeader(
    this.title,
    this.subtitle, {
    this.icon = Icons.school_outlined,
    this.trailing,
    this.branded = false,
    super.key,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Widget? trailing;
  final bool branded;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: CampusColors.gradient,
      borderRadius: BorderRadius.circular(24),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (branded)
              Flexible(
                child: CampusBrandLockup(
                  inverse: true,
                  icon: icon,
                  logoSize: 36,
                  fontSize: 18,
                ),
              )
            else
              CampusIconTile(icon, inverse: true),
            if (trailing != null) ...[const Spacer(), trailing!],
          ],
        ),
        const SizedBox(height: 14),
        Text(
          title,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
          ),
        ),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: const TextStyle(
              color: Color(0xFFF4E9FC),
              height: 1.45,
              fontSize: 14,
            ),
          ),
        ],
      ],
    ),
  );
}

class CampusIconTile extends StatelessWidget {
  const CampusIconTile(this.icon, {this.inverse = false, super.key});

  final IconData icon;
  final bool inverse;

  @override
  Widget build(BuildContext context) => Container(
    width: 38,
    height: 38,
    decoration: BoxDecoration(
      color: inverse ? const Color(0x29FFFFFF) : CampusColors.lavender,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Icon(
      icon,
      size: 20,
      color: inverse ? Colors.white : CampusColors.purple,
    ),
  );
}

class CampusStatCard extends StatelessWidget {
  const CampusStatCard({
    required this.icon,
    required this.value,
    required this.label,
    this.onTap,
    super.key,
  });

  final IconData icon;
  final String value;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: CampusColors.line),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0C391B50),
                blurRadius: 14,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: CampusColors.lavender,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: CampusColors.purple, size: 20),
              ),
              const SizedBox(height: 10),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: CampusColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: CampusColors.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class CampusSectionHeader extends StatelessWidget {
  const CampusSectionHeader({
    required this.title,
    this.icon,
    this.actionLabel,
    this.onAction,
    super.key,
  });

  final String title;
  final IconData? icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, color: CampusColors.purple, size: 22),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: CampusColors.ink,
            ),
          ),
        ),
        if (actionLabel != null && onAction != null)
          TextButton(
            onPressed: onAction,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              minimumSize: const Size(48, 44),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  actionLabel!,
                  style: const TextStyle(
                    color: CampusColors.purple,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(width: 2),
                const Icon(
                  Icons.chevron_right,
                  size: 16,
                  color: CampusColors.purple,
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

class CampusStatus extends StatelessWidget {
  const CampusStatus(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, icon) = switch (label) {
      'Open' || 'Approved' || 'Confirmed' || 'Active' || 'Accepted' => (
        CampusColors.greenBg,
        CampusColors.greenFg,
        Icons.check_circle_outline,
      ),
      'Locked' || 'Pending' || 'Waitlisted' || 'Waiting List' => (
        CampusColors.amberBg,
        CampusColors.amberFg,
        Icons.hourglass_top_outlined,
      ),
      'Rejected' || 'Cancelled' || 'Application Rejected' => (
        CampusColors.redBg,
        CampusColors.redFg,
        Icons.cancel_outlined,
      ),
      'Archived' => (
        const Color(0xFFEDE9F2),
        const Color(0xFF554466),
        Icons.archive_outlined,
      ),
      _ when label.startsWith('Waitlisted') => (
        CampusColors.amberBg,
        CampusColors.amberFg,
        Icons.hourglass_top_outlined,
      ),
      _ => (const Color(0xFFEFDEFA), const Color(0xFF54158E), null),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: foreground),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: foreground,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CampusFeedback extends StatelessWidget {
  const CampusFeedback(
    this.message, {
    this.icon = Icons.info_outline,
    this.retry,
    this.retryLabel = 'Retry',
    super.key,
  });
  final String message;
  final IconData icon;
  final VoidCallback? retry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Card(
      color: icon == Icons.error_outline
          ? CampusColors.redBg
          : CampusColors.lavender,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  icon,
                  color: icon == Icons.error_outline
                      ? CampusColors.redFg
                      : CampusColors.purple,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
              ],
            ),
            if (retry != null)
              TextButton(onPressed: retry, child: Text(retryLabel)),
          ],
        ),
      ),
    ),
  );
}

class CampusDetailRow extends StatelessWidget {
  const CampusDetailRow(this.icon, this.label, this.value, {super.key});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CampusIconTile(icon),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.labelLarge),
              Text(value),
            ],
          ),
        ),
      ],
    ),
  );
}

class CampusBottomNavigation extends StatelessWidget {
  const CampusBottomNavigation({
    required this.index,
    required this.onSelect,
    super.key,
  });
  final int index;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: CampusColors.line, width: 1)),
      boxShadow: [
        BoxShadow(
          color: Color(0x0A000000),
          blurRadius: 10,
          offset: Offset(0, -2),
        ),
      ],
    ),
    child: NavigationBar(
      elevation: 0,
      backgroundColor: Colors.white,
      indicatorColor: CampusColors.lavenderActive,
      selectedIndex: index,
      onDestinationSelected: onSelect,
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home, color: CampusColors.purple),
          label: 'Home',
        ),
        NavigationDestination(
          icon: Icon(Icons.groups_outlined),
          selectedIcon: Icon(Icons.groups, color: CampusColors.purple),
          label: 'Clubs',
        ),
        NavigationDestination(
          key: ValueKey('open-calendar'),
          icon: Icon(Icons.calendar_month_outlined),
          selectedIcon: Icon(Icons.calendar_month, color: CampusColors.purple),
          label: 'Calendar',
        ),
        NavigationDestination(
          key: ValueKey('open-profile'),
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person, color: CampusColors.purple),
          label: 'Profile',
        ),
      ],
    ),
  );
}
