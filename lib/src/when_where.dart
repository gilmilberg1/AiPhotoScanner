// Finds "when" and "where" words in a Hebrew search, like "בקיץ שעבר" or
// "ליד הבית", and turns them into date ranges and a place. What is left is
// searched by picture as before. Everything runs on the phone.

import 'dart:math' as math;

/// A place to search near.
class Place {
  const Place.near(this.label, this.lat, this.lon, this.km) : kind = 'near';
  const Place.home(this.km) : kind = 'home', label = 'ליד הבית', lat = 0, lon = 0;
  const Place.abroad() : kind = 'abroad', label = 'בחו"ל', lat = 0, lon = 0, km = 0;
  const Place.israel() : kind = 'israel', label = 'בארץ', lat = 0, lon = 0, km = 0;

  final String kind, label;
  final double lat, lon, km;

  Map<String, Object> toMap() => {
    'place': kind,
    if (kind == 'near' || kind == 'home') 'km': km,
    if (kind == 'near') 'lat': lat,
    if (kind == 'near') 'lon': lon,
  };
}

/// What the search understood.
class WhenWhere {
  const WhenWhere(this.rest, this.ranges, this.place, this.labels);

  /// The words left to search by picture (may be empty).
  final String rest;

  /// Pairs of [from, to) in ms since epoch; empty means any time.
  final List<int> ranges;
  final Place? place;

  /// Short Hebrew words for what was understood, e.g. "קיץ 2026".
  final List<String> labels;

  bool get filters => ranges.isNotEmpty || place != null;
  String get label => labels.join(' · ');

  Map<String, Object>? toFilter() => filters ? {if (ranges.isNotEmpty) 'ranges': ranges, ...?place?.toMap()} : null;
}

const _months = [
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

/// Seasons as they are felt in Israel: [first month, number of months].
const _seasons = {'קיץ': (6, 3), 'סתיו': (9, 3), 'חורף': (12, 3), 'אביב': (3, 3)};

/// Towns and areas: lat, lon, radius in km.
const _places = <String, (double, double, double)>{
  'תל אביב': (32.0853, 34.7818, 7),
  'תל-אביב': (32.0853, 34.7818, 7),
  'יפו': (32.0504, 34.7522, 3),
  'ירושלים': (31.7683, 35.2137, 9),
  'חיפה': (32.7940, 34.9896, 8),
  'באר שבע': (31.2520, 34.7915, 7),
  'אילת': (29.5577, 34.9519, 8),
  'נתניה': (32.3215, 34.8532, 5),
  'הרצליה': (32.1624, 34.8447, 4),
  'רמת גן': (32.0684, 34.8248, 3),
  'גבעתיים': (32.0722, 34.8125, 2),
  'חולון': (32.0158, 34.7874, 3),
  'בת ים': (32.0171, 34.7454, 3),
  'ראשון לציון': (31.9730, 34.7925, 5),
  'פתח תקווה': (32.0840, 34.8878, 5),
  'פתח תקוה': (32.0840, 34.8878, 5),
  'רחובות': (31.8928, 34.8113, 4),
  'נס ציונה': (31.9293, 34.7987, 3),
  'אשדוד': (31.8044, 34.6553, 6),
  'אשקלון': (31.6688, 34.5743, 6),
  'כפר סבא': (32.1782, 34.9076, 4),
  'רעננה': (32.1848, 34.8713, 3),
  'הוד השרון': (32.1500, 34.8889, 3),
  'רמת השרון': (32.1461, 34.8394, 3),
  'מודיעין': (31.8980, 35.0104, 5),
  'בית שמש': (31.7470, 34.9881, 5),
  'מעלה אדומים': (31.7770, 35.2980, 4),
  'נהריה': (33.0078, 35.0947, 4),
  'עכו': (32.9281, 35.0820, 4),
  'טבריה': (32.7922, 35.5312, 5),
  'הכנרת': (32.8231, 35.5831, 14),
  'כנרת': (32.8231, 35.5831, 14),
  'צפת': (32.9646, 35.4960, 4),
  'נצרת': (32.6996, 35.3035, 5),
  'עפולה': (32.6091, 35.2892, 4),
  'כרמיאל': (32.9171, 35.2952, 4),
  'קיסריה': (32.5000, 34.9000, 4),
  'זכרון יעקב': (32.5707, 34.9524, 3),
  'חדרה': (32.4340, 34.9196, 5),
  'רמלה': (31.9279, 34.8625, 3),
  'לוד': (31.9510, 34.8881, 3),
  'יבנה': (31.8780, 34.7390, 3),
  'קריית שמונה': (33.2073, 35.5697, 4),
  'קרית שמונה': (33.2073, 35.5697, 4),
  'ערד': (31.2589, 35.2128, 4),
  'דימונה': (31.0700, 35.0330, 4),
  'מצפה רמון': (30.6100, 34.8010, 6),
  'ים המלח': (31.5000, 35.4500, 25),
  'הגולן': (33.0000, 35.7500, 30),
  'הרמת הגולן': (33.0000, 35.7500, 30),
};

final _sp = RegExp(r'\s+');

DateTime _d(int y, int m, [int d = 1]) => DateTime(y, m, d);

/// [from, to) for a season or month that starts in [month] of [year] and
/// lasts [months] months.
List<int> _span(int year, int month, int months) {
  final from = _d(year, month);
  final to = _d(year, month + months);
  return [from.millisecondsSinceEpoch, to.millisecondsSinceEpoch];
}

/// Understands time and place words in [query], as of [now].
WhenWhere parseWhenWhere(String query, {DateTime? now}) {
  final n = now ?? DateTime.now();
  var text = ' ${query.replaceAll('״', '"').replaceAll('׳', "'").replaceAll(_sp, ' ').trim()} ';
  final ranges = <int>[];
  final labels = <String>[];
  Place? place;

  // Removes what [re] matched and returns the match.
  RegExpMatch? take(RegExp re) {
    final m = re.firstMatch(text);
    if (m == null) return null;
    text = '${text.substring(0, m.start)} ${text.substring(m.end)}';
    return m;
  }

  final today = _d(n.year, n.month, n.day);
  int ms(DateTime d) => d.millisecondsSinceEpoch;
  void range(DateTime from, DateTime to, String label) {
    ranges.addAll([ms(from), ms(to)]);
    labels.add(label);
  }

  // Which year of a recurring span: 'last' = the latest one that has ended,
  // 'this' = the latest one that has started.
  int pickYear(int month, int months, String which) {
    for (var y = n.year; y > n.year - 3; y--) {
      final s = _span(y, month, months);
      if (which == 'last' && s[1] <= ms(n)) return y;
      if (which == 'this' && s[0] <= ms(n)) return y;
    }
    return n.year - 1;
  }

  const last = r'(?:ה?שעבר|ה?שעברה|ה?אחרון|ה?אחרונה|ה?קודם|ה?קודמת)';
  const current = r'(?:ה?זה|ה?זאת|ה?נוכחי|ה?נוכחית|השנה)';
  const pre = r'(?<=\s)(?:ב|מ|מה|ב-|ב־)?(?:ה)?';
  const year = r'((?:19|20)\d\d)';

  // Places.
  if (take(RegExp(r'(?<=\s)(?:ב|מ)?(?:חו"ל|חול|חו״ל|חוץ לארץ|חוצלארץ)(?=\s)')) != null) {
    place = const Place.abroad();
  } else if (take(RegExp(r'(?<=\s)(?:ליד|בסביבת|באזור|קרוב ל)\s?ה?בית(?: שלי| שלנו)?(?=\s)')) != null) {
    place = const Place.home(2);
  } else if (take(RegExp(r'(?<=\s)(?:ב|מ)בית(?: שלי| שלנו)?(?=\s)')) != null ||
      take(RegExp(r'(?<=\s)(?:ב|מ)הבית(?: שלי| שלנו)?(?=\s)')) != null) {
    place = const Place.home(0.6);
  } else if (take(RegExp(r'(?<=\s)(?:ב|מ)(?:ישראל|הארץ)(?=\s)')) != null) {
    place = const Place.israel();
  } else {
    // Longest names first, so "בת ים" wins over anything inside it.
    final names = _places.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final name in names) {
      final m = take(RegExp(r'(?<=\s)(?:ב|מ|ל|ליד |באזור |ב-|ב־)' + RegExp.escape(name) + r'(?=\s)'));
      if (m != null) {
        final p = _places[name]!;
        place = Place.near(name.replaceAll('-', ' '), p.$1, p.$2, p.$3);
        break;
      }
    }
  }
  // Relative days, weeks, months, years.
  if (take(RegExp(r'(?<=\s)(?:מ|מה)?היום(?=\s)')) != null) {
    range(today, today.add(const Duration(days: 1)), 'היום');
  }
  if (take(RegExp(r'(?<=\s)(?:מ)?שלשום(?=\s)')) != null) {
    final d = _d(n.year, n.month, n.day - 2);
    range(d, _d(d.year, d.month, d.day + 1), 'שלשום');
  }
  if (take(RegExp(r'(?<=\s)(?:מ)?אתמול(?=\s)')) != null) {
    final d = _d(n.year, n.month, n.day - 1);
    range(d, today, 'אתמול');
  }
  // The Israeli week starts on Sunday.
  final weekStart = _d(n.year, n.month, n.day - (n.weekday % 7));
  if (take(RegExp(pre + r'שבוע ' + last + r'(?=\s)')) != null) {
    range(_d(weekStart.year, weekStart.month, weekStart.day - 7), weekStart, 'שבוע שעבר');
  } else if (take(RegExp(r'(?<=\s)(?:מ)?השבוע(?=\s)')) != null) {
    range(weekStart, today.add(const Duration(days: 1)), 'השבוע');
  }
  if (take(RegExp(pre + r'חודש ' + last + r'(?=\s)')) != null) {
    range(_d(n.year, n.month - 1), _d(n.year, n.month), 'חודש שעבר');
  } else if (take(RegExp(r'(?<=\s)(?:מ)?החודש(?=\s)')) != null) {
    range(_d(n.year, n.month), today.add(const Duration(days: 1)), 'החודש');
  }
  if (take(RegExp(pre + r'שנה ' + last + r'(?=\s)')) != null) {
    range(_d(n.year - 1, 1), _d(n.year, 1), '${n.year - 1}');
  }
  final ago = take(RegExp(r'(?<=\s)(?:מ)?לפני (שנה|שנתיים|(\d+) שנים)(?=\s)'));
  if (ago != null) {
    final years = ago.group(1) == 'שנה'
        ? 1
        : ago.group(1) == 'שנתיים'
        ? 2
        : int.parse(ago.group(2)!);
    final mid = _d(n.year - years, n.month, n.day);
    range(
      _d(mid.year, mid.month, mid.day - 45),
      _d(mid.year, mid.month, mid.day + 45),
      years == 1
          ? 'לפני שנה'
          : years == 2
          ? 'לפני שנתיים'
          : 'לפני $years שנים',
    );
  }

  // Seasons and months, with "last", "this", a year, or nothing (every year).
  void recurring(String word, int month, int months, String name) {
    final m = take(RegExp(pre + word + r'(?: (?:' + last + r'|' + current + r'|(?:של |בשנת )?' + year + r'))?(?=\s)'));
    if (m == null) return;
    final whole = m.group(0)!;
    final y = m.group(1);
    if (y != null) {
      final s = _span(int.parse(y), month, months);
      ranges.addAll(s);
      labels.add('$name $y');
    } else if (RegExp(last).hasMatch(whole.substring(whole.indexOf(word) + word.length))) {
      final yy = pickYear(month, months, 'last');
      ranges.addAll(_span(yy, month, months));
      labels.add('$name $yy');
    } else if (RegExp(current).hasMatch(whole.substring(whole.indexOf(word) + word.length)) ||
        whole.contains('ה$word')) {
      final yy = pickYear(month, months, 'this');
      ranges.addAll(_span(yy, month, months));
      labels.add('$name $yy');
    } else {
      for (var yy = n.year; yy >= 1990; yy--) {
        final s = _span(yy, month, months);
        if (s[0] <= ms(n)) ranges.addAll(s);
      }
      labels.add('$name, כל השנים');
    }
  }

  _seasons.forEach((word, s) => recurring(word, s.$1, s.$2, word));
  for (var i = 0; i < 12; i++) {
    recurring(_months[i], i + 1, 1, _months[i]);
  }

  // A bare year: "2023", "ב-2023", "בשנת 2023".
  final y = take(RegExp(r'(?<=\s)(?:ב|מ|ב-|ב־|מ-)?(?:שנת )?' + year + r'(?=\s)'));
  if (y != null) {
    final yy = int.parse(y.group(1)!);
    range(_d(yy, 1), _d(yy + 1, 1), '$yy');
  }
  if (take(RegExp(r'(?<=\s)(?:מ)?השנה(?=\s)')) != null) {
    range(_d(n.year, 1), today.add(const Duration(days: 1)), '${n.year}');
  }

  if (place != null) labels.add(place.label);

  // Leftover glue words ("של", "מ") carry no picture meaning.
  var rest = text.replaceAll(_sp, ' ').trim();
  if (ranges.isNotEmpty || place != null) {
    rest = rest
        .split(' ')
        .where((w) => !const {'של', 'מ', 'ב', 'תמונות', 'תמונה', 'כל', 'את', 'מה'}.contains(w))
        .join(' ');
  }
  return WhenWhere(rest, ranges, place, labels);
}

const _sameAs = {'תל-אביב', 'פתח תקוה', 'כנרת', 'הרמת הגולן', 'קרית שמונה'};

bool _inIsrael(double lat, double lon) => lat > 29.45 && lat < 33.35 && lon > 34.2 && lon < 35.95;

double _km(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLon = rad(lon2 - lon1);
  final a =
      math.pow(math.sin(dLat / 2), 2) + math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.sqrt(a));
}

/// A short Hebrew name for where a photo was taken: the nearest known town,
/// or "בארץ" / "בחו"ל". Null when [lat]/[lon] are unknown.
String? placeName(double lat, double lon) {
  if (lat.isNaN || lon.isNaN) return null;
  String? best;
  var bestScore = double.infinity;
  _places.forEach((name, p) {
    if (_sameAs.contains(name)) return;
    final d = _km(lat, lon, p.$1, p.$2);
    if (d > p.$3 * 1.6) return;
    final score = d / p.$3;
    if (score < bestScore) {
      bestScore = score;
      best = name;
    }
  });
  if (best != null) return best;
  return _inIsrael(lat, lon) ? 'בארץ' : 'בחו"ל';
}
