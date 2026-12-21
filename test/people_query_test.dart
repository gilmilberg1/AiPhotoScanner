import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:photosearch/src/people.dart';
import 'package:photosearch/src/people_query.dart';

void main() {
  PersonInfo person(String id, List<int> photos) =>
      PersonInfo(id: id, name: id, count: photos.length, cover: FaceRef(photos.first, []), photos: photos);
  final summary = PeopleSummary(
    [
      person('a', [1, 2, 3]),
      person('b', [2, 3, 4]),
      person('c', [3]),
    ],
    [
      person('', [2, 4]),
    ],
    [],
  );
  PeopleQuery query(MatchPeople mode) => PeopleQuery({'a', 'b'}, mode, 'ירושלים 2024');
  test('all, union and only named people', () {
    expect(query(MatchPeople.all).matches(summary), [2, 3]);
    expect(query(MatchPeople.any).matches(summary), [1, 2, 3, 4]);
    expect(query(MatchPeople.only).matches(summary), [2]);
    expect(PeopleQuery({'a', 'gone'}, MatchPeople.any, '').matches(summary), isEmpty);
  });
  test('saved album resolves new photos and retains time and place', () {
    final q = PeopleQuery.read(jsonDecode(jsonEncode(query(MatchPeople.only).json())));
    final filter = q.criteria;
    expect(filter.rest, isEmpty);
    expect(filter.ranges, isNotEmpty);
    expect(filter.place, isNotNull);
    expect(
      q.matches(
        PeopleSummary(
          [
            person('a', [5]),
            person('b', [5]),
          ],
          [],
          [],
        ),
      ),
      [5],
    );
  });
}
