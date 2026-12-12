import 'package:material_ui/material_ui.dart';
import 'package:myshop/core/cache/app_images.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/submission_loading_overlay.dart';

/// Descriptor for rendering and rearranging a banner item in Admin lists.
class AdminBannerListItem<T> {
  const AdminBannerListItem({
    required this.value,
    required this.id,
    required this.imageUrl,
    required this.actionLabel,
    required this.targetLabel,
    required this.cardKey,
    required this.dragHandleKey,
    required this.moveUpKey,
    required this.moveDownKey,
    required this.editKey,
    required this.deleteKey,
    required this.editTooltip,
    required this.deleteTooltip,
  });

  final T value;
  final String id;
  final String imageUrl;
  final String actionLabel;
  final String? targetLabel;
  final Key cardKey;
  final Key dragHandleKey;
  final Key moveUpKey;
  final Key moveDownKey;
  final Key editKey;
  final Key deleteKey;
  final String editTooltip;
  final String deleteTooltip;
}

/// Shared reorderable banner list used by both Home Screen Ads Banner and
/// Storefront Offer Banners admin managers.
class AdminBannerListView<T> extends StatelessWidget {
  const AdminBannerListView({
    super.key,
    required this.items,
    required this.isReordering,
    required this.onReorderList,
    required this.onEdit,
    required this.onDelete,
    this.listKey,
    this.overlayKey,
  });

  final List<AdminBannerListItem<T>> items;
  final bool isReordering;
  final Future<void> Function(List<T> reordered) onReorderList;
  final void Function(T item) onEdit;
  final void Function(T item) onDelete;
  final Key? listKey;
  final Key? overlayKey;

  Future<void> _moveTo(int oldIndex, int targetIndex) async {
    if (isReordering) return;
    if (oldIndex < 0 ||
        oldIndex >= items.length ||
        targetIndex < 0 ||
        targetIndex >= items.length ||
        oldIndex == targetIndex) {
      return;
    }
    final reordered = items.map((e) => e.value).toList();
    final moved = reordered.removeAt(oldIndex);
    reordered.insert(targetIndex, moved);
    await onReorderList(reordered);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = items.length;

    return SubmissionLoadingOverlay(
      overlayKey: overlayKey,
      isLoading: isReordering,
      title: 'Saving banner order...',
      subtitle: 'Please wait while we update the display order.',
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      '$count ${count == 1 ? 'Banner' : 'Banners'}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.slate600,
                      ),
                    ),
                    Text(
                      'Drag or use arrows to arrange display order',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: AppColors.grey.shade600,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ReorderableListView.builder(
                  key: listKey,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  buildDefaultDragHandles: false,
                  itemCount: count,
                  proxyDecorator: (child, index, animation) {
                    return Material(
                      elevation: 8,
                      shadowColor: AppColors.black26,
                      borderRadius: BorderRadius.circular(12),
                      color: Colors.transparent,
                      child: child,
                    );
                  },
                  onReorderItem: (oldIndex, target) {
                    _moveTo(oldIndex, target);
                  },
                  itemBuilder: (context, i) {
                    final item = items[i];
                    return Padding(
                      key: ValueKey('banner-row-${item.id}'),
                      padding: const EdgeInsets.only(bottom: 16),
                      child: _AdminBannerCard<T>(
                        item: item,
                        index: i,
                        totalCount: count,
                        isReordering: isReordering,
                        onMoveUp: () => _moveTo(i, i - 1),
                        onMoveDown: () => _moveTo(i, i + 1),
                        onEdit: () => onEdit(item.value),
                        onDelete: () => onDelete(item.value),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminBannerCard<T> extends StatelessWidget {
  const _AdminBannerCard({
    required this.item,
    required this.index,
    required this.totalCount,
    required this.isReordering,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.onEdit,
    required this.onDelete,
  });

  final AdminBannerListItem<T> item;
  final int index;
  final int totalCount;
  final bool isReordering;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canMoveUp = index > 0 && !isReordering;
    final canMoveDown = index < totalCount - 1 && !isReordering;
    final target = item.targetLabel?.trim() ?? '';

    return Card(
      key: item.cardKey,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Header: Drag Handle, Order # Badge, Action Chip, Move Up/Down
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.25,
              ),
              border: Border(
                bottom: BorderSide(
                  color: theme.colorScheme.outlineVariant.withValues(
                    alpha: 0.45,
                  ),
                ),
              ),
            ),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  // No Tooltip inside ReorderableDragStartListener to avoid
                  // overlay errors when the row shifts position during drag.
                  child: Semantics(
                    label: 'Drag to reorder banner ${index + 1}',
                    child: MouseRegion(
                      cursor: SystemMouseCursors.grab,
                      child: Padding(
                        key: item.dragHandleKey,
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.drag_indicator_rounded,
                          size: 20,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.55,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                AppSpacing.h4,
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '#${index + 1}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                AppSpacing.h8,
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer.withValues(
                          alpha: 0.7,
                        ),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        'Action: ${item.actionLabel}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  key: item.moveUpKey,
                  icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                  tooltip: 'Move up',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  onPressed: canMoveUp ? onMoveUp : null,
                ),
                IconButton(
                  key: item.moveDownKey,
                  icon: const Icon(Icons.arrow_downward_rounded, size: 18),
                  tooltip: 'Move down',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  onPressed: canMoveDown ? onMoveDown : null,
                ),
              ],
            ),
          ),

          // 16:9 Banner Image Preview
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Container(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.4,
              ),
              child: item.imageUrl.isNotEmpty
                  ? AppNetworkImage(
                      item.imageUrl,
                      fit: BoxFit.cover,
                      decodeWidth: 800,
                      placeholder: const Center(
                        child: CircularProgressIndicator(),
                      ),
                      errorBuilder: (ctx, error, stackTrace) => Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.broken_image_outlined,
                              size: 40,
                              color: AppColors.grey,
                            ),
                            AppSpacing.v6,
                            Text(
                              'Failed to load image',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.grey.shade600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : const Center(
                      child: Icon(
                        Icons.image_not_supported_outlined,
                        size: 48,
                        color: AppColors.grey,
                      ),
                    ),
            ),
          ),

          // Footer: Target info + Edit / Delete
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    target.isNotEmpty ? target : 'No target specified',
                    style: TextStyle(
                      fontSize: 12,
                      color: target.isNotEmpty
                          ? AppColors.grey.shade700
                          : AppColors.grey.shade500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  key: item.editKey,
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: item.editTooltip,
                  onPressed: isReordering ? null : onEdit,
                ),
                IconButton(
                  key: item.deleteKey,
                  icon: Icon(
                    Icons.delete_outline,
                    color: theme.colorScheme.error,
                  ),
                  tooltip: item.deleteTooltip,
                  onPressed: isReordering ? null : onDelete,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
