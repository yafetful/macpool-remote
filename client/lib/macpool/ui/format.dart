import 'strings.dart';

// Formatting of dates, times, durations and traffic for the UI. Dates and
// times are shown in local time.

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "18:00".
String formatTime(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:'
      '${l.minute.toString().padLeft(2, '0')}';
}

/// "1 月 18 日" / "Jan 18", with the year when it is not [now]'s year.
String formatDate(MacPoolStrings s, DateTime t, DateTime now) {
  final l = t.toLocal();
  final withYear = l.year != now.toLocal().year;
  if (s.isZh) {
    return withYear
        ? '${l.year} 年 ${l.month} 月 ${l.day} 日'
        : '${l.month} 月 ${l.day} 日';
  }
  final md = '${_months[l.month - 1]} ${l.day}';
  return withYear ? '$md, ${l.year}' : md;
}

/// "14:32" today, else the date and the time: for "data from ..." texts.
String formatMoment(MacPoolStrings s, DateTime t, DateTime now) {
  final l = t.toLocal();
  final n = now.toLocal();
  if (l.year == n.year && l.month == n.month && l.day == n.day) {
    return formatTime(l);
  }
  return '${formatDate(s, l, n)} ${formatTime(l)}';
}

/// "刚刚", "2 分钟前", "3 小时前", else the date.
String formatAgo(MacPoolStrings s, DateTime t, DateTime now) {
  final d = now.difference(t);
  if (d.inMinutes < 1) return s[S.justNow];
  if (d.inMinutes == 1) return s[S.minuteAgo];
  if (d.inMinutes < 60) return s.f(S.minutesAgo, {'n': d.inMinutes});
  if (d.inHours == 1) return s[S.hourAgo];
  if (d.inHours < 24) return s.f(S.hoursAgo, {'n': d.inHours});
  return formatDate(s, t, now);
}

/// Byte counts are decimal throughout the interface, as the relay meters
/// them and the portal shows them: 1 GB is 1 000 000 000 bytes, 1 MB is
/// 1 000 000 (the portal's client API document, section 5, item 8).
const _gb = 1000000000;
const _mb = 1000000;

/// Traffic as the portal counts it: GB with one decimal, whole MB below
/// 1 GB ("37.2 GB", "860 MB", "0.0 GB").
///
/// Always rounded down (truncated), in integer arithmetic: a remaining
/// balance is never shown as more than is left, and a used amount never as
/// more than was counted. "0.0 GB" means nothing at all; a positive amount
/// below 1 MB is "<1 MB", so a balance that still lets connections through
/// is never shown as none.
String formatBytes(int bytes) {
  if (bytes <= 0) return '0.0 GB';
  if (bytes < _mb) return '<1 MB';
  if (bytes < _gb) return '${bytes ~/ _mb} MB';
  final tenths = bytes ~/ (_gb ~/ 10);
  return '${tenths ~/ 10}.${tenths % 10} GB';
}

/// An amount in integer minor units of [currency] ("US$11.90", "¥85.68",
/// "12.50 EUR"). Two decimals, as the portal counts in cents.
String formatMoney(int cents, String currency) {
  final sign = cents < 0 ? '-' : '';
  final a = cents.abs();
  final v = '${a ~/ 100}.${(a % 100).toString().padLeft(2, '0')}';
  return switch (currency.toUpperCase()) {
    'USD' => '${sign}US\$$v',
    'CNY' => '$sign¥$v',
    'EUR' => '$sign€$v',
    'GBP' => '$sign£$v',
    'HKD' => '${sign}HK\$$v',
    final c => '$sign$v $c',
  };
}

/// A pack size: "50 GB" for whole GB (as packs are sold), else as
/// [formatBytes].
String formatPackBytes(int bytes) {
  if (bytes > 0 && bytes % _gb == 0) return '${bytes ~/ _gb} GB';
  return formatBytes(bytes);
}

/// Whole GB in [bytes], or null when it is not a whole number of GB.
int? wholeGb(int? bytes) {
  if (bytes == null || bytes <= 0 || bytes % _gb != 0) return null;
  return bytes ~/ _gb;
}
