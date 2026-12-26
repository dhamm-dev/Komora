import 'dart:io';
import 'package:html/parser.dart' as html;
import 'cache.dart';

const komikindoPrefix = 'komikindo:';
const komikindoHost = 'komikindo.lat';
const _komikindoHosts = {komikindoHost, 'komikindo.sh'};

class KomikIndoComic {
  const KomikIndoComic(this.id, this.title, this.cover);
  final String id, title, cover;
}

class KomikIndoChapter {
  const KomikIndoChapter(this.id, this.number, this.title, {this.releaseDate, this.releaseText});
  final String id, title;
  final num number;
  final DateTime? releaseDate;
  final String? releaseText;
}

class KomikIndo {
  KomikIndo({this.fetch});
  final Future<String> Function(Uri)? fetch;
  static Uri _url(String path) {
    final uri = Uri.https(komikindoHost, path);
    if (!uri.path.startsWith('/')) throw const FormatException('URL sumber tidak valid');
    return uri;
  }
  static Uri? _sourceLink(String value) {
    final raw = Uri.tryParse(value);
    if (raw == null || value.isEmpty) return null;
    final uri = Uri.https(komikindoHost, '/').resolveUri(raw);
    if (uri.scheme != 'https' || !_komikindoHosts.contains(uri.host) || uri.hasPort || uri.userInfo.isNotEmpty) return null;
    return uri;
  }
  static String _path(String id) {
    if (!id.startsWith(komikindoPrefix)) throw const FormatException('ID sumber tidak valid');
    final path = id.substring(komikindoPrefix.length);
    if (!path.startsWith('/') || path.startsWith('//') || path.contains('..')) throw const FormatException('ID sumber tidak valid');
    return path;
  }
  Future<String> _get(Uri url) async {
    if (fetch != null) return fetch!(url);
    final file = await KomoraCache.instance.get(url, ttl: const Duration(minutes: 15), headers: {HttpHeaders.userAgentHeader: 'Mozilla/5.0 Komora/1.0'});
    return file.readAsString();
  }
  Future<List<KomikIndoComic>> browse({String query = '', int page = 1, Set<String> genres = const {}}) async {
    final uri = query.isEmpty ? Uri.https(komikindoHost, page <= 1 ? '/daftar-manga/' : '/daftar-manga/page/$page/',
        genres.isEmpty ? null : {'genre[]': genres.first})
        : Uri.https(komikindoHost, page <= 1 ? '/' : '/page/$page/', {'s': query});
    try {
      final body = await _get(uri);
      final doc = html.parse(body);
      if (doc.querySelector('.animposx, article.k3-card.k3-archive, .k3-noresult, body.search-no-results') == null) {
        throw const FormatException('Format katalog KomikIndo tidak dikenali');
      }
      return parseCatalog(body);
    } on HttpException catch (error) {
      if (page > 1 && error.message == 'HTTP 404') return [];
      rethrow;
    }
  }
  static List<KomikIndoComic> parseCatalog(String body) {
    final doc = html.parse(body);
    final result = <KomikIndoComic>[];
    final seen = <String>{};
    for (final card in doc.querySelectorAll('.animposx, article.k3-card.k3-archive')) {
      final link = card.querySelector('.tt h3 a, .k3-copy h3 a');
      final uri = _sourceLink(link?.attributes['href'] ?? '');
      final title = link?.text.trim() ?? '';
      final img = card.querySelector('img');
      final cover = img?.attributes['data-src'] ?? img?.attributes['src'] ?? '';
      if (uri == null || !uri.path.startsWith('/komik/') || title.isEmpty || !seen.add(uri.path)) { continue; }
      result.add(KomikIndoComic('$komikindoPrefix${uri.path}', title, cover));
    }
    return result;
  }
  Future<Map<String, dynamic>> details(String id) async {
    return parseDetails(await _get(_url(_path(id))));
  }
  static Map<String, dynamic> parseDetails(String body) {
    final doc = html.parse(body);
    final root = doc.querySelector('#sinopsis [itemprop=description]');
    final paragraphs = root?.querySelectorAll('p') ?? [];
    String clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final description = paragraphs.isEmpty ? clean(root?.text ?? '') : paragraphs.map((p) => clean(p.text)).where((p) => p.isNotEmpty).join('\n\n');
    final genreSection = doc.querySelector('.ks-genres');
    final genreLinks = genreSection != null ? genreSection.querySelectorAll('a[href*="/genres/"]') : doc.querySelectorAll('a[href*="/genres/"]');
    final genres = genreLinks.map((e) => {'name': e.text.trim()}).where((e) => e['name']!.isNotEmpty).toList();
    final ratingNode = doc.querySelector('[itemprop="ratingValue"]') ?? doc.querySelector('.ks-kicker strong');
    final parsedRating = num.tryParse((ratingNode?.attributes['content'] ?? ratingNode?.text ?? '').trim());
    final rating = parsedRating != null && parsedRating > 0 && parsedRating <= 10 ? parsedRating : null;
    String? status;
    String? format;
    for (final label in doc.querySelectorAll('b')) {
      if (label.text.trim().toLowerCase() == 'status:') {
        final value = label.parent?.text.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase() ?? '';
        if (value.contains('berjalan') || value.contains('ongoing')) status = 'Ongoing';
        if (value.contains('tamat') || value.contains('complete') || value.contains('selesai')) status = 'Complete';
      }
      if (label.text.trim().toLowerCase().replaceAll(':', '') == 'jenis komik' || label.text.trim().toLowerCase().replaceAll(':', '') == 'type') {
        final value = clean(label.parent?.text ?? '').toLowerCase();
        for (final name in ['manhwa', 'manhua', 'manga']) {
          if (RegExp('\\b$name\\b').hasMatch(value)) { format = name; break; }
        }
      }
    }
    return {'data': {'description': description, 'status_label': status, 'format_label': format, 'user_rate': rating, 'taxonomy': {'Genre': genres}}};
  }
  Future<List<KomikIndoComic>> similar(String id) async => parseSimilar(await _get(_url(_path(id))));
  static List<KomikIndoComic> parseSimilar(String body) {
    final doc = html.parse(body);
    final results = <KomikIndoComic>[];
    for (final card in doc.querySelectorAll('#mirip .serieslist li')) {
      final link = card.querySelector('h3 a');
      final uri = _sourceLink(link?.attributes['href'] ?? '');
      final title = link?.text.trim() ?? '';
      final cover = card.querySelector('img')?.attributes['data-src'] ?? card.querySelector('img')?.attributes['src'] ?? '';
      if (uri != null && uri.path.startsWith('/komik/') && title.isNotEmpty) {
        results.add(KomikIndoComic('$komikindoPrefix${uri.path}', title, cover));
      }
    }
    return results;
  }
  Future<List<KomikIndoChapter>> chapters(String id) async {
    return parseChapters(await _get(_url(_path(id))));
  }
  static List<KomikIndoChapter> parseChapters(String body) {
    final doc = html.parse(body);
    final chapters = <KomikIndoChapter>[];
    final seen = <String>{};
    for (final link in doc.querySelectorAll('.lchx a')) {
      final uri = _sourceLink(link.attributes['href'] ?? '');
      final text = link.text.trim();
      final match = RegExp(r'chapter\s*(\d+(?:\.\d+)?)', caseSensitive: false).firstMatch(text);
      if (uri == null || match == null || !seen.add(uri.path)) continue;
      final dateContainer = link.parent?.parent?.querySelector('.dt');
      final dateElement = dateContainer?.querySelector('[datetime], time, [title]');
      final rawDate = dateElement?.attributes['datetime'] ?? dateElement?.attributes['title'] ?? '';
      final date = RegExp(r'^\d{4}-\d{2}-\d{2}(?:[T ].*)?$').hasMatch(rawDate) ? DateTime.tryParse(rawDate) : null;
      final releaseText = dateContainer?.text.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
      chapters.add(KomikIndoChapter('$komikindoPrefix${uri.path}', num.parse(match.group(1)!), '', releaseDate: date, releaseText: releaseText.isEmpty ? null : releaseText));
    }
    return chapters;
  }
  Future<List<Uri>> pages(String id) async {
    return parsePages(await _get(_url(_path(id))));
  }
  static List<Uri> parsePages(String body) {
    final doc = html.parse(body);
    return doc.querySelectorAll('#chimg-auh img').map((e) => Uri.tryParse(e.attributes['data-src'] ?? e.attributes['src'] ?? ''))
        .whereType<Uri>().where((uri) => uri.scheme == 'https' && uri.host.isNotEmpty).toList();
  }
}
