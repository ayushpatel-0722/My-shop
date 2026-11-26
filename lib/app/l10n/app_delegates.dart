import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'app_localizations.dart';

/// The app's localization delegates.
///
/// The generated `AppLocalizations.localizationsDelegates` still lists the old
/// flutter_localizations Material/Cupertino delegates, which no longer match
/// the `material_ui` widgets (Material widgets would fail in Hindi/Gujarati),
/// so the package versions are listed here. Use this everywhere instead.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];
