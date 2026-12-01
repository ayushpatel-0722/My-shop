/// The device tokens kept on a user's account (`fcmTokens`): the latest few,
/// each once. Kept apart from everything else on the account (addresses
/// included): it is the only thing the token update ever writes.
class FcmTokens {
  const FcmTokens._();

  /// How many tokens an account keeps.
  static const int keep = 3;

  /// [existing] with [token] as the newest, without a duplicate, and only the
  /// latest [keep]. An empty [token] changes nothing.
  static List<String> merge(
    Iterable<Object?> existing,
    String token, {
    int max = keep,
  }) {
    final clean = <String>[
      for (final e in existing)
        if (e is String && e.trim().isNotEmpty) e,
    ];
    final t = token.trim();
    if (t.isNotEmpty) {
      clean.remove(t); // a token seen before moves to the newest place
      clean.add(t);
    }
    return clean.length > max ? clean.sublist(clean.length - max) : clean;
  }
}
