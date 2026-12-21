// Hebrew search words with more than one meaning in photos. The dictionary
// gives the first meaning; the search screen offers the others as buttons.

import 'hebrew.dart';

/// A meaning to choose: the words shown on the button, and the English the
/// photo model searches with.
typedef Sense = (String label, String english);

const _senses = <String, List<Sense>>{
  'עכבר': [('עכבר מחשב', 'a computer mouse'), ('עכבר, החיה', 'a small grey mouse rodent animal')],
  'עכברים': [('עכבר מחשב', 'computer mice'), ('עכברים, החיה', 'small grey mouse rodents')],
  'שלט': [('שלט רחוק', 'a remote control'), ('שלט, כמו של חנות', 'a sign with writing')],
  'שלטים': [('שלטים רחוקים', 'remote controls'), ('שלטים, כמו של חנות', 'signs with writing')],
  'מפה': [('מפה, כמו של מקום', 'a map'), ('מפה לשולחן', 'a tablecloth on a table')],
  'מפות': [('מפות של מקומות', 'maps'), ('מפות לשולחן', 'tablecloths on tables')],
  'מפתח': [('מפתח לדלת', 'a door key'), ('מפתח ברגים', 'a wrench tool')],
  'מפתחות': [('מפתחות לדלת', 'keys on a keychain'), ('מפתחות ברגים', 'wrench tools')],
  'שעון': [('שעון קיר', 'a wall clock'), ('שעון יד', 'a wristwatch')],
  'כדור': [('כדור למשחק', 'a ball'), ('כדור תרופה', 'a pill tablet')],
  'כדורים': [('כדורים למשחק', 'balls'), ('כדורי תרופה', 'pills and tablets')],
  'מטבע': [('מטבע, כסף קטן', 'a coin'), ('מטבע של מדינה', 'banknotes and coins money')],
  'גלגל': [('גלגל של רכב', 'a car wheel tire'), ('גלגל ענק', 'a ferris wheel')],
  'כוכב': [('כוכב בשמיים', 'stars in the night sky'), ('צורת כוכב', 'a star shape decoration')],
  'כוכבים': [('כוכבים בשמיים', 'stars in the night sky'), ('צורות כוכב', 'star shape decorations')],
  'קשת': [('קשת בענן', 'a rainbow'), ('קשת וחצים', 'a bow and arrow')],
  'מטען': [('מטען לטלפון', 'a phone charger cable'), ('מטען, מזוודות', 'luggage and suitcases')],
  'סוללה': [('סוללה, בטריה', 'a battery'), ('סוללה ליד המים', 'a stone embankment by the water')],
  'תיק': [('תיק לנשיאה', 'a bag'), ('תיק מסמכים', 'a document folder')],
  'לוח': [('לוח כיתה', 'a whiteboard'), ('לוח שנה', 'a calendar')],
  'עלה': [('עלה של עץ', 'a green leaf'), ('עלים בסתיו', 'autumn leaves')],
  'כנף': [('כנף של ציפור', 'a bird wing'), ('כנף של מטוס', 'an airplane wing')],
  'ברז': [('ברז מים', 'a water faucet tap'), ('ברז כיבוי אש', 'a fire hydrant')],
};

/// The meanings to offer for [query], when it is one word with several.
List<Sense> sensesOf(String query) {
  final g = glossary(query);
  if (g.parts.length != 1) return const [];
  final w = g.parts.single.$1;
  final found = _senses[w];
  if (found != null) return found;
  // "העכבר", "בשלט": with one letter in front.
  if (w.length > 2 && 'והבלמשכ'.contains(w[0])) return _senses[w.substring(1)] ?? const [];
  return const [];
}
