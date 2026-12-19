import 'package:flutter_test/flutter_test.dart';
import 'package:komora/komiku.dart';
import 'package:komora/chapters.dart';
import 'package:komora/cache.dart';

void main() {
  test('katalog menggunakan pagination dan filter sumber, pencarian hanya diminta sekali', () async {
    final requested = <Uri>[];
    final source = Komiku(fetch: (uri) async { requested.add(uri); return ''; });
    await source.browse(page: 2, genres: {'action'});
    await source.browse(query: 'one piece', page: 1);
    await source.browse(query: 'one piece', page: 2);
    expect(requested.length, 2);
    expect(requested.first.host, 'api.komiku.org');
    expect(requested.first.path, '/manga/page/2/');
    expect(requested.first.queryParameters['genre'], 'action');
    expect(requested.last.queryParameters['s'], 'one piece');
  });
  test('katalog mengambil judul dan menolak tautan sumber lain', () {
    final comics = Komiku.parseCatalog('''
      <article class="ls2"><img src="https://thumbnail.komiku.to/c.jpg"><h3><a href="/manga/a/">Judul A</a></h3></article>
      <article class="ls2"><h3><a href="https://example.com/manga/b/">Lain</a></h3></article>
      <div class="bge"><img src="https://example.com/not-cover.jpg"><a href="/manga/b/"><h3>Judul B</h3></a></div>
    ''');
    expect(comics.map((item) => item.id), ['komiku:/manga/a/', 'komiku:/manga/b/']);
    expect(comics.first.cover, 'https://thumbnail.komiku.to/c.jpg');
    expect(comics.last.cover, isEmpty);
  });
  test('chapter dan tanggal berasal dari baris yang sama', () {
    final chapters = Komiku.parseChapters('''<table id="Daftar_Chapter">
      <tr data-ch="12.5"><td class="judulseries"><a href="/a-chapter-12-5/">Chapter 12.5</a></td><td class="tanggalseries">18/12/2026</td></tr>
      <tr data-ch="12"><td class="judulseries"><a href="/a-chapter-12/">Chapter 12</a></td><td class="tanggalseries">31/02/2026</td></tr>
    </table>''');
    expect(chapters.first.id, 'komiku:/a-chapter-12-5/');
    expect(chapters.first.number, 12.5);
    expect(chapters.first.date, DateTime(2026, 12, 18));
    expect(chapters.last.date, isNull);
  });
  test('detail mengambil tipe, status, sinopsis, dan genre sumber', () {
    final details = Komiku.parseDetails('''<p class="desc">Sinopsis asli.</p><table class="inftable">
      <tr><td>Tipe:</td><td>Manhwa</td></tr><tr><td>Status:</td><td>Ongoing</td></tr>
      <tr><td>Genre:</td><td><a href="/genre/action/">Action</a></td></tr></table>''');
    final data = details['data'] as Map<String, dynamic>;
    expect(data['description'], 'Sinopsis asli.');
    expect(data['format_label'], 'manhwa');
    expect(data['status_label'], 'Ongoing');
    expect((data['taxonomy'] as Map)['Genre'], [{'name': 'Action'}]);
  });
  test('cover detail memakai gambar seri dan menolak URL asing atau placeholder', () {
    expect(Komiku.parsePortraitCover('<section id="Informasi"><div class="ims"><img itemprop="image" src="https://thumbnail.komiku.to/cover.webp?w=500"></div></section>'),
      'https://thumbnail.komiku.to/cover.webp?w=500');
    expect(Komiku.parsePortraitCover('<section id="Informasi"><div class="ims"><img itemprop="image" src="https://example.com/a.jpg"></div></section>'), isNull);
    expect(Komiku.parsePortraitCover('<section id="Informasi"><div class="ims"><img itemprop="image" src="/asset/img/lazy.jpg"></div></section>'), isNull);
    expect(Komiku.parsePortraitCover(''), isNull);
  });
  test('reader mengurutkan halaman komik dan mengabaikan promosi serta host asing', () {
    final pages = Komiku.parsePages('''<div id="Baca_Komik">
      <img src="https://komiku.org/asset/img/opening.webp">
      <img id="2" data-src="https://img.mangaku.top/upload/2.webp">
      <img id="1" src="https://img.mangaku.top/upload/1.webp">
      <img id="3" src="https://example.com/3.webp">
    </div>''');
    expect(pages.map((uri) => uri.path), ['/upload/1.webp', '/upload/2.webp']);
  });
  test('Komiku tetap dikenali sebagai sumbernya sendiri', () {
    expect(comicSource('komiku:/manga/one-piece/'), 'Komiku');
    expect(comicSource('komikindo:/komik/a/'), 'KomikIndo');
    expect(comicSource('shinigami-id'), 'Shinigami');
    expect(comicImageHeaders(Uri.parse('https://img.mangaku.top/upload/1.webp'))['Referer'], 'https://komiku.org/');
  });
}
