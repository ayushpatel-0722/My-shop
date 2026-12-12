import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../app/theme/app_theme.dart';

enum ModernButtonVariant { primary, secondary, outline, inverted, ghost }

/// A modern interactive button with fluid scale-down press animations and hover states.
class ModernButton extends StatefulWidget {
  final String text;
  final VoidCallback? onPressed;
  final Widget? icon;
  final bool isLoading;
  final String? loadingText;
  final ModernButtonVariant variant;
  final double? width;
  final double height;
  final BorderRadius? borderRadius;

  const ModernButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
    this.isLoading = false,
    this.loadingText,
    this.variant = ModernButtonVariant.primary,
    this.width,
    this.height = 48,
    this.borderRadius,
  });

  @override
  State<ModernButton> createState() => _ModernButtonState();
}

class _ModernButtonState extends State<ModernButton> {
  bool _isPressed = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final enabled = widget.onPressed != null && !widget.isLoading;
    final radius =
        widget.borderRadius ?? BorderRadius.circular(AppTheme.radiusMedium);

    Color bg;
    Color fg;
    Border? border;

    switch (widget.variant) {
      case ModernButtonVariant.primary:
        // Solid deep crimson #C5221F with white text
        bg = isDark ? AppTheme.primaryDark : AppTheme.primaryDeep;
        fg = AppColors.white;
        if (!enabled) bg = bg.withValues(alpha: 0.5);
        break;
      case ModernButtonVariant.secondary:
        // Soft neutral container #EDEFF4 with dark neutral text
        bg = isDark ? const Color(0xFF243044) : AppTheme.surfaceContainerLight;
        fg = isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight;
        break;
      case ModernButtonVariant.inverted:
        // Dark Charcoal #1E2229 with white text
        bg = isDark ? AppColors.white : AppTheme.textPrimaryLight;
        fg = isDark ? const Color(0xFF0B0F19) : AppColors.white;
        break;
      case ModernButtonVariant.outline:
        // Pure white background with #D9DFE7 border
        bg = isDark ? AppColors.transparent : AppColors.white;
        fg = isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight;
        border = Border.all(
          color: isDark ? AppTheme.borderDark : const Color(0xFFD9DFE7),
          width: 1.2,
        );
        break;
      case ModernButtonVariant.ghost:
        bg = _isHovered
            ? (isDark
                  ? AppColors.white.withValues(alpha: 0.05)
                  : AppColors.black.withValues(alpha: 0.04))
            : AppColors.transparent;
        fg = isDark ? AppTheme.textPrimaryDark : AppTheme.textPrimaryLight;
        break;
    }

    final scale = enabled && _isPressed
        ? 0.97
        : (enabled && _isHovered ? 1.01 : 1.0);

    return MouseRegion(
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _isPressed = true) : null,
        onTapUp: enabled ? (_) => setState(() => _isPressed = false) : null,
        onTapCancel: enabled ? () => setState(() => _isPressed = false) : null,
        onTap: enabled ? widget.onPressed : null,
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            width: widget.width,
            height: widget.height,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: radius,
              border: border,
              boxShadow:
                  (widget.variant == ModernButtonVariant.primary &&
                      !isDark &&
                      enabled)
                  ? [
                      BoxShadow(
                        color: AppTheme.primaryDeep.withValues(
                          alpha: _isHovered ? 0.35 : 0.2,
                        ),
                        blurRadius: _isHovered ? 16 : 10,
                        offset: const Offset(0, 4),
                      ),
                    ]
                  : null,
            ),
            child: widget.isLoading
                ? (widget.loadingText != null && widget.loadingText!.isNotEmpty
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                valueColor: AlwaysStoppedAnimation<Color>(fg),
                              ),
                            ),
                            AppSpacing.h10,
                            Flexible(
                              child: Text(
                                widget.loadingText!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: fg,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.2,
                                ),
                              ),
                            ),
                          ],
                        )
                      : SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            valueColor: AlwaysStoppedAnimation<Color>(fg),
                          ),
                        ))
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (widget.icon != null) ...[widget.icon!, AppSpacing.h8],
                      Text(
                        widget.text,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: fg,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.2,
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
