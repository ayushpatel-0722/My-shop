import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../app/l10n/app_localizations.dart';
import '../cache/cache_consent.dart';
import '../cache/cache_consent_controller.dart';

/// Shows a compact, non-blocking cookie & cache-consent banner over [child] on
/// web while consent is undecided: docked at the bottom-right on desktop/tablet
/// and at the bottom on mobile, with an optional expandable "Details" section.
class CacheConsentPrompt extends StatelessWidget {
  const CacheConsentPrompt({super.key, required this.child, this.controller});

  final Widget child;

  /// Defaults to [CacheConsentController.instance].
  final CacheConsentController? controller;

  @override
  Widget build(BuildContext context) {
    final c = controller ?? CacheConsentController.instance;
    if (c == null) return child;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        if (!c.needsPrompt) return child;
        final width = MediaQuery.sizeOf(context).width;
        final isWide = width >= 600;
        return Stack(
          children: [
            child,
            Positioned(
              left: isWide ? null : 12,
              right: isWide ? 20 : 12,
              bottom: isWide ? 20 : 12,
              child: SafeArea(
                top: false,
                left: false,
                child: Material(
                  type: MaterialType.transparency,
                  child: _ConsentCard(controller: c, isWide: isWide),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ConsentCard extends StatefulWidget {
  const _ConsentCard({required this.controller, required this.isWide});

  final CacheConsentController controller;
  final bool isWide;

  @override
  State<_ConsentCard> createState() => _ConsentCardState();
}

class _ConsentCardState extends State<_ConsentCard> {
  bool _showDetails = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final busy = widget.controller.busy;
    final maxWidth = widget.isWide
        ? 380.0
        : MediaQuery.sizeOf(context).width - 24;
    final maxDetailsHeight = MediaQuery.sizeOf(context).height * 0.36;

    Widget category(IconData icon, String title, String body) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: theme.colorScheme.primary),
          AppSpacing.h8,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                AppSpacing.v2,
                Text(body, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Card(
        key: const Key('cache-consent-dialog'),
        elevation: 8,
        margin: EdgeInsets.zero,
        shadowColor: AppColors.black.withValues(alpha: 0.22),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.cookie_outlined,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  AppSpacing.h8,
                  Expanded(
                    child: Text(
                      l10n.cacheConsentTitle,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              AppSpacing.v6,
              Text(
                l10n.cacheConsentBody,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  height: 1.35,
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                child: _showDetails
                    ? Container(
                        key: const Key('cache-consent-details'),
                        margin: const EdgeInsets.only(top: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        constraints: BoxConstraints(
                          maxHeight: maxDetailsHeight,
                        ),
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              category(
                                Icons.lock_outline,
                                l10n.cacheConsentEssentialTitle,
                                l10n.cacheConsentEssentialBody,
                              ),
                              category(
                                Icons.speed_outlined,
                                l10n.cacheConsentSavedTitle,
                                l10n.cacheConsentSavedBody,
                              ),
                              AppSpacing.v10,
                              Text(
                                l10n.cacheConsentNote,
                                key: const Key('cache-consent-note'),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              AppSpacing.v12,
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton.icon(
                      key: const Key('cache-consent-details-toggle'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () =>
                          setState(() => _showDetails = !_showDetails),
                      icon: Icon(
                        _showDetails
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 16,
                      ),
                      label: Text(_showDetails ? 'Hide' : 'Manage'),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          key: const Key('cache-consent-not-now'),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: busy
                              ? null
                              : () => widget.controller.choose(
                                  CacheConsent.declined,
                                ),
                          child: Text(l10n.cacheConsentNotNow),
                        ),
                        FilledButton(
                          key: const Key('cache-consent-allow'),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: busy
                              ? null
                              : () => widget.controller.choose(
                                  CacheConsent.allowed,
                                ),
                          child: Text(l10n.cacheConsentAllow),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
