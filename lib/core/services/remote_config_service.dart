import 'package:firebase_remote_config/firebase_remote_config.dart';

import '../../app/l10n/l10n_service.dart';
import '../config/app_config.dart';
import '../config/environment.dart';

/// Force-update / feature-flag controller (Section 18.2).
class RemoteConfigService {
  final _rc = FirebaseRemoteConfig.instance;

  static const _keyMinVersion = 'minSupportedVersion';
  static const _keyForceUpdate = 'forceUpdate';
  static const _keyUpdateMessage = 'updateMessage';
  static const _keySupportEmail = 'supportEmail';

  Future<void>? _ready;

  /// Completes when the flags have been fetched (or the fetch timed out /
  /// failed, and the defaults stand). Starts the fetch the first time it is
  /// asked, so nothing has to wait for it at startup.
  Future<void> get ready => _ready ??= start();

  /// Starts fetching the flags in the background. Never throws.
  Future<void> start({Duration timeout = const Duration(seconds: 2)}) {
    return _ready ??= () async {
      try {
        await init().timeout(timeout);
      } catch (_) {
        // Timed out or failed: the defaults stand (nothing blocks on this).
      }
    }();
  }

  Future<void> init() async {
    await _rc.setDefaults({
      _keyMinVersion: AppConfig.minSupportedVersion,
      _keyForceUpdate: false,
      _keyUpdateMessage: L10n.current.aNewVersionIsAvailablePleaseUpdate,
      _keySupportEmail: EnvironmentConfig.supportEmail,
    });
    await _rc.setConfigSettings(
      RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 10),
        minimumFetchInterval: const Duration(minutes: 5),
      ),
    );
    await _rc.fetchAndActivate();
  }

  String get minSupportedVersion => _rc.getString(_keyMinVersion);
  bool get forceUpdate => _rc.getBool(_keyForceUpdate);
  String get updateMessage => _rc.getString(_keyUpdateMessage);
  String get supportEmail {
    final val = _rc.getString(_keySupportEmail).trim();
    return val.isNotEmpty ? val : EnvironmentConfig.supportEmail;
  }
}
