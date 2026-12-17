import 'package:flutter_test/flutter_test.dart';
import 'package:komora/genres.dart';
import 'package:komora/dashboard.dart';

void main() {
  test('multi-genre requires all selected genres', () {
    expect(matchesAllGenres({'action', 'fantasy', 'comedy'}, {'action', 'fantasy'}), isTrue);
    expect(matchesAllGenres({'action'}, {'action', 'fantasy'}), isFalse);
    expect(matchesAllGenres({'fantasy'}, {'action', 'fantasy'}), isFalse);
    expect(matchesAllGenres({}, {}), isTrue);
    expect(canonicalGenre('School Life'), 'school-life');
  });
  test('hasil sumber dengan satu genre tidak lolos filter gabungan', () {
    final item = Manga.fromJson({'manga_id': 'x', 'title': 'Contoh', 'taxonomy': {'Genre': [{'name': 'Action'}]}});
    expect(matchesAllGenres(item.genres, {'action', 'fantasy'}), isFalse);
  });
}
