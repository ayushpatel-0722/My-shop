/// The `plan_expired` date of a shop, read from the database (never written
/// by the app: it is managed by hand in the console).
///
/// It is a calendar date. The app is India-first, so "today" is the date in
/// India (IST, UTC+5:30) whatever the phone's own timezone says, and a plan
/// is expired only when today is *after* the stored date: on the expiry date
/// itself the shop is still live.
class PlanExpiry {
  const PlanExpiry._();

  static const Duration _ist = Duration(hours: 5, minutes: 30);

  /// Today's calendar date in India, as a UTC-midnight [DateTime].
  static DateTime today([DateTime? now]) => _dateOf((now ?? DateTime.now()));

  /// The stored value as a calendar date (UTC midnight of that date), or null
  /// when there is none or it can't be read.
  ///
  /// Accepts a Firestore `Timestamp` (anything with `toDate()`), a
  /// [DateTime], epoch milliseconds / seconds, `yyyy-MM-dd`, `dd-MM-yyyy`,
  /// `dd/MM/yyyy` and ISO-8601 text. A moment in time (Timestamp, a text with
  /// a timezone) is converted to its date in India; a bare date is taken as
  /// written.
  static DateTime? parse(Object? raw) {
    if (raw == null) return null;
    if (raw is DateTime) return _dateOf(raw);
    if (raw is num) {
      final ms = raw > 100000000000 ? raw.toInt() : (raw * 1000).toInt();
      return _dateOf(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true));
    }
    if (raw is String) return _parseText(raw.trim());
    try {
      final d = (raw as dynamic).toDate();
      if (d is DateTime) return _dateOf(d);
    } catch (_) {}
    return null;
  }

  /// True when [expiresOn] (as returned by [parse]) is before today in India.
  static bool isExpired(DateTime? expiresOn, [DateTime? now]) =>
      expiresOn != null && today(now).isAfter(expiresOn);

  static DateTime _dateOf(DateTime instant) {
    final d = instant.toUtc().add(_ist);
    return DateTime.utc(d.year, d.month, d.day);
  }

  static DateTime? _parseText(String s) {
    if (s.isEmpty) return null;
    final dmy = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})$').firstMatch(s);
    if (dmy != null) {
      return _calendar(
        int.parse(dmy.group(3)!),
        int.parse(dmy.group(2)!),
        int.parse(dmy.group(1)!),
      );
    }
    final ymd = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(s);
    if (ymd != null) {
      return _calendar(
        int.parse(ymd.group(1)!),
        int.parse(ymd.group(2)!),
        int.parse(ymd.group(3)!),
      );
    }
    final t = DateTime.tryParse(s);
    if (t == null) return null;
    final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(s);
    return hasZone ? _dateOf(t) : DateTime.utc(t.year, t.month, t.day);
  }

  static DateTime? _calendar(int y, int m, int d) {
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    final date = DateTime.utc(y, m, d);
    return date.month == m ? date : null;
  }
}
