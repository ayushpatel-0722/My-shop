import 'package:equatable/equatable.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_spacing.dart';
import '../../../core/utils/responsive_extensions.dart';

/// Configurable trailing day-window used by Admin Dashboard and Order Pipeline.
///
/// Defaults to `days = 30` (today + the previous 29 calendar days).
class DataPeriod extends Equatable {
  const DataPeriod({this.days = defaultDays});

  static const int defaultDays = 30;
  static const int minDays = 1;
  static const int maxDays = 3650;

  final int days;

  DateTime get startDate {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return today.subtract(Duration(days: days - 1));
  }

  DateTime get endDate {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
  }

  String get label => 'Last $days ${days == 1 ? 'Day' : 'Days'}';

  bool contains(DateTime? date) {
    if (date == null) return false;
    return !date.isBefore(startDate) && !date.isAfter(endDate);
  }

  @override
  List<Object?> get props => [days];
}

/// Shared date-period controller keeping Dashboard and Order Pipeline
/// synchronized when the admin changes the number of days.
class AdminDataPeriodController extends ChangeNotifier {
  AdminDataPeriodController._();

  static final AdminDataPeriodController instance =
      AdminDataPeriodController._();

  DataPeriod _period = const DataPeriod(days: DataPeriod.defaultDays);

  DataPeriod get period => _period;

  void setDays(int days) {
    if (days < DataPeriod.minDays || days > DataPeriod.maxDays) return;
    if (_period.days == days) return;
    _period = DataPeriod(days: days);
    notifyListeners();
  }

  @visibleForTesting
  void reset() {
    _period = const DataPeriod(days: DataPeriod.defaultDays);
    notifyListeners();
  }
}

/// Compact AppBar control showing the selected period (e.g. `Last 30 Days ▼`)
/// and opening [SelectDataPeriodDialog].
class DataPeriodAppBarButton extends StatelessWidget {
  const DataPeriodAppBarButton({super.key, this.controller});

  final AdminDataPeriodController? controller;

  @override
  Widget build(BuildContext context) {
    final ctrl = controller ?? AdminDataPeriodController.instance;
    final compact = context.isMobile;
    return AnimatedBuilder(
      animation: ctrl,
      builder: (context, _) {
        final theme = Theme.of(context);
        final isDark = theme.brightness == Brightness.dark;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: InkWell(
            key: const Key('data-period-filter-btn'),
            borderRadius: BorderRadius.circular(20),
            onTap: () => SelectDataPeriodDialog.show(context, controller: ctrl),
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 10 : 12,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.primary.withValues(alpha: 0.16)
                    : AppColors.primarySoft,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: AppColors.primary.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.calendar_today_rounded,
                    size: 14,
                    color: AppColors.errorDeep,
                  ),
                  AppSpacing.h6,
                  Text(
                    ctrl.period.label,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.errorDeep,
                    ),
                  ),
                  AppSpacing.h2,
                  const Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 18,
                    color: AppColors.errorDeep,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Dialog allowing the admin to enter a custom number of days (e.g. 7, 30, 60, 90).
class SelectDataPeriodDialog extends StatefulWidget {
  const SelectDataPeriodDialog({super.key, required this.controller});

  final AdminDataPeriodController controller;

  static Future<void> show(
    BuildContext context, {
    AdminDataPeriodController? controller,
  }) {
    final ctrl = controller ?? AdminDataPeriodController.instance;
    return showDialog<void>(
      context: context,
      builder: (_) => SelectDataPeriodDialog(controller: ctrl),
    );
  }

  @override
  State<SelectDataPeriodDialog> createState() => _SelectDataPeriodDialogState();
}

class _SelectDataPeriodDialogState extends State<SelectDataPeriodDialog> {
  late final TextEditingController _daysCtrl;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _daysCtrl = TextEditingController(text: '${widget.controller.period.days}');
  }

  @override
  void dispose() {
    _daysCtrl.dispose();
    super.dispose();
  }

  void _apply() {
    final raw = _daysCtrl.text.trim();
    final parsed = int.tryParse(raw);
    if (parsed == null) {
      setState(() {
        _errorText = 'Please enter a valid positive whole number of days.';
      });
      return;
    }
    if (parsed < DataPeriod.minDays) {
      setState(() {
        _errorText = 'Number of days must be at least ${DataPeriod.minDays}.';
      });
      return;
    }
    if (parsed > DataPeriod.maxDays) {
      setState(() {
        _errorText = 'Maximum supported period is ${DataPeriod.maxDays} days.';
      });
      return;
    }

    widget.controller.setDays(parsed);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Select Data Period'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Load orders and period metrics for the selected number of days.',
              style: TextStyle(fontSize: 13, color: AppColors.slate600),
            ),
            AppSpacing.v14,
            Row(
              children: [
                const Text(
                  'Last',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                AppSpacing.h10,
                Expanded(
                  child: TextField(
                    key: const Key('data-period-input'),
                    controller: _daysCtrl,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    autofocus: true,
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      isDense: true,
                      errorText: _errorText,
                      hintText: '30',
                    ),
                    onSubmitted: (_) => _apply(),
                  ),
                ),
                AppSpacing.h10,
                const Text(
                  'Days',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            AppSpacing.v12,
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final preset in const [7, 30, 60, 90, 180])
                  ActionChip(
                    label: Text('$preset d'),
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      setState(() {
                        _daysCtrl.text = '$preset';
                        _errorText = null;
                      });
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('data-period-apply-btn'),
          onPressed: _apply,
          child: const Text('Apply'),
        ),
      ],
    );
  }
}
