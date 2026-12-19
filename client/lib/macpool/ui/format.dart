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

const _gib = 1024 * 1024 * 1024;
const _mib = 1024 * 1024;

/// Traffic as the portal counts it: GB with one decimal, MB below 1 GB
/// ("37.2 GB", "860 MB", "0.0 GB").
String formatBytes(int bytes) {
  if (bytes <= 0) return '0.0 GB';
  if (bytes < _gib) return '${(bytes / _mib).round()} MB';
  return '${(bytes / _gib).toStringAsFixed(1)} GB';
}
