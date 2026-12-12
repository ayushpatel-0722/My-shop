import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_localizations.dart';
import '../../app/theme/app_theme.dart';
import '../constants/app_colors.dart';
import '../constants/app_spacing.dart';
import '../utils/responsive_extensions.dart';
import 'modern_button.dart';

/// Attractive responsive empty state shown when no active shops are live yet.
///
/// Replaces plain grey text with a branded "Coming Soon" hero card that works
/// cleanly on wide desktop browsers, tablets, mobile screens, and compact modals.
class ShopsComingSoonView extends StatelessWidget {
  const ShopsComingSoonView({super.key, this.onRefresh, this.compact = false});

  final VoidCallback? onRefresh;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isMobile = context.isMobile;
    final isDesktop = context.isDesktop;

    final cardBg = isDark ? AppTheme.surfaceDark : AppTheme.surfaceLight;
    final cardBorder = isDark ? AppTheme.borderDark : AppTheme.borderLight;
    final titleColor = isDark
        ? AppTheme.textPrimaryDark
        : AppTheme.textPrimaryLight;
    final subtitleColor = isDark
        ? AppTheme.textSecondaryDark
        : AppColors.slate600;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: compact ? 640 : 840),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 16 : (isMobile ? 16 : 24),
            vertical: compact ? 14 : (isDesktop ? 24 : 18),
          ),
          child: Container(
            width: double.infinity,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(compact ? 22 : 28),
              border: Border.all(color: cardBorder),
              boxShadow: isDark
                  ? null
                  : [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.08),
                        blurRadius: 32,
                        offset: const Offset(0, 14),
                      ),
                      BoxShadow(
                        color: AppColors.black.withValues(alpha: 0.04),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
            ),
            child: Stack(
              children: [
                // Subtle ambient corner highlights matching brand palette.
                Positioned(
                  top: -56,
                  right: -48,
                  child: _AmbientOrb(
                    size: compact ? 140 : 210,
                    color: AppColors.primary.withValues(
                      alpha: isDark ? 0.14 : 0.08,
                    ),
                  ),
                ),
                Positioned(
                  bottom: -64,
                  left: -52,
                  child: _AmbientOrb(
                    size: compact ? 130 : 190,
                    color: AppColors.secondary.withValues(
                      alpha: isDark ? 0.14 : 0.07,
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 20 : (isMobile ? 20 : 36),
                    vertical: compact ? 22 : (isMobile ? 24 : 28),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final wideInner = constraints.maxWidth >= 560;
                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _ComingSoonPill(
                            label: l10n.comingSoonBadge,
                            isDark: isDark,
                          ),
                          SizedBox(height: compact ? 14 : 16),
                          _ComingSoonEmblem(compact: compact, isDark: isDark),
                          SizedBox(height: compact ? 14 : 16),
                          Text(
                            l10n.comingSoonHeadline,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontSize: compact
                                  ? 20
                                  : (isDesktop ? 28 : (isMobile ? 22 : 25)),
                              fontWeight: FontWeight.w800,
                              color: titleColor,
                              letterSpacing: -0.4,
                              height: 1.2,
                            ),
                          ),
                          AppSpacing.v8,
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 580),
                            child: Text(
                              l10n.comingSoonDescription,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontSize: compact ? 13.5 : (isMobile ? 14 : 15),
                                color: subtitleColor,
                                height: 1.5,
                              ),
                            ),
                          ),
                          AppSpacing.v12,
                          _StatusNoticeChip(
                            message: l10n.noShopsAvailable,
                            isDark: isDark,
                          ),
                          if (!compact) ...[
                            AppSpacing.v18,
                            _FeatureHighlightsGrid(
                              wide: wideInner,
                              isDark: isDark,
                              items: [
                                _FeatureItem(
                                  icon: Icons.verified_rounded,
                                  accent: AppTheme.tertiaryLight,
                                  title: l10n.comingSoonFeatureVerified,
                                  subtitle: l10n.comingSoonFeatureVerifiedDesc,
                                ),
                                _FeatureItem(
                                  icon: Icons.local_offer_rounded,
                                  accent: AppColors.primary,
                                  title: l10n.comingSoonFeatureDeals,
                                  subtitle: l10n.comingSoonFeatureDealsDesc,
                                ),
                                _FeatureItem(
                                  icon: Icons.local_shipping_rounded,
                                  accent: AppColors.secondary,
                                  title: l10n.comingSoonFeatureDelivery,
                                  subtitle: l10n.comingSoonFeatureDeliveryDesc,
                                ),
                              ],
                            ),
                          ],
                          if (onRefresh != null) ...[
                            SizedBox(height: compact ? 18 : 20),
                            _ActionButtons(
                              wide: wideInner,
                              compact: compact,
                              checkAgainLabel: l10n.comingSoonCheckAgain,
                              onRefresh: onRefresh!,
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AmbientOrb extends StatelessWidget {
  const _AmbientOrb({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
    );
  }
}

class _ComingSoonPill extends StatelessWidget {
  const _ComingSoonPill({required this.label, required this.isDark});

  final String label;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.primary.withValues(alpha: 0.16)
            : AppColors.primarySoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primary,
            ),
          ),
          AppSpacing.h8,
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.0,
              color: isDark ? AppTheme.primaryDark : AppTheme.primaryDeep,
            ),
          ),
        ],
      ),
    );
  }
}

class _ComingSoonEmblem extends StatelessWidget {
  const _ComingSoonEmblem({required this.compact, required this.isDark});

  final bool compact;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final outerSize = compact ? 84.0 : 96.0;
    final innerSize = compact ? 62.0 : 72.0;

    return SizedBox(
      width: outerSize + 18,
      height: outerSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: outerSize,
            height: outerSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isDark
                    ? [
                        AppColors.primary.withValues(alpha: 0.24),
                        AppColors.secondary.withValues(alpha: 0.2),
                      ]
                    : [AppColors.primarySoft, const Color(0xFFEEF2FF)],
              ),
            ),
          ),
          Container(
            width: innerSize,
            height: innerSize,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDark ? AppTheme.surfaceContainerDark : AppColors.white,
              borderRadius: BorderRadius.circular(compact ? 22 : 26),
              border: Border.all(
                color: AppColors.primary.withValues(alpha: 0.2),
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Image.asset(
              'assets/images/app_logo_remove_bg.png',
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Icon(
                Icons.storefront_rounded,
                size: compact ? 34 : 42,
                color: AppColors.primary,
              ),
            ),
          ),
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              width: compact ? 28 : 32,
              height: compact ? 28 : 32,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: [AppColors.primary, AppTheme.primaryDeep],
                ),
                border: Border.all(
                  color: isDark ? AppTheme.surfaceDark : AppColors.white,
                  width: 2.5,
                ),
              ),
              child: Icon(
                Icons.storefront_rounded,
                size: compact ? 14 : 16,
                color: AppColors.white,
              ),
            ),
          ),
          Positioned(
            bottom: 6,
            left: 2,
            child: Container(
              width: compact ? 26 : 30,
              height: compact ? 26 : 30,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppTheme.tertiaryLight,
                border: Border.all(
                  color: isDark ? AppTheme.surfaceDark : AppColors.white,
                  width: 2.5,
                ),
              ),
              child: Icon(
                Icons.shopping_basket_rounded,
                size: compact ? 13 : 15,
                color: AppColors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusNoticeChip extends StatelessWidget {
  const _StatusNoticeChip({required this.message, required this.isDark});

  final String message;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.surfaceContainerDark : AppColors.slate50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.borderDark : AppColors.slate200,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.schedule_rounded,
            size: 16,
            color: isDark ? AppColors.slate300 : AppColors.slate500,
          ),
          AppSpacing.h8,
          Flexible(
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: isDark ? AppColors.slate300 : AppColors.slate600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeatureItem {
  const _FeatureItem({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
}

class _FeatureHighlightsGrid extends StatelessWidget {
  const _FeatureHighlightsGrid({
    required this.wide,
    required this.isDark,
    required this.items,
  });

  final bool wide;
  final bool isDark;
  final List<_FeatureItem> items;

  @override
  Widget build(BuildContext context) {
    if (wide) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) AppSpacing.h12,
              Expanded(
                child: _FeatureCard(item: items[i], isDark: isDark, wide: true),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) AppSpacing.v10,
          _FeatureCard(item: items[i], isDark: isDark, wide: false),
        ],
      ],
    );
  }
}

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({
    required this.item,
    required this.isDark,
    required this.wide,
  });

  final _FeatureItem item;
  final bool isDark;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? AppTheme.surfaceContainerDark : AppColors.slate50;
    final border = isDark ? AppTheme.borderDark : AppColors.slate200;
    final titleColor = isDark
        ? AppTheme.textPrimaryDark
        : AppTheme.textPrimaryLight;
    final bodyColor = isDark ? AppTheme.textSecondaryDark : AppColors.slate600;

    final iconBadge = Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: item.accent.withValues(alpha: isDark ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Icon(item.icon, size: 20, color: item.accent),
    );

    if (wide) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            iconBadge,
            AppSpacing.v10,
            Text(
              item.title,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: titleColor,
              ),
            ),
            AppSpacing.v4,
            Text(
              item.subtitle,
              style: TextStyle(fontSize: 12, color: bodyColor, height: 1.4),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          iconBadge,
          AppSpacing.h12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: titleColor,
                  ),
                ),
                AppSpacing.v2,
                Text(
                  item.subtitle,
                  style: TextStyle(
                    fontSize: 12,
                    color: bodyColor,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionButtons extends StatelessWidget {
  const _ActionButtons({
    required this.wide,
    required this.compact,
    required this.checkAgainLabel,
    required this.onRefresh,
  });

  final bool wide;
  final bool compact;
  final String checkAgainLabel;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final btnHeight = compact ? 42.0 : 46.0;

    if (!wide) {
      return ModernButton(
        key: const Key('coming-soon-refresh-btn'),
        text: checkAgainLabel,
        height: btnHeight,
        width: double.infinity,
        icon: const Icon(
          Icons.refresh_rounded,
          size: 18,
          color: AppColors.white,
        ),
        onPressed: onRefresh,
      );
    }

    return IntrinsicWidth(
      child: ModernButton(
        key: const Key('coming-soon-refresh-btn'),
        text: checkAgainLabel,
        height: btnHeight,
        icon: const Icon(
          Icons.refresh_rounded,
          size: 18,
          color: AppColors.white,
        ),
        onPressed: onRefresh,
      ),
    );
  }
}
