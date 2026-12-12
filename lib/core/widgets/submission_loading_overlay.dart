import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

/// Shared submission loading overlay matching the Confirm & Place Order
/// loading UI: blocks interaction on [child] via [AbsorbPointer] and displays
/// a centered elevated progress card immediately when [isLoading] is true.
class SubmissionLoadingOverlay extends StatelessWidget {
  final bool isLoading;
  final Widget child;
  final String title;
  final String? subtitle;
  final double? progress;
  final Key? overlayKey;
  final EdgeInsetsGeometry cardMargin;

  const SubmissionLoadingOverlay({
    super.key,
    required this.isLoading,
    required this.child,
    required this.title,
    this.subtitle = 'Please wait while we save your changes.',
    this.progress,
    this.overlayKey,
    this.cardMargin = const EdgeInsets.symmetric(horizontal: 32),
  });

  @override
  Widget build(BuildContext context) {
    final normalizedProgress = progress?.clamp(0.0, 1.0);
    return Stack(
      children: [
        AbsorbPointer(absorbing: isLoading, child: child),
        if (isLoading)
          Positioned.fill(
            key: overlayKey,
            child: ColoredBox(
              color: AppColors.black.withValues(alpha: 0.32),
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Card(
                    elevation: 6,
                    margin: cardMargin,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 28,
                        vertical: 24,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const CircularProgressIndicator(),
                          AppSpacing.v16,
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (subtitle != null && subtitle!.isNotEmpty) ...[
                            AppSpacing.v6,
                            Text(
                              subtitle!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppColors.slate500,
                              ),
                            ),
                          ],
                          if (normalizedProgress != null) ...[
                            AppSpacing.v12,
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 220),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: normalizedProgress,
                                  minHeight: 6,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Shared inline button loading content matching the Place Order button state.
class SubmissionButtonContent extends StatelessWidget {
  final String label;
  final Color indicatorColor;
  final double fontSize;
  final FontWeight fontWeight;

  const SubmissionButtonContent({
    super.key,
    required this.label,
    this.indicatorColor = AppColors.white,
    this.fontSize = 15,
    this.fontWeight = FontWeight.w700,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 18,
          width: 18,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: indicatorColor,
          ),
        ),
        AppSpacing.h10,
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: fontSize, fontWeight: fontWeight),
          ),
        ),
      ],
    );
  }
}
