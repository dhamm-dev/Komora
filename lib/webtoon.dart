import 'dart:io';
import 'package:html/parser.dart' as html;
import 'cache.dart';

const webtoonPrefix = 'webtoon:';

class WebtoonComic {
  const WebtoonComic(this.id, this.title, this.cover, {this.genre = ''});
  final String id, title, cover, genre;
}

class WebtoonEpisode {
  const WebtoonEpisode(this.id, this.number, this.title, this.date);
  final String id, title;
  final int number;
  final String? date;
}

class Webtoon {
  Webtoon({this.fetch});
  final Future<String> Function(Uri)? fetch;
  static const _origin = 'https://www.webtoons.com';

  static Uri _validPage(String raw, {required bool episode}) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.scheme != 'https' || uri.host != 'www.webtoons.com' || uri.hasPort || uri.userInfo.isNotEmpty ||
        !uri.path.startsWith('/id/') || !uri.path.endsWith(episode ? '/viewer' : '/list') ||
        !RegExp(r'^\d+$').hasMatch(uri.queryParameters['title_no'] ?? '') ||
        (episode && !RegExp(r'^\d+$').hasMatch(uri.queryParameters['episode_no'] ?? ''))) {
      throw const FormatException('Alamat WEBTOON tidak valid');
    }
    return uri;
  }

  static Uri _id(String id, {required bool episode}) {
    if (!id.startsWith(webtoonPrefix)) throw const FormatException('Sumber tidak valid');
    return _validPage(id.substring(webtoonPrefix.length), episode: episode);
  }

  static bool _imageHost(Uri uri) => uri.scheme == 'https' && !uri.hasPort && uri.userInfo.isEmpty &&
      (uri.host == 'webtoon-phinf.pstatic.net' || uri.host == 'swebtoon-phinf.pstatic.net');

  Future<String> _get(Uri uri) async {
    if (fetch != null) return fetch!(uri);
    final file = await KomoraCache.instance.get(uri, ttl: const Duration(minutes: 15),
      headers: {HttpHeaders.userAgentHeader: 'Mozilla/5.0 Komora/1.0'});
    return file.readAsString();
  }

  Future<List<WebtoonComic>> browse({String query = '', int page = 1}) async {
    if (page < 1) return [];
    final term = query.trim();
    if (term.isEmpty) {
      const days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday', 'complete'];
      if (page > days.length) return [];
      return parseCatalog(await _get(Uri.https('www.webtoons.com', '/id/originals/${days[page - 1]}')));
    }
    final results = await Future.wait(['originals', 'canvas'].map((kind) async => parseCatalog(await _get(
      Uri.https('www.webtoons.com', '/id/search/$kind', {'keyword': term, if (page > 1) 'page': '$page'})))));
    final seen = <String>{};
    return [for (final list in results) for (final item in list) if (seen.add(item.id)) item];
  }

  static List<WebtoonComic> parseCatalog(String body) {
    final doc = html.parse(body);
    final result = <WebtoonComic>[];
    final seen = <String>{};
    for (final link in doc.querySelectorAll('a._card_item, a._originals_title_a')) {
      try {
        final uri = _validPage(Uri.parse(_origin).resolve(link.attributes['href'] ?? '').toString(), episode: false);
        final title = link.querySelector('.title')?.text.trim() ?? '';
        if (title.isEmpty || !seen.add(uri.queryParameters['title_no']!)) continue;
        final cover = Uri.tryParse(link.querySelector('img')?.attributes['src'] ?? '');
        result.add(WebtoonComic('$webtoonPrefix$uri', title, cover != null && _imageHost(cover) ? cover.toString() : '',
          genre: link.querySelector('.genre')?.text.trim() ?? ''));
      } on FormatException { /* Skip non-series links. */ }
    }
    return result;
  }

  Future<Map<String, dynamic>> details(String id) async => parseDetails(await _get(_id(id, episode: false)));
  static Map<String, dynamic> parseDetails(String body) {
    final doc = html.parse(body);
    final genre = doc.querySelector('.detail_header .genre')?.text.trim() ?? '';
    return {'data': {'description': doc.querySelector('p.summary')?.text.trim() ?? '',
      'taxonomy': {'Genre': [if (genre.isNotEmpty) {'name': genre}]}}};
  }

  static List<WebtoonEpisode> parseEpisodes(String body, {required String titleNo}) {
    final doc = html.parse(body);
    final result = <WebtoonEpisode>[];
    final seen = <int>{};
    for (final row in doc.querySelectorAll('#_listUl li[data-episode-no], #topEpisodeList li[data-episode-no]')) {
      final number = int.tryParse(row.attributes['data-episode-no'] ?? '');
      final link = row.querySelector('a[href]');
      if (number == null || number < 1 || link == null) continue;
      try {
        final uri = _validPage(Uri.parse(_origin).resolve(link.attributes['href']!).toString(), episode: true);
        if (uri.queryParameters['title_no'] != titleNo || int.tryParse(uri.queryParameters['episode_no'] ?? '') != number || !seen.add(number)) continue;
        final title = link.querySelector('.subj')?.text.trim() ?? '';
        final date = link.querySelector('.date')?.text.trim();
        result.add(WebtoonEpisode('$webtoonPrefix$uri', number, title, date));
      } on FormatException { /* Ignore unavailable and foreign links. */ }
    }
    result.sort((a, b) => b.number.compareTo(a.number));
    return result;
  }

  Future<List<WebtoonEpisode>> chapters(String id) async {
    final uri = _id(id, episode: false);
    final body = await _get(uri);
    final titleNo = uri.queryParameters['title_no']!;
    final recent = parseEpisodes(body, titleNo: titleNo);
    final first = html.parse(body).querySelector('#_btnEpisode')?.attributes['href'];
    if (first == null) return recent;
    try {
      final viewer = _validPage(Uri.parse(_origin).resolve(first).toString(), episode: true);
      if (viewer.queryParameters['title_no'] != titleNo) return recent;
      final all = parseEpisodes(await _get(viewer), titleNo: titleNo);
      if (all.isEmpty) return recent;
      final byNumber = {for (final e in all) e.number: e, for (final e in recent) e.number: e};
      return byNumber.values.toList()..sort((a, b) => b.number.compareTo(a.number));
    } catch (_) { return recent; }
  }

  Future<List<Uri>> pages(String id) async {
    final body = await _get(_id(id, episode: true));
    final images = parsePages(body);
    if (images.isEmpty) throw const FormatException('Episode tidak tersedia untuk dibaca.');
    return images;
  }

  static List<Uri> parsePages(String body) {
    final doc = html.parse(body);
    final result = <Uri>[];
    for (final image in doc.querySelectorAll('#_imageList img._images')) {
      final uri = Uri.tryParse(image.attributes['data-url'] ?? image.attributes['src'] ?? '');
      if (uri != null && _imageHost(uri)) result.add(uri);
    }
    return result;
  }
}
