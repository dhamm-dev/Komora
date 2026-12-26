import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/komikindo.dart';

class LiveHttpOverrides extends HttpOverrides {}

void main() {
  test('KomikIndo memuat katalog, pencarian, detail, chapter, dan gambar', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      Future<String> fetch(Uri uri) async {
        final request = await client.getUrl(uri);
        request.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 Komora/1.0');
        final response = await request.close().timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
        return utf8.decoder.bind(response).join();
      }
      try {
        final source = KomikIndo(fetch: fetch);
        final first = await source.browse();
        final second = await source.browse(page: 2);
        expect(first, isNotEmpty);
        expect(second, isNotEmpty);
        expect(first.first.id, isNot(second.first.id));
        expect(await source.browse(genres: {'action'}), isNotEmpty);
        final search = await source.browse(query: 'one piece');
        expect(search.any((item) => item.title.toLowerCase() == 'one piece'), isTrue);
        expect(await source.browse(query: 'zzzzzzzznonsensefakeq123'), isEmpty);
        final comic = search.firstWhere((item) => item.title.toLowerCase() == 'one piece');
        final detail = await source.details(comic.id);
        expect((detail['data'] as Map)['description'], isNotEmpty);
        final chapters = await source.chapters(comic.id);
        expect(chapters, isNotEmpty);
        final pages = await source.pages(chapters.first.id);
        expect(pages, isNotEmpty);
        final request = await client.getUrl(pages.first);
        request.headers.set(HttpHeaders.refererHeader, 'https://komikindo.lat/');
        final response = await request.close().timeout(const Duration(seconds: 30));
        expect(response.statusCode, 200);
        expect(response.headers.contentType?.mimeType, startsWith('image/'));
        await response.drain<void>();
      } finally { client.close(force: true); }
    }, LiveHttpOverrides());
  }, skip: !const bool.fromEnvironment('KOMIKINDO_LIVE'));
}
