import 'people.dart';
import 'when_where.dart';

enum MatchPeople {
  all('כולם יחד'),
  only('רק הם'),
  any('לפחות אחד');

  const MatchPeople(this.label);
  final String label;
}

class PeopleQuery {
  PeopleQuery(this.ids, this.mode, this.filter);
  final Set<String> ids;
  final MatchPeople mode;
  final String filter;
  Map<String, dynamic> json() => {'ids': ids.toList(), 'mode': mode.name, 'filter': filter};
  factory PeopleQuery.read(Map data) =>
      PeopleQuery(Set<String>.from(data['ids']), MatchPeople.values.byName(data['mode']), data['filter']);

  // The dedicated filter accepts a bare city as well as a Hebrew phrase.
  WhenWhere get criteria {
    final parsed = parseWhenWhere(filter);
    if (parsed.rest.isEmpty || parsed.place != null) return parsed;
    final city = parseWhenWhere('ב${parsed.rest}');
    if (city.place == null || city.rest.isNotEmpty) return parsed;
    return WhenWhere('', parsed.ranges, city.place, [...parsed.labels, ...city.labels]);
  }

  List<int> matches(PeopleSummary summary) {
    final members = [...summary.people, ...summary.groups].where((p) => ids.contains(p.id));
    if (ids.isEmpty || members.length != ids.length) return [];
    final result = members.first.photos.toSet();
    for (final p in members.skip(1)) {
      if (mode == MatchPeople.any) {
        result.addAll(p.photos);
      } else {
        result.retainAll(p.photos);
      }
    }
    if (mode == MatchPeople.only) {
      for (final p in summary.people) {
        if (!ids.contains(p.id)) result.removeAll(p.photos);
      }
    }
    return result.toList();
  }
}
