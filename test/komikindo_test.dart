import 'package:flutter_test/flutter_test.dart';
import 'package:komora/komikindo.dart';
import 'dart:io';

void main() {
  test('domain baru dan lama mempertahankan ID komik serta chapter yang sama', () async {
    final catalog = KomikIndo.parseCatalog('''
      <article class="k3-card k3-archive"><div class="k3-copy"><h3><a href="https://komikindo.lat/komik/a/">A</a></h3></div></article>
      <article class="k3-card k3-archive"><div class="k3-copy"><h3><a href="https://komikindo.sh/komik/a/">Duplikat</a></h3></div></article>
      <article class="k3-card k3-archive"><div class="k3-copy"><h3><a href="https://komikindo.lat.evil.example/komik/b/">Palsu</a></h3></div></article>
      <article class="k3-card k3-archive"><div class="k3-copy"><h3><a href="https://komikindo.lat:8443/komik/c/">Port</a></h3></div></article>''');
    expect(catalog.map((item) => item.id), ['komikindo:/komik/a/']);
    final chapters = KomikIndo.parseChapters('''
      <span class="lchx"><a href="https://komikindo.lat/a-chapter-2/">Chapter 2</a></span>
      <span class="lchx"><a href="/a-chapter-1/">Chapter 1</a></span>
      <span class="lchx"><a href="http://komikindo.lat/a-chapter-0/">Chapter 0</a></span>''');
    expect(chapters.map((item) => item.id), ['komikindo:/a-chapter-2/', 'komikindo:/a-chapter-1/']);
    final requested = <Uri>[];
    final source = KomikIndo(fetch: (uri) async { requested.add(uri); return '<section id="sinopsis"></section>'; });
    await source.details('komikindo:/komik/a/');
    await source.chapters('komikindo:/komik/a/');
    await source.pages('komikindo:/a-chapter-2/');
    expect(requested.map((uri) => uri.host), everyElement('komikindo.lat'));
    expect(requested.map((uri) => uri.path), ['/komik/a/', '/komik/a/', '/a-chapter-2/']);
  });
  test('tanggal chapter hanya memakai tanggal pasti dari sumber', () {
    final chapters = KomikIndo.parseChapters('''<ul>
      <li><span class="lchx"><a href="https://komikindo.sh/a/">Chapter 2</a></span><span class="dt"><time datetime="2026-12-14T10:00:00Z">14 Des 2026</time></span></li>
      <li><span class="lchx"><a href="https://komikindo.sh/b/">Chapter 1</a></span><span class="dt"><a>5 tahun yang lalu</a></span></li>
    </ul>''');
    expect(chapters.first.releaseDate, DateTime.parse('2026-12-14T10:00:00Z'));
    expect(chapters.last.releaseDate, isNull);
    expect(chapters.last.releaseText, '5 tahun yang lalu');
  });
  test('waktu relatif dibaca dari chapter masing-masing', () {
    final chapters = KomikIndo.parseChapters('''<ul>
      <li><span class="lchx"><a href="https://komikindo.sh/a/">Chapter 2</a></span><span class="dt"><a> 2 jam yang lalu </a></span></li>
      <li><span class="lchx"><a href="https://komikindo.sh/b/">Chapter 1</a></span><span class="dt"><a>3 hari yang lalu</a></span></li>
      <li><span class="lchx"><a href="https://komikindo.sh/c/">Chapter 0</a></span></li>
    </ul>''');
    expect(chapters.map((chapter) => chapter.releaseText), ['2 jam yang lalu', '3 hari yang lalu', null]);
  });
  test('sinopsis rapi, status dan rating diambil dari sumber', () {
    final result = KomikIndo.parseDetails('<span><b>Status:</b> Berjalan</span><i itemprop="ratingValue">9.49</i><div id="sinopsis"><div itemprop="description"><p>  Cerita   pertama  </p><p> Paragraf    kedua </p></div></div>');
    final data = result['data'] as Map<String, dynamic>;
    expect(data['description'], 'Cerita pertama\n\nParagraf kedua');
    expect(data['status_label'], 'Ongoing'); expect(data['user_rate'], 9.49);
  });
  test('rekomendasi hanya berasal dari bagian Mirip KomikIndo', () {
    final result = KomikIndo.parseSimilar('<div id="mirip"><div class="serieslist"><ul><li><img src="https://komikindo.sh/a.jpg"><h3><a href="https://komikindo.sh/komik/a/">A</a></h3></li><li><h3><a href="https://example.com/komik/b/">B</a></h3></li></ul></div></div>');
    expect(result.map((e) => e.id), ['komikindo:/komik/a/']);
  });
  test('katalog hanya mengambil kartu KomikIndo dan mempertahankan sumber', () {
    final result = KomikIndo.parseCatalog('''<div class="animposx"><a><img src="https://komikindo.sh/c.jpg"></a><div class="tt"><h3><a href="https://komikindo.sh/komik/contoh/">Contoh</a></h3></div></div>
      <div class="animposx"><div class="tt"><h3><a href="https://example.com/komik/palsu/">Palsu</a></h3></div></div>''');
    expect(result.length, 1);
    expect(result.single.id, 'komikindo:/komik/contoh/');
    expect(result.single.title, 'Contoh');
  });
  test('katalog baru membaca kartu dan menolak tautan luar atau duplikat', () {
    final result = KomikIndo.parseCatalog('''
      <article class="k3-card k3-archive"><a class="k3-picture" href="/komik/a/"><img src="https://komikindo.sh/a.jpg"></a>
        <div class="k3-copy"><h3><a href="https://komikindo.sh/komik/a/">Judul A</a></h3></div></article>
      <article class="k3-card k3-archive"><div class="k3-copy"><h3><a href="/komik/a/">Duplikat</a></h3></div></article>
      <article class="k3-card k3-archive"><div class="k3-copy"><h3><a href="https://example.com/komik/b/">Luar</a></h3></div></article>''');
    expect(result, hasLength(1));
    expect(result.single.id, 'komikindo:/komik/a/');
    expect(result.single.title, 'Judul A');
    expect(result.single.cover, 'https://komikindo.sh/a.jpg');
  });
  test('hasil kosong berbeda dari format halaman yang berubah', () async {
    final empty = KomikIndo(fetch: (_) async => '<body class="search-no-results"><p class="k3-noresult">Tidak ada hasil</p></body>');
    expect(await empty.browse(query: 'tidak ada'), isEmpty);
    final changed = KomikIndo(fetch: (_) async => '<body><div class="unknown-result">Judul</div></body>');
    await expectLater(changed.browse(), throwsFormatException);
    final end = KomikIndo(fetch: (_) async => throw const HttpException('HTTP 404'));
    expect(await end.browse(page: 2), isEmpty);
    await expectLater(end.browse(), throwsA(isA<HttpException>()));
  });
  test('detail situs baru membaca rating dan sinopsis', () {
    final result = KomikIndo.parseDetails('''<nav><a href="/genres/action/">Action</a></nav>
      <div class="ks-genres"><a href="/genres/fantasy/">Fantasy</a></div>
      <div class="ks-kicker"><strong><svg></svg> 9.17</strong></div>
      <span><b>Status:</b> Berjalan</span><section id="sinopsis"><p itemprop="description">Cerita lengkap</p></section>''');
    final data = result['data'] as Map<String, dynamic>;
    expect(data['description'], 'Cerita lengkap');
    expect(data['status_label'], 'Ongoing');
    expect(data['user_rate'], 9.17);
    expect((data['taxonomy'] as Map)['Genre'], [{'name': 'Fantasy'}]);
  });
  test('chapter dan gambar hanya dari isi yang sesuai', () {
    final chapters = KomikIndo.parseChapters('''<span class="lchx"><a href="https://komikindo.sh/contoh-chapter-2/">Chapter <chapter>2</chapter></a></span>
      <span class="lchx"><a href="https://example.com/contoh-chapter-1/">Chapter 1</a></span>''');
    expect(chapters.single.id, 'komikindo:/contoh-chapter-2/');
    final pages = KomikIndo.parsePages('<div id="chimg-auh"><img src="https://images.example/page.webp"><img src="http://unsafe/page.webp"></div><img src="https://ads.example/ad.webp">');
    expect(pages.map((uri) => uri.toString()), ['https://images.example/page.webp']);
  });
}
