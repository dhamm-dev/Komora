import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:komora/komiku.dart';

void main() {
  test('Komiku publik: cari, detail, chapter dan halaman', () async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    final requested = <String>[];
    Future<String> fetch(Uri uri) async {
      requested.add(uri.host);
      final request = await client.getUrl(uri);
      request.headers.set(HttpHeaders.userAgentHeader, 'Mozilla/5.0 Komora/1.0');
      final response = await request.close().timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode}');
      return utf8.decoder.bind(response).join();
    }
    try {
      final source = Komiku(fetch: fetch);
      final firstPage = await source.browse();
      final secondPage = await source.browse(page: 2);
      expect(firstPage, isNotEmpty);
      expect(secondPage, isNotEmpty);
      expect(secondPage.any((item) => !firstPage.any((first) => first.id == item.id)), isTrue);
      final results = await source.browse(query: 'one piece');
      final matches = results.where((item) => item.id == 'komiku:/manga/komik-one-piece-indo/');
      expect(matches, isNotEmpty);
      final comic = matches.first;
      expect(comic.cover, isNotEmpty);
      final details = (await source.details(comic.id))['data'] as Map<String, dynamic>;
      expect(details['format_label'], 'manga');
      expect((details['description'] as String).length, greaterThan(40));
      final chapters = await source.chapters(comic.id);
      expect(chapters, isNotEmpty);
      final pages = await source.pages(chapters.first.id);
      expect(pages, isNotEmpty);
      final imageRequest = await client.getUrl(pages.first);
      imageRequest.headers.set(HttpHeaders.refererHeader, 'https://komiku.org/');
      final imageResponse = await imageRequest.close().timeout(const Duration(seconds: 30));
      expect(imageResponse.statusCode, 200);
      expect(imageResponse.headers.contentType?.mimeType.startsWith('image/'), isTrue);
      await imageResponse.drain<void>();
      expect(requested, ['api.komiku.org', 'api.komiku.org', 'api.komiku.org', 'komiku.org', 'komiku.org', 'komiku.org']);
    } finally {
      client.close(force: true);
      HttpOverrides.global = previous;
    }
  }, skip: !const bool.fromEnvironment('KOMIKU_LIVE_TEST'));
}
