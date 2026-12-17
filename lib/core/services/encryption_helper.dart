/// Legacy session encryption compatibility stub.
///
/// Hardcoded client-side master keys have been removed for security (Issue 8).
/// Sensitive session data is stored via OS-backed [FlutterSecureStorage]
/// (Android Keystore / iOS Keychain) and verified against Firebase Auth ID
/// token claims on startup.
class EncryptionHelper {
  EncryptionHelper._();

  /// No-op passthrough kept only for API compatibility.
  static String encrypt(String plainText) => plainText;

  /// Handles legacy `ENC:` blobs by returning empty string so stale,
  /// statically-encrypted caches are safely invalidated and re-verified
  /// against Firebase Authentication.
  static String decrypt(String cipherText) {
    if (cipherText.isEmpty) return '';
    if (cipherText.startsWith('ENC:')) {
      return '';
    }
    return cipherText;
  }
}
