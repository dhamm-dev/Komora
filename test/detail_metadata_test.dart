import 'package:flutter_test/flutter_test.dart';
import 'package:komora/chapters.dart';

void main() {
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
