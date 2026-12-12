import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_spacing.dart';

import '../../../app/routes/app_router.dart';
import '../../../core/models/recommendation.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/submission_loading_overlay.dart';
import '../admin_shell.dart';

/// Recommended products manager — pin a product, else auto best-seller
/// fallback (Section 13.3).
class AdminRecommendationsScreen extends StatelessWidget {
  const AdminRecommendationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AdminShell(
      showBack: true,
      backRoute: AppRoutes.admin,
      title: AppLocalizations.of(context).recommendations,
      actions: [
        IconButton(
          icon: const Icon(Icons.push_pin),
          onPressed: () => _showPinSheet(context),
        ),
      ],
      child: StreamBuilder<List<Recommendation>>(
        stream: repo.recommendationRecords(),
        builder: (context, snap) {
          final list = snap.data ?? const <Recommendation>[];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  leading: const Icon(Icons.auto_awesome),
                  title: Text(AppLocalizations.of(context).fallbackStrategy),
                  subtitle: Text(
                    AppLocalizations.of(context)
                        .topSellersTrendingCuratedCrossSell,
                  ),
                ),
              ),
              AppSpacing.v8,
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: Text(
                      AppLocalizations.of(context)
                          .noPinnedRecommendationsUsingBestSellers,
                    ),
                  ),
                ),
              for (final r in list)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.push_pin),
                    title: Text(
                      r.pinnedProductId ??
                          AppLocalizations.of(context).noPinnedProduct,
                    ),
                    subtitle: Text(r.strategy),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  void _showPinSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _PinProductSheet(),
    );
  }
}

class _PinProductSheet extends StatefulWidget {
  const _PinProductSheet();

  @override
  State<_PinProductSheet> createState() => _PinProductSheetState();
}

class _PinProductSheetState extends State<_PinProductSheet> {
  final _productIdCtrl = TextEditingController();
  String _strategy = 'curated';
  bool _saving = false;

  @override
  void dispose() {
    _productIdCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final productId = _productIdCtrl.text.trim();
    if (productId.isEmpty) {
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(AppLocalizations.of(context).productId),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    setState(() => _saving = true);
    try {
      await repo.saveRecommendation(
        Recommendation(id: '', pinnedProductId: productId, strategy: _strategy),
      );
      if (!mounted) return;
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text('Failed to save recommendation: $e'),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: SubmissionLoadingOverlay(
        overlayKey: const Key('recommendation-saving-overlay'),
        isLoading: _saving,
        title: 'Saving recommendation...',
        subtitle: 'Please wait while we pin this product.',
        child: Padding(
          padding: EdgeInsets.only(
            left: 24,
            right: 24,
            top: 24,
            bottom: MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppLocalizations.of(context).pinAProduct,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              AppSpacing.v16,
              TextField(
                key: const Key('recommendation-product-id-field'),
                controller: _productIdCtrl,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).productId,
                ),
              ),
              AppSpacing.v12,
              DropdownButtonFormField<String>(
                initialValue: _strategy,
                decoration: InputDecoration(
                  labelText: AppLocalizations.of(context).strategy,
                ),
                items: [
                  DropdownMenuItem(
                    value: 'curated',
                    child: Text(AppLocalizations.of(context).curated),
                  ),
                  DropdownMenuItem(
                    value: 'top_sellers',
                    child: Text(AppLocalizations.of(context).topSellers),
                  ),
                  DropdownMenuItem(
                    value: 'trending',
                    child: Text(AppLocalizations.of(context).trending),
                  ),
                  DropdownMenuItem(
                    value: 'cross_sell',
                    child: Text(AppLocalizations.of(context).crossSell),
                  ),
                ],
                onChanged: (v) => setState(() => _strategy = v ?? 'curated'),
              ),
              AppSpacing.v24,
              FilledButton(
                key: const Key('recommendation-save-button'),
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SubmissionButtonContent(label: 'Saving...')
                    : Text(AppLocalizations.of(context).save),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
