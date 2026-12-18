import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';

void main() {
  test('tanggal terbit Shinigami tidak ditebak jika kosong atau tidak valid', () {
    final data = {'chapter_id': '1', 'chapter_number': 125, 'release_date': '2026-12-14T10:00:00Z'};
    expect(ChapterData.fromJson(data).releaseDate, DateTime.parse('2026-12-14T10:00:00Z'));
    expect(ChapterData.fromJson({...data, 'release_date': 'kemarin'}).releaseDate, isNull);
    expect(formatChapterDate(DateTime(2026, 12, 14)), 'Sen, 14 Des 2026');
  });
  test('status yang tidak dikenal tidak ditebak', () {
    expect(shinigamiStatus(1), 'Ongoing');
    expect(shinigamiStatus(2), 'Complete');
    expect(shinigamiStatus(9), isNull);
  });
  test('genre memiliki warna yang stabil dan berbeda', () {
    expect(genreColor('Action'), genreColor('action'));
    expect(genreColor('Action'), isNot(genreColor('Fantasy')));
    expect(genreColor('Romance'), isNot(genreColor('Mystery')));
  });
  test('data rekomendasi mempertahankan id, cover, dan judul', () {
    final comic = RecommendedComic.fromJson({'manga_id': 'a', 'title': 'Judul', 'cover_image_url': 'https://example.com/cover.jpg'});
    expect(comic.id, 'a'); expect(comic.title, 'Judul'); expect(comic.cover, 'https://example.com/cover.jpg');
  });
}
