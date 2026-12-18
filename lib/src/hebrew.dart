// Hebrew query helper.
//
// Google's on-device translator sometimes turns short or domain words into
// something CLIP cannot use (a transliteration such as "Perlinim", or a word
// with another meaning). This small glossary gives a reliable English phrase
// for common words, mostly things people photograph: food, chocolate and
// sweets, gifts and packaging, places, people, animals and documents.
//
// When every word of a query is in the glossary, the app searches with the
// glossary phrase alone, so it also works before the translation model is
// downloaded. Otherwise the translator's text is used and the glossary words
// it recognised are added as a second prompt.

/// Result of looking up a Hebrew query in the glossary.
class GlossaryMatch {
  const GlossaryMatch(this.english, this.complete);

  /// English phrase built from the words found, in query order. Empty when
  /// nothing was found.
  final String english;

  /// True when every meaningful word of the query was found.
  final bool complete;
}

final _hebrewChars = RegExp(r'[\u0590-\u05ff\ufb1d-\ufb4f]');
bool hasHebrew(String text) => _hebrewChars.hasMatch(text);

/// Removes niqqud and Hebrew punctuation marks so lookups ignore them.
String _plain(String word) => word
    .replaceAll(RegExp(r'[\u0591-\u05c7]'), '')
    .replaceAll('״', '')
    .replaceAll('׳', '')
    .replaceAll('"', '')
    .replaceAll("'", '');

/// Words that carry no visual meaning in a photo search.
const _skip = {
  'של',
  'את',
  'עם',
  'גם',
  'או',
  'זה',
  'זו',
  'זאת',
  'יש',
  'תמונה',
  'תמונות',
  'תמונת',
  'צילום',
  'צילומים',
  'הרבה',
  'כמה',
  'אחד',
  'אחת',
  'כל',
  'ממש',
};

/// Multi-word phrases, matched before single words.
const _phrases = <String, String>{
  'שוקולד מריר': 'dark chocolate',
  'שוקולד לבן': 'white chocolate',
  'שוקולד חלב': 'milk chocolate',
  'טבלת שוקולד': 'chocolate bar',
  'טבלאות שוקולד': 'chocolate bars',
  'עוגת שוקולד': 'chocolate cake',
  'ממרח שוקולד': 'chocolate spread in a jar',
  'כדורי שוקולד': 'chocolate balls',
  'מארז מתנה': 'gift box',
  'מארזי מתנה': 'gift boxes',
  'קופסת מתנה': 'gift box',
  'סלסלת מתנה': 'gift basket',
  'יום הולדת': 'birthday party',
  'עוגת יום הולדת': 'birthday cake',
  'צילום מסך': 'screenshot of a phone screen',
  'צילומי מסך': 'screenshots of a phone screen',
  'חוף ים': 'beach and sea',
  'שקיעה בים': 'sunset over the sea',
  'בית כנסת': 'synagogue',
  'בית ספר': 'school',
  'גן ילדים': 'kindergarten',
  'ראש השנה': 'Rosh Hashanah holiday table with apples and honey',
  'ליל הסדר': 'Passover seder table',
  'חנוכייה דולקת': 'lit hanukkah menorah',
  'כרטיס ביקור': 'business card',
  'תעודת זהות': 'identity card',
  'רישיון נהיגה': 'driver license card',
  'ארוחת בוקר': 'breakfast',
  'ארוחת ערב': 'dinner',
  'אגוזי לוז': 'hazelnuts',
  'ממרח לוז': 'hazelnut chocolate spread in a jar',
  'חפיסת שוקולד': 'chocolate bar',
  'מארז שוקולד': 'chocolate gift box',
  'מארז פרלינים': 'box of chocolate pralines',
  'קופסת פרלינים': 'box of chocolate pralines',
  'צנצנת ממרח': 'jar of spread',
};

/// Single words. Plurals and common forms are listed where they differ.
const _words = <String, String>{
  // Chocolate and sweets.
  'שוקולד': 'chocolate',
  'שוקולדים': 'chocolates',
  'פרלין': 'chocolate praline bonbon',
  'פרלינה': 'chocolate praline bonbon',
  'פרלינים': 'chocolate pralines bonbons',
  'פרלינות': 'chocolate pralines bonbons',
  'בונבון': 'chocolate bonbon',
  'בונבונים': 'chocolate bonbons',
  'טראפל': 'chocolate truffle',
  'טראפלס': 'chocolate truffles',
  'טראפלים': 'chocolate truffles',
  'כמהין': 'chocolate truffles',
  'טבלה': 'chocolate bar',
  'טבלאות': 'chocolate bars',
  'טבלת': 'chocolate bar',
  'חפיסה': 'chocolate bar',
  'חפיסות': 'chocolate bars',
  'חפיסת': 'chocolate bar',
  'פודג': 'chocolate fudge',
  'פאדג': 'chocolate fudge',
  'קרמל': 'caramel',
  'נוגט': 'nougat',
  'גנאש': 'chocolate ganache',
  'ממתק': 'candy',
  'ממתקים': 'candies and sweets',
  'סוכריה': 'candy',
  'סוכריות': 'candies',
  'מרשמלו': 'marshmallows',
  'מקרון': 'macaron',
  'מקרונים': 'macarons',
  'עוגה': 'cake',
  'עוגות': 'cakes',
  'עוגיה': 'cookie',
  'עוגייה': 'cookie',
  'עוגיות': 'cookies',
  'עוגת': 'cake',
  'קאפקייק': 'cupcake',
  'קאפקייקס': 'cupcakes',
  'מאפה': 'pastry',
  'מאפים': 'pastries',
  'קרואסון': 'croissant',
  'דונאט': 'donut',
  'סופגניה': 'sufganiyah jelly donut',
  'סופגנייה': 'sufganiyah jelly donut',
  'סופגניות': 'sufganiyot jelly donuts',
  'גלידה': 'ice cream',
  'ממרח': 'spread in a jar',
  'צנצנת': 'glass jar',
  'צנצנות': 'glass jars',
  'אגוזים': 'nuts',
  'אגוזי': 'nuts',
  'שקדים': 'almonds',
  'פיסטוק': 'pistachio',
  'פיסטוקים': 'pistachios',
  'לוז': 'hazelnut',
  'קוקוס': 'coconut',
  'תות': 'strawberry',
  'תותים': 'strawberries',
  'פירות': 'fruit',
  'פרי': 'fruit',
  'קקאו': 'cocoa',
  'קפה': 'coffee',
  'תה': 'tea',
  'יין': 'wine',
  'בירה': 'beer',
  'לחם': 'bread',
  'חלה': 'challah bread',
  'חלות': 'challah breads',
  'פיצה': 'pizza',
  'המבורגר': 'hamburger',
  'סלט': 'salad',
  'אוכל': 'food',
  'מנה': 'dish of food',
  'ארוחה': 'meal',
  // Gifts and packaging.
  'מארז': 'gift box',
  'מארזים': 'gift boxes',
  'קופסה': 'box',
  'קופסא': 'box',
  'קופסאות': 'boxes',
  'קופסת': 'box',
  'מתנה': 'gift',
  'מתנות': 'gifts',
  'אריזה': 'packaging',
  'אריזות': 'packaging',
  'סרט': 'ribbon',
  'סרטים': 'ribbons',
  'בלון': 'balloon',
  'בלונים': 'balloons',
  'זר': 'bouquet',
  'פרחים': 'flowers',
  'פרח': 'flower',
  'לב': 'heart shape',
  'לבבות': 'heart shapes',
  'מגש': 'tray',
  'מגשים': 'trays',
  'שקית': 'bag',
  'מדבקה': 'sticker label',
  'לוגו': 'logo',
  'תווית': 'label',
  // Documents and screens.
  'קבלה': 'receipt',
  'קבלות': 'receipts',
  'חשבונית': 'invoice document',
  'חשבוניות': 'invoice documents',
  'מסמך': 'document',
  'מסמכים': 'documents',
  'מכתב': 'letter',
  'טופס': 'form document',
  'מסך': 'screen',
  'פתק': 'handwritten note',
  'שלט': 'sign',
  'תפריט': 'menu',
  'כרטיס': 'card',
  'דרכון': 'passport',
  // People and animals.
  'אני': 'person',
  'אנשים': 'people',
  'איש': 'man',
  'אישה': 'woman',
  'ילד': 'child',
  'ילדה': 'girl',
  'ילדים': 'children',
  'תינוק': 'baby',
  'תינוקת': 'baby',
  'משפחה': 'family',
  'חברים': 'friends',
  'סלפי': 'selfie',
  'כלב': 'dog',
  'כלבה': 'dog',
  'כלבים': 'dogs',
  'חתול': 'cat',
  'חתולה': 'cat',
  'חתולים': 'cats',
  'ציפור': 'bird',
  'ציפורים': 'birds',
  'סוס': 'horse',
  'דג': 'fish',
  // Places and things.
  'ים': 'sea',
  'חוף': 'beach',
  'בריכה': 'swimming pool',
  'הר': 'mountain',
  'הרים': 'mountains',
  'שקיעה': 'sunset',
  'זריחה': 'sunrise',
  'שמיים': 'sky',
  'שמים': 'sky',
  'שלג': 'snow',
  'גשם': 'rain',
  'עץ': 'tree',
  'עצים': 'trees',
  'יער': 'forest',
  'פארק': 'park',
  'גינה': 'garden',
  'רחוב': 'street',
  'עיר': 'city',
  'בית': 'house',
  'מטבח': 'kitchen',
  'סלון': 'living room',
  'חנות': 'shop',
  'דוכן': 'market stall',
  'שוק': 'market',
  'מסעדה': 'restaurant',
  'חתונה': 'wedding',
  'מסיבה': 'party',
  'רכב': 'car',
  'מכונית': 'car',
  'אוטו': 'car',
  'אוטובוס': 'bus',
  'אופניים': 'bicycle',
  'מטוס': 'airplane',
  'ספה': 'sofa',
  'שולחן': 'table',
  'כיסא': 'chair',
  'מיטה': 'bed',
  'טלפון': 'phone',
  'מחשב': 'computer',
  'ספר': 'book',
  'ספרים': 'books',
  'נעליים': 'shoes',
  'שמלה': 'dress',
  'חנוכייה': 'hanukkah menorah',
  'נרות': 'candles',
  'נר': 'candle',
  // Colours and materials (masculine, feminine, plural).
  'לבן': 'white', 'לבנה': 'white', 'לבנים': 'white', 'לבנות': 'white',
  'שחור': 'black', 'שחורה': 'black', 'שחורים': 'black', 'שחורות': 'black',
  'אדום': 'red', 'אדומה': 'red', 'אדומים': 'red', 'אדומות': 'red',
  'ורוד': 'pink', 'ורודה': 'pink', 'ורודים': 'pink', 'ורודות': 'pink',
  'כחול': 'blue', 'כחולה': 'blue', 'כחולים': 'blue', 'כחולות': 'blue',
  'ירוק': 'green', 'ירוקה': 'green', 'ירוקים': 'green', 'ירוקות': 'green',
  'צהוב': 'yellow', 'צהובה': 'yellow', 'צהובים': 'yellow', 'צהובות': 'yellow',
  'סגול': 'purple', 'סגולה': 'purple', 'סגולים': 'purple', 'סגולות': 'purple',
  'כתום': 'orange', 'כתומה': 'orange', 'כתומים': 'orange', 'כתומות': 'orange',
  'חום': 'brown', 'חומה': 'brown', 'חומים': 'brown', 'חומות': 'brown',
  'אפור': 'grey', 'אפורה': 'grey', 'אפורים': 'grey', 'אפורות': 'grey',
  'זהב': 'gold', 'זהוב': 'golden', 'זהובה': 'golden', 'מוזהב': 'gold',
  'כסף': 'silver', 'כסוף': 'silver', 'כסופה': 'silver',
  'מריר': 'dark', 'מרירה': 'dark',
  'גדול': 'big', 'גדולה': 'big', 'גדולים': 'big', 'גדולות': 'big',
  'קטן': 'small', 'קטנה': 'small', 'קטנים': 'small', 'קטנות': 'small',
  // Positions.
  'על': 'on', 'ליד': 'next to', 'בתוך': 'inside', 'מעל': 'above',
  'מתחת': 'under', 'לצד': 'beside', 'מול': 'in front of',
};

/// Prefix letters that Hebrew attaches to words (and, the, in, to, from...).
const _prefixes = ['ו', 'ה', 'ב', 'ל', 'מ', 'ש', 'כ'];

String? _lookupWord(String word) {
  final direct = _words[word];
  if (direct != null) return direct;
  // Strip up to two attached prefixes, e.g. "והפרלינים", "בקופסה".
  var w = word;
  for (var i = 0; i < 2 && w.length > 2; i++) {
    if (!_prefixes.contains(w[0])) break;
    w = w.substring(1);
    final hit = _words[w];
    if (hit != null) return hit;
  }
  return null;
}

String? _lookupPhrase(List<String> words) {
  final phrase = words.join(' ');
  final direct = _phrases[phrase];
  if (direct != null) return direct;
  final first = words.first;
  if (first.length > 2 && _prefixes.contains(first[0])) {
    return _phrases[[first.substring(1), ...words.skip(1)].join(' ')];
  }
  return null;
}

/// Looks the query up in the glossary.
GlossaryMatch glossary(String query) {
  final words = _plain(query)
      .split(RegExp(r'[\s,.;:!?()\-–/]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  final out = <String>[];
  var missing = false;
  var meaningful = 0;
  var i = 0;
  while (i < words.length) {
    // Longest phrase first (three words, then two).
    String? hit;
    var used = 1;
    for (final n in [3, 2]) {
      if (i + n <= words.length) {
        hit = _lookupPhrase(words.sublist(i, i + n));
        if (hit != null) {
          used = n;
          break;
        }
      }
    }
    final word = words[i];
    if (hit == null && _skip.contains(word)) {
      i++;
      continue;
    }
    if (hit == null && !hasHebrew(word)) {
      // English words and numbers pass through as they are.
      hit = word;
    }
    hit ??= _lookupWord(word);
    meaningful++;
    if (hit == null) {
      missing = true;
    } else if (out.isEmpty || out.last != hit) {
      out.add(hit);
    }
    i += used;
  }
  // Drop a position word left dangling at either end.
  const positions = {
    'on',
    'next to',
    'inside',
    'above',
    'under',
    'beside',
    'in front of',
  };
  while (out.isNotEmpty && positions.contains(out.first)) {
    out.removeAt(0);
  }
  while (out.isNotEmpty && positions.contains(out.last)) {
    out.removeLast();
  }
  return GlossaryMatch(
    out.join(' '),
    !missing && meaningful > 0 && out.isNotEmpty,
  );
}

/// The CLIP prompts for an English description. CLIP was trained on photo
/// captions, so "a photo of ..." usually ranks better than the bare words;
/// averaging both keeps short object names working too.
List<String> prompts(String english) {
  final e = english.trim();
  if (e.isEmpty) return const [];
  return [e, 'a photo of $e'];
}
