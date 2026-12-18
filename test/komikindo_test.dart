import 'package:flutter_test/flutter_test.dart';
import 'package:komora/komikindo.dart';

void main() {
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
  test('chapter dan gambar hanya dari isi yang sesuai', () {
    final chapters = KomikIndo.parseChapters('''<span class="lchx"><a href="https://komikindo.sh/contoh-chapter-2/">Chapter <chapter>2</chapter></a></span>
      <span class="lchx"><a href="https://example.com/contoh-chapter-1/">Chapter 1</a></span>''');
    expect(chapters.single.id, 'komikindo:/contoh-chapter-2/');
    final pages = KomikIndo.parsePages('<div id="chimg-auh"><img src="https://images.example/page.webp"><img src="http://unsafe/page.webp"></div><img src="https://ads.example/ad.webp">');
    expect(pages.map((uri) => uri.toString()), ['https://images.example/page.webp']);
  });
}
