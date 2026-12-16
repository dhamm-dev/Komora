import 'package:flutter_test/flutter_test.dart';
import 'package:komora/komikindo.dart';

void main() {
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
