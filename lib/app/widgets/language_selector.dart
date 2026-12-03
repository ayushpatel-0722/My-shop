import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/locale_cubit.dart';

/// Compact language picker showing each language's full name.
class LanguageSelector extends StatelessWidget {
  const LanguageSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<LocaleCubit>();
    return BlocBuilder<LocaleCubit, Locale>(
      builder: (context, locale) {
        return Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            _lang(context, cubit, 'en', 'English', locale),
            _lang(context, cubit, 'gu', 'Gujarati', locale),
            _lang(context, cubit, 'hi', 'Hindi', locale),
          ],
        );
      },
    );
  }

  Widget _lang(
    BuildContext context,
    LocaleCubit cubit,
    String code,
    String label,
    Locale current,
  ) {
    final active = current.languageCode == code;
    return ChoiceChip(
      label: Text(label),
      selected: active,
      onSelected: (_) => cubit.setByCode(code),
    );
  }
}
