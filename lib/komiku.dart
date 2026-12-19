import 'dart:io';
import 'package:html/parser.dart' as html;
import 'cache.dart';

const komikuPrefix = 'komiku:';

class KomikuComic {
  const KomikuComic(this.id, this.title, this.cover);
  final String id, title, cover;
}

class KomikuChapter {
  const KomikuChapter(this.id, this.number, this.title, this.date);
  final String id, title;
  final num number;
  final DateTime? date;
}

class Komiku {
  Komiku({this.fetch});
  final Future<String> Function(Uri)? fetch;
  static Uri _uri(String id, {required bool comic}) {
    if (!id.startsWith(komikuPrefix)) throw const FormatException('Sumber tidak valid');
    final path = id.substring(komikuPrefix.length);
    final uri = Uri.https('komiku.org', path);
    if (!path.startsWith('/') || path.startsWith('//') || path.contains('..') ||
        (comic && !uri.path.startsWith('/manga/'))) {
      throw const FormatException('Alamat tidak valid');
    }
    return uri;
  }

  Future<String> _get(Uri uri) async {
    if (fetch != null) return fetch!(uri);
    final file = await KomoraCache.instance.get(uri, ttl: const Duration(minutes: 15),
      headers: {HttpHeaders.userAgentHeader: 'Mozilla/5.0 Komora/1.0'});
    return file.readAsString();
  }

  Future<List<KomikuComic>> browse({String query = '', int page = 1, Set<String> genres = const {}}) async {
    if (query.trim().isNotEmpty && page > 1) return [];
    final uri = query.trim().isEmpty
      ? Uri.https('api.komiku.org', page <= 1 ? '/manga/' : '/manga/page/$page/', {
          'orderby': 'modified', if (genres.isNotEmpty) 'genre': genres.first,
        })
      : Uri.https('api.komiku.org', '/', {'s': query.trim(), 'post_type': 'manga'});
    return parseCatalog(await _get(uri));
  }

  static List<KomikuComic> parseCatalog(String body) {
    final document = html.parse(body);
    final result = <KomikuComic>[];
    final seen = <String>{};
    for (final card in document.querySelectorAll('article.ls2, div.bge')) {
      final link = card.querySelector('h3 a[href], a[href] h3');
      final anchor = link?.localName == 'a' ? link : link?.parent;
      final uri = Uri.tryParse(anchor?.attributes['href'] ?? '');
      final absolute = uri == null ? null : Uri.https('komiku.org', '/').resolveUri(uri);
      final title = link?.text.trim() ?? '';
      if (absolute == null || absolute.scheme != 'https' || absolute.host != 'komiku.org' ||
          !absolute.path.startsWith('/manga/') || title.isEmpty || !seen.add(absolute.path)) {
        continue;
      }
      final image = card.querySelector('img');
      final rawCover = image?.attributes['data-src'] ?? image?.attributes['src'] ?? '';
      final imageUri = Uri.tryParse(rawCover);
      final resolved = imageUri == null ? null : Uri.https('komiku.org', '/').resolveUri(imageUri);
      final cover = resolved != null && resolved.scheme == 'https' && !resolved.hasPort && resolved.userInfo.isEmpty &&
          (resolved.host == 'komiku.org' || resolved.host.endsWith('.komiku.to') || resolved.host.endsWith('.komiku.org'))
          ? resolved.toString() : '';
      result.add(KomikuComic('$komikuPrefix${absolute.path}', title, cover));
    }
    return result;
  }

  Future<List<KomikuChapter>> chapters(String id) async => parseChapters(await _get(_uri(id, comic: true)));

  Future<Map<String, dynamic>> details(String id) async => parseDetails(await _get(_uri(id, comic: true)));
  static String? parsePortraitCover(String body) {
    final doc = html.parse(body);
    final image = doc.querySelector('#Informasi .ims img[itemprop="image"]');
    final raw = image?.attributes['data-src'] ?? image?.attributes['src'];
    if (raw == null || raw.trim().isEmpty) return null;
    final candidate = Uri.tryParse(raw);
    if (candidate == null) return null;
    final uri = Uri.https('komiku.org', '/').resolveUri(candidate);
    if (uri.scheme != 'https' || uri.hasPort || uri.userInfo.isNotEmpty ||
        !(uri.host == 'komiku.org' || uri.host.endsWith('.komiku.to') || uri.host.endsWith('.komiku.org')) ||
        uri.path.contains('/asset/img/')) { return null; }
    return uri.toString();
  }
  static Map<String, dynamic> parseDetails(String body) {
    final doc = html.parse(body);
    String? field(String label) {
      for (final row in doc.querySelectorAll('table.inftable tr')) {
        final cells = row.querySelectorAll('td');
        if (cells.length > 1 && cells.first.text.trim().toLowerCase().replaceAll(':', '') == label) return cells[1].text.trim();
      }
      return null;
    }
    final genres = doc.querySelectorAll('table.inftable a[href*="/genre/"]').map((e) => {'name': e.text.trim()}).where((e) => e['name']!.isNotEmpty).toList();
    final type = field('tipe')?.toLowerCase();
    final status = field('status')?.toLowerCase() ?? '';
    return {'data': {
      'cover_url': parsePortraitCover(body),
      'description': doc.querySelector('p.desc')?.text.trim() ?? doc.querySelector('meta[name="description"]')?.attributes['content'] ?? '',
      'format_label': ['manga', 'manhwa', 'manhua'].contains(type) ? type : null,
      'status_label': status.contains('ongoing') ? 'Ongoing' : status.contains('tamat') || status.contains('completed') ? 'Complete' : null,
      'taxonomy': {'Genre': genres},
    }};
  }

  Future<List<Uri>> pages(String id) async {
    final result = parsePages(await _get(_uri(id, comic: false)));
    if (result.isEmpty) throw const FormatException('Halaman Komiku tidak tersedia');
    return result;
  }
  static List<Uri> parsePages(String body) {
    final doc = html.parse(body);
    final items = <(int, Uri)>[];
    for (final image in doc.querySelectorAll('#Baca_Komik img[id]')) {
      final order = int.tryParse(image.attributes['id'] ?? '');
      final uri = Uri.tryParse(image.attributes['data-src'] ?? image.attributes['src'] ?? '');
      if (order != null && uri != null && uri.scheme == 'https' && !uri.hasPort && uri.userInfo.isEmpty &&
          (uri.host == 'img.mangaku.top' || uri.host == 'img.komiku.org' || uri.host.endsWith('.komiku.to'))) {
        items.add((order, uri));
      }
    }
    items.sort((a, b) => a.$1.compareTo(b.$1));
    return items.map((item) => item.$2).toSet().toList();
  }

  static List<KomikuChapter> parseChapters(String body) {
    final document = html.parse(body);
    final results = <KomikuChapter>[];
    final seen = <String>{};
    for (final row in document.querySelectorAll('#Daftar_Chapter tr')) {
      final link = row.querySelector('td.judulseries a[href]');
      final uri = Uri.tryParse(link?.attributes['href'] ?? '');
      final absolute = uri == null ? null : Uri.https('komiku.org', '/').resolveUri(uri);
      final title = link?.text.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
      final number = num.tryParse(row.attributes['data-ch'] ?? '') ??
        num.tryParse(RegExp(r'chapter\s*(\d+(?:\.\d+)?)', caseSensitive: false).firstMatch(title)?.group(1) ?? '');
      if (absolute == null || absolute.scheme != 'https' || absolute.host != 'komiku.org' ||
          !absolute.path.toLowerCase().contains('-chapter-') || number == null || !seen.add(absolute.path)) {
        continue;
      }
      final dateText = row.querySelector('.tanggalseries')?.text.trim() ?? '';
      final dateParts = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(dateText);
      DateTime? date;
      if (dateParts != null) {
        final day = int.parse(dateParts[1]!); final month = int.parse(dateParts[2]!); final year = int.parse(dateParts[3]!);
        final parsed = DateTime(year, month, day);
        if (parsed.year == year && parsed.month == month && parsed.day == day) date = parsed;
      }
      results.add(KomikuChapter('$komikuPrefix${absolute.path}', number, title, date));
    }
    results.sort((a, b) => b.number.compareTo(a.number));
    return results;
  }
}
