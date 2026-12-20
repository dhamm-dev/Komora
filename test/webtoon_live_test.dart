import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:komora/webtoon.dart';

class LiveHttpOverrides extends HttpOverrides {}

void main() {
  test('WEBTOON publik menyediakan katalog, episode, dan gambar', () async {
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
        final source = Webtoon(fetch: fetch);
        final results = await source.browse(query: 'wee');
        expect(results.any((comic) => comic.title == 'WEE!!!'), isTrue);
        expect(results.any((comic) => comic.id.contains('/canvas/')), isTrue);
        expect(await source.browse(query: 'wee', page: 2), isNotEmpty);
        const id = 'webtoon:https://www.webtoons.com/id/slice-of-life/wee/list?title_no=3085';
        final details = await source.details(id);
        expect((details['data'] as Map)['description'], isNotEmpty);
        final episodes = await source.chapters(id);
        expect(episodes.length, greaterThan(10));
        expect(episodes.last.title.toLowerCase(), contains('prolog'));
        final pages = await source.pages(episodes.last.id);
        expect(pages, isNotEmpty);
        final request = await client.getUrl(pages.first);
        request.headers.set(HttpHeaders.refererHeader, 'https://www.webtoons.com/');
        final response = await request.close().timeout(const Duration(seconds: 30));
        expect(response.statusCode, 200);
        expect(response.headers.contentType?.mimeType, startsWith('image/'));
        await response.drain<void>();
      } finally { client.close(force: true); }
    }, LiveHttpOverrides());
  }, skip: !const bool.fromEnvironment('WEBTOON_LIVE'));
}
