import 'package:flutter_test/flutter_test.dart';
import 'package:komora/webtoon.dart';
import 'package:komora/chapters.dart';
import 'package:komora/cache.dart';

void main() {
  const series = 'https://www.webtoons.com/id/fantasy/example/list?title_no=123';
  const viewer = 'https://www.webtoons.com/id/fantasy/example/prolog/viewer?title_no=123&amp;episode_no=1';
  test('katalog memakai jadwal harian dan pencarian kedua kategori', () async {
    final requests = <Uri>[];
    final source = Webtoon(fetch: (uri) async { requests.add(uri); return ''; });
    await source.browse(page: 2);
    expect(requests.single.path, '/id/originals/tuesday');
    requests.clear();
    await source.browse(query: 'wee', page: 2);
    expect(requests.map((uri) => uri.path), containsAll(['/id/search/originals', '/id/search/canvas']));
    expect(requests.every((uri) => uri.queryParameters['page'] == '2' && uri.queryParameters['keyword'] == 'wee'), isTrue);
  });
  test('katalog hanya mengambil serial WEBTOON dan menghindari duplikat', () {
    final comics = Webtoon.parseCatalog('''
      <a class="link _card_item" href="$series"><img src="https://webtoon-phinf.pstatic.net/a.jpg"><strong class="title">A &amp; B</strong></a>
      <a class="link _originals_title_a" href="$series"><strong class="title">Duplikat</strong></a>
      <a class="_card_item" href="https://example.com/id/x/list?title_no=99"><strong class="title">Lain</strong></a>''');
    expect(comics, hasLength(1));
    expect(comics.single.title, 'A & B');
    expect(comics.single.id, 'webtoon:$series');
  });
  test('episode memakai tautan asli dan menjaga judul prolog atau ekstra', () {
    final list = Webtoon.parseEpisodes('''<div id="topEpisodeList"><ul>
      <li data-episode-no="1"><a href="$viewer"><span class="subj">Prolog</span></a></li>
      <li data-episode-no="2"><a href="https://www.webtoons.com/id/fantasy/example/extra/viewer?title_no=123&amp;episode_no=2"><span class="subj">Ekstra</span></a></li>
      <li data-episode-no="3"><a href="https://example.com/viewer?title_no=123&amp;episode_no=3"><span class="subj">Asing</span></a></li>
      </ul></div>''', titleNo: '123');
    expect(list.map((e) => e.number), [2, 1]);
    expect(list.last.title, 'Prolog');
    expect(ChapterData(list.last.id, list.last.number, list.last.title).label, 'Prolog');
  });
  test('reader hanya memuat gambar dari kontainer dan host WEBTOON', () {
    final pages = Webtoon.parsePages('''<img class="_images" data-url="https://webtoon-phinf.pstatic.net/outside.jpg">
      <div id="_imageList"><img class="_images" data-url="https://webtoon-phinf.pstatic.net/a.jpg">
      <img class="_images" data-url="https://example.com/b.jpg"><img class="_images" data-url="https://webtoon-phinf.pstatic.net/c.jpg"></div>''');
    expect(pages.map((e) => e.path), ['/a.jpg', '/c.jpg']);
    expect(comicImageHeaders(pages.first)['Referer'], 'https://www.webtoons.com/');
  });
  test('daftar episode menggabungkan episode asli dan metadata terbaru', () async {
    final calls = <Uri>[];
    final source = Webtoon(fetch: (uri) async {
      calls.add(uri);
      if (uri.path.endsWith('/list')) {
        return '''<a id="_btnEpisode" href="$viewer"></a>
        <ul id="_listUl"><li data-episode-no="2"><a href="https://www.webtoons.com/id/fantasy/example/extra/viewer?title_no=123&amp;episode_no=2"><span class="subj">Ekstra</span><span class="date">20 Des 2026</span></a></li></ul>''';
      }
      return '''<div id="topEpisodeList"><ul><li data-episode-no="1"><a href="$viewer"><span class="subj">Prolog</span></a></li></ul></div>''';
    });
    final chapters = await source.chapters('webtoon:$series');
    expect(chapters.map((e) => e.number), [2, 1]);
    expect(chapters.first.date, '20 Des 2026');
    expect(calls, hasLength(2));
    expect(comicSource('webtoon:$series'), 'WEBTOON');
  });
  test('episode kosong dan alamat asing ditolak', () async {
    final source = Webtoon(fetch: (_) async => '<div id="_imageList"></div>');
    await expectLater(source.pages('webtoon:https://example.com/id/x/viewer?title_no=1&episode_no=1'), throwsFormatException);
    await expectLater(source.pages('webtoon:https://www.webtoons.com/id/x/viewer?title_no=1&episode_no=1'), throwsFormatException);
  });
}
