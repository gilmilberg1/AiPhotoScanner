// Numbers and dates as people read them in Hebrew.

String count(int v) {
  final s = v.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

const hebrewMonths = [
  'ינואר',
  'פברואר',
  'מרץ',
  'אפריל',
  'מאי',
  'יוני',
  'יולי',
  'אוגוסט',
  'ספטמבר',
  'אוקטובר',
  'נובמבר',
  'דצמבר',
];

const hebrewDays = ['שני', 'שלישי', 'רביעי', 'חמישי', 'שישי', 'שבת', 'ראשון'];

/// "היום", "אתמול", "שבת, 14 בדצמבר", or with the year when it isn't this year.
String dayLabel(DateTime d, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'היום';
  if (diff == 1) return 'אתמול';
  final base = '${d.day} ב${hebrewMonths[d.month - 1]}';
  if (diff < 7 && diff > 0) return '${hebrewDays[d.weekday - 1]}, $base';
  return d.year == n.year ? '${hebrewDays[d.weekday - 1]}, $base' : '$base ${d.year}';
}

/// A short day name for the photos: "היום", "אתמול", "17 בדצמבר", or with
/// the year when it is not this year.
String shortDayLabel(DateTime d, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final diff = DateTime(n.year, n.month, n.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return 'היום';
  if (diff == 1) return 'אתמול';
  final base = '${d.day} ב${hebrewMonths[d.month - 1]}';
  return d.year == n.year ? base : '$base ${d.year}';
}

/// "דצמבר" or "דצמבר 2024".
String monthLabel(DateTime d, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final name = hebrewMonths[d.month - 1];
  return d.year == n.year ? name : '$name ${d.year}';
}

/// "18:32".
String timeLabel(DateTime d) => '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
