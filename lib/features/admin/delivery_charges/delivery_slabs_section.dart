import 'package:material_ui/material_ui.dart';
import 'package:myshop/app/l10n/app_localizations.dart';
import 'package:myshop/core/constants/app_colors.dart';
import 'package:myshop/core/constants/app_spacing.dart';
import 'package:myshop/core/widgets/app_toast.dart';

import '../../../core/models/company.dart';
import '../../../core/models/delivery_slab.dart';
import '../../../core/services/auth_session.dart';
import '../../../core/services/service_locator.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/submission_loading_overlay.dart';

/// Distance → delivery charge slabs of the admin's shop: add, edit and delete,
/// kept in ascending distance order. Saved with the shop (`deliverySlabs`), so
/// what is saved here is what checkout prices from.
class DeliverySlabsSection extends StatefulWidget {
  const DeliverySlabsSection({super.key});

  @override
  State<DeliverySlabsSection> createState() => _DeliverySlabsSectionState();
}

class _DeliverySlabsSectionState extends State<DeliverySlabsSection> {
  Company? _company;
  List<DeliverySlab> _slabs = const [];

  /// True while showing the starter rates that are not saved yet.
  bool _unsaved = false;
  bool _loading = true;
  bool _saving = false;

  String get _companyId => AuthSession.currentUser?.companyId ?? '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final company = _companyId.isEmpty ? null : await repo.company(_companyId);
    if (!mounted) return;
    setState(() {
      _company = company;
      final saved = company?.deliverySlabs ?? const <DeliverySlab>[];
      _unsaved = company != null && saved.isEmpty;
      _slabs = saved.isEmpty ? DeliverySlab.starterSet : saved;
      _loading = false;
    });
  }

  /// Saves [next] (sorted) with the shop.
  Future<bool> _persist(List<DeliverySlab> next) async {
    final company = _company;
    if (company == null || _saving) return false;
    final sorted = DeliverySlab.sorted(next);
    if (DeliverySlab.problemWith(sorted) != null) return false;
    setState(() => _saving = true);
    final l10n = AppLocalizations.of(context);
    try {
      final updated = company.copyWith(deliverySlabs: sorted);
      await repo.updateCompanyDetails(updated);
      if (!mounted) return true;
      setState(() {
        _company = updated;
        _slabs = sorted;
        _unsaved = false;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(l10n.slabsSaved),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return true;
    } catch (_) {
      if (!mounted) return false;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showAppToast(
        SnackBar(
          content: Text(l10n.slabsSaveFailed),
          backgroundColor: AppColors.redAccent,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return false;
    }
  }

  Future<void> _addOrEdit({DeliverySlab? existing}) async {
    final result = await showDialog<DeliverySlab>(
      context: context,
      builder: (_) => _SlabDialog(
        existing: existing,
        others: [
          for (final s in _slabs)
            if (s != existing) s,
        ],
      ),
    );
    if (result == null) return;
    await _persist([
      for (final s in _slabs)
        if (s != existing) s,
      result,
    ]);
  }

  Future<void> _delete(DeliverySlab slab) async {
    final l10n = AppLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.slabsDeleteTitle),
        content: Text(
          '${l10n.slabsUpTo(_km(slab.distanceKm))} · ${formatCurrency(slab.charge)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('slab-delete-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _persist([
      for (final s in _slabs)
        if (s != slab) s,
    ]);
  }

  static String _km(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    if (_loading) return const SizedBox.shrink();
    if (_company == null) return const SizedBox.shrink();

    return SubmissionLoadingOverlay(
      overlayKey: const Key('delivery-slabs-saving-overlay'),
      isLoading: _saving,
      title: 'Saving delivery slabs...',
      subtitle: 'Please wait while we update distance rates.',
      cardMargin: const EdgeInsets.symmetric(horizontal: 16),
      child: Card(
        key: const Key('delivery-slabs-section'),
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: ExpansionTile(
          key: const Key('delivery-slabs-tile'),
          leading: const Icon(Icons.route_outlined),
          title: Text(
            l10n.slabsTitle,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            l10n.slabsSubtitle,
            style: const TextStyle(fontSize: 12),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_unsaved) ...[
              Text(
                l10n.slabsNotSaved,
                key: const Key('slabs-not-saved'),
                style: TextStyle(
                  color: theme.colorScheme.error,
                  fontSize: 12.5,
                ),
              ),
              AppSpacing.v8,
            ],
            if (_slabs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(l10n.slabsNone),
              ),
            for (final slab in _slabs)
              ListTile(
                key: Key('slab-row-${_km(slab.distanceKm)}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.slabsUpTo(_km(slab.distanceKm))),
                subtitle: Text(formatCurrency(slab.charge)),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      key: Key('slab-edit-${_km(slab.distanceKm)}'),
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      tooltip: l10n.edit,
                      onPressed: _saving
                          ? null
                          : () => _addOrEdit(existing: slab),
                    ),
                    IconButton(
                      key: Key('slab-delete-${_km(slab.distanceKm)}'),
                      icon: const Icon(Icons.delete_outline, size: 20),
                      tooltip: l10n.delete,
                      onPressed: _saving ? null : () => _delete(slab),
                    ),
                  ],
                ),
              ),
            AppSpacing.v8,
            Text(
              l10n.slabsRangeNote,
              style: TextStyle(
                fontSize: 12,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            AppSpacing.v8,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const Key('slab-add'),
                  onPressed: _saving ? null : () => _addOrEdit(),
                  icon: const Icon(Icons.add),
                  label: Text(l10n.slabsAdd),
                ),
                if (_unsaved)
                  FilledButton(
                    key: const Key('slabs-save-starter'),
                    onPressed: _saving ? null : () => _persist(_slabs),
                    child: _saving
                        ? const SubmissionButtonContent(label: 'Saving...')
                        : Text(l10n.slabsSaveStarter),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SlabDialog extends StatefulWidget {
  const _SlabDialog({required this.existing, required this.others});

  final DeliverySlab? existing;
  final List<DeliverySlab> others;

  @override
  State<_SlabDialog> createState() => _SlabDialogState();
}

class _SlabDialogState extends State<_SlabDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _distance = TextEditingController(
    text: widget.existing == null
        ? ''
        : _DeliverySlabsSectionState._km(widget.existing!.distanceKm),
  );
  late final TextEditingController _charge = TextEditingController(
    text: widget.existing == null
        ? ''
        : _DeliverySlabsSectionState._km(widget.existing!.charge),
  );

  @override
  void dispose() {
    _distance.dispose();
    _charge.dispose();
    super.dispose();
  }

  double? _parse(String? v) => double.tryParse((v ?? '').trim());

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(
        widget.existing == null ? l10n.slabsAdd : l10n.slabsEditTitle,
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              key: const Key('slab-distance-field'),
              controller: _distance,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: l10n.slabsDistanceLabel),
              validator: (v) {
                final d = _parse(v);
                if (d == null || !d.isFinite || d <= 0) {
                  return l10n.slabsErrDistance;
                }
                if (widget.others.any((s) => s.distanceKm == d)) {
                  return l10n.slabsErrDuplicate;
                }
                return null;
              },
            ),
            AppSpacing.v12,
            TextFormField(
              key: const Key('slab-charge-field'),
              controller: _charge,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(labelText: l10n.slabsChargeLabel),
              validator: (v) {
                final c = _parse(v);
                if (c == null || !c.isFinite || c < 0) {
                  return l10n.slabsErrCharge;
                }
                return null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('slab-dialog-save'),
          onPressed: () {
            if (!(_formKey.currentState?.validate() ?? false)) return;
            Navigator.pop(
              context,
              DeliverySlab(
                distanceKm: _parse(_distance.text)!,
                charge: _parse(_charge.text)!,
              ),
            );
          },
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
