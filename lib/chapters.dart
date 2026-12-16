import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader.dart';
import 'komikindo.dart';
import 'cache.dart';

final readingChanges = ValueNotifier<int>(0);
final favoriteChanges = ValueNotifier<int>(0);

class FavoriteComic {
  const FavoriteComic({
    required this.id,
    required this.title,
    required this.cover,
    required this.description,
  });
  final String id, title, cover, description;
  Map<String, String> toJson() => {
    'id': id,
    'title': title,
    'cover': cover,
    'description': description,
  };
  factory FavoriteComic.fromJson(Map<String, dynamic> value) => FavoriteComic(
    id: value['id'] as String,
    title: value['title'] as String,
    cover: value['cover'] as String? ?? '',
    description: value['description'] as String? ?? '',
  );
}

class FavoriteStore {
  static const key = 'favorites_v1';
  static Future<List<FavoriteComic>> all() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      return (jsonDecode(prefs.getString(key) ?? '[]') as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(FavoriteComic.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> set(FavoriteComic comic, bool favorite) async {
    final list = await all();
    list.removeWhere((item) => item.id == comic.id);
    if (favorite) list.insert(0, comic);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    favoriteChanges.value++;
  }
}

class FavoritesPage extends StatelessWidget {
  const FavoritesPage({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: favoriteChanges,
    builder: (context, _, _) => FutureBuilder<List<FavoriteComic>>(
      future: FavoriteStore.all(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final items = snapshot.data!;
        return ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Pustaka',
              style: Theme.of(context).textTheme.headlineMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text('Komik favoritmu tersimpan di perangkat ini.'),
            const SizedBox(height: 20),
            if (items.isEmpty)
              const Text(
                'Belum ada komik favorit. Simpan komik dari halaman detail.',
              ),
            for (final item in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(
                  width: 48,
                  height: 68,
                  child: ComicCover(url: item.cover),
                ),
                title: Text(item.title),
                subtitle: Text(item.id.startsWith(komikindoPrefix) ? 'KomikIndo' : 'Shinigami'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => ChapterListPage(
                      id: item.id,
                      title: item.title,
                      cover: item.cover,
                      description: item.description,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class ComicCover extends StatelessWidget {
  const ComicCover({super.key, required this.url});
  final String url;
  @override
  Widget build(BuildContext context) => url.startsWith('https://')
      ? CachedComicImage(url: url)
      : const ColoredBox(color: Color(0xff513a30));
}

int readingPercentage(Set<String> finished, Set<String> available) =>
    available.isEmpty
    ? 0
    : (finished.intersection(available).length * 100 / available.length)
          .round();

class ChapterData {
  const ChapterData(this.id, this.number, this.title);
  final String id, title;
  final num number;
  factory ChapterData.fromJson(Map<String, dynamic> value) => ChapterData(
    value['chapter_id'] as String,
    value['chapter_number'] as num,
    value['chapter_title'] as String? ?? '',
  );
  String get label => 'Chapter $number${title.isEmpty ? '' : ' · $title'}';
}

class ReadingRecord {
  ReadingRecord({
    required this.id,
    required this.title,
    required this.cover,
    required this.chapterId,
    required this.chapterLabel,
    required this.page,
    required this.finished,
  });
  final String id, title, cover, chapterId, chapterLabel;
  final int page;
  final Set<String> finished;
  factory ReadingRecord.fromJson(Map<String, dynamic> m) => ReadingRecord(
    id: m['id'] as String,
    title: m['title'] as String,
    cover: m['cover'] as String,
    chapterId: m['chapterId'] as String,
    chapterLabel: m['chapterLabel'] as String,
    page: m['page'] as int? ?? 0,
    finished: (m['finished'] as List<dynamic>? ?? [])
        .whereType<String>()
        .toSet(),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'cover': cover,
    'chapterId': chapterId,
    'chapterLabel': chapterLabel,
    'page': page,
    'finished': finished.toList(),
  };
}

class ReadingStore {
  static const key = 'reading_history_v1';
  static Future<void> _pending = Future.value();
  static Future<List<ReadingRecord>> all() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      return (jsonDecode(prefs.getString(key) ?? '[]') as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(ReadingRecord.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(ReadingRecord record) {
    final operation = _pending.then((_) => _save(record));
    _pending = operation.catchError((_) {});
    return operation;
  }

  static Future<void> restore(List<ReadingRecord> imported, {required bool replace}) {
    final operation = _pending.then((_) async {
      final current = replace ? <ReadingRecord>[] : await all();
      final importedIds = imported.map((r) => r.id).toSet();
      final merged = [...imported, ...current.where((r) => !importedIds.contains(r.id))];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(merged.map((r) => r.toJson()).toList()));
      readingChanges.value++;
    });
    _pending = operation.catchError((_) {});
    return operation;
  }

  static Future<void> _save(ReadingRecord record) async {
    final records = await all();
    records.removeWhere((r) => r.id == record.id);
    records.insert(0, record);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode(records.map((r) => r.toJson()).toList()),
    );
    readingChanges.value++;
  }
}

class ChapterApi {
  Future<Map<String, dynamic>> request(
    String path, [
    Map<String, String>? params,
  ]) async {
    final uri = Uri.https('api.shinigami.io', path, params);
    final file = await KomoraCache.instance.get(uri, ttl: const Duration(minutes: 15));
    try { return jsonDecode(await file.readAsString()) as Map<String, dynamic>; }
    catch (_) { await KomoraCache.instance.remove(uri); rethrow; }
  }

  Future<List<ChapterData>> list(String id) async {
    if (id.startsWith(komikindoPrefix)) {
      return (await KomikIndo().chapters(id)).map((e) => ChapterData(e.id, e.number, e.title)).toList();
    }
    final results = <ChapterData>[];
    String? cursor;
    do {
      final json = await request('/v1/chapter/$id/list', {
        'limit': '200',
        'sort_by': 'chapter_number',
        'sort_order': 'desc',
        'cursor': ?cursor,
      });
      results.addAll(
        (json['data'] as List<dynamic>).whereType<Map<String, dynamic>>().map(
          ChapterData.fromJson,
        ),
      );
      final meta = json['meta'] as Map<String, dynamic>? ?? {};
      final next = meta['next_cursor'] as String?;
      if (meta['has_next'] != true || next == null || next == cursor) break;
      cursor = next;
    } while (results.length < 10000);
    return results;
  }

  Future<List<Uri>> pages(String id) async {
    if (id.startsWith(komikindoPrefix)) return KomikIndo().pages(id);
    final json = await request('/v1/chapter/detail/$id');
    final data = json['data'] as Map<String, dynamic>;
    final base = Uri.parse(data['base_url'] as String);
    if (base.scheme != 'https' || base.host != 'cdn.shinigami.gg') {
      throw const FormatException('Alamat gambar tidak dikenal');
    }
    final chapter = data['chapter'] as Map<String, dynamic>;
    final path = chapter['path'] as String;
    if (!path.startsWith('/chapter/') || path.contains('..')) {
      throw const FormatException('Alamat chapter tidak valid');
    }
    return (chapter['data'] as List<dynamic>)
        .whereType<String>()
        .map((name) => base.resolve('$path${Uri.encodeComponent(name)}'))
        .toList();
  }
}

class ChapterListPage extends StatefulWidget {
  const ChapterListPage({
    super.key,
    required this.id,
    required this.title,
    required this.cover,
    required this.description,
  });
  final String id, title, cover, description;
  @override
  State<ChapterListPage> createState() => _ChapterListPageState();
}

class _ChapterListPageState extends State<ChapterListPage> {
  final api = ChapterApi();
  late Future<List<ChapterData>> chapters;
  late Future<Map<String, dynamic>> details;
  bool favorite = false;
  bool favoriteBusy = true;
  @override
  void initState() {
    super.initState();
    chapters = api.list(widget.id);
    details = (widget.id.startsWith(komikindoPrefix)
        ? KomikIndo().details(widget.id)
        : api.request('/v1/manga/detail/${widget.id}'))
        .catchError((_) => <String, dynamic>{});
    FavoriteStore.all().then((items) {
      if (mounted) {
        setState(() {
          favorite = items.any((item) => item.id == widget.id);
          favoriteBusy = false;
        });
      }
    });
  }

  Future<void> toggleFavorite() async {
    if (favoriteBusy) return;
    setState(() => favoriteBusy = true);
    final next = !favorite;
    try {
      await FavoriteStore.set(
        FavoriteComic(
          id: widget.id,
          title: widget.title,
          cover: widget.cover,
          description: widget.description,
        ),
        next,
      );
      if (mounted) setState(() => favorite = next);
    } finally {
      if (mounted) setState(() => favoriteBusy = false);
    }
  }

  Future<void> open(ChapterData chapter) async {
    final saved = await ReadingStore.all();
    final matches = saved.where((r) => r.id == widget.id);
    final previous = matches.isEmpty ? null : matches.first;
    final record = ReadingRecord(
      id: widget.id,
      title: widget.title,
      cover: widget.cover,
      chapterId: chapter.id,
      chapterLabel: chapter.label,
      page: previous?.chapterId == chapter.id ? previous!.page : 0,
      finished: previous?.finished ?? <String>{},
    );
    await ReadingStore.save(record);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ChapterReaderPage(record: record),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail komik')),
    body: FutureBuilder<List<ChapterData>>(
      future: chapters,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Daftar chapter tidak dapat dimuat.'),
                TextButton(
                  onPressed: () =>
                      setState(() => chapters = api.list(widget.id)),
                  child: const Text('Coba lagi'),
                ),
              ],
            ),
          );
        }
        final items = snapshot.data ?? [];
        return ValueListenableBuilder<int>(
          valueListenable: readingChanges,
          builder: (context, _, _) => FutureBuilder<List<ReadingRecord>>(
            future: ReadingStore.all(),
            builder: (context, reading) {
              final records = (reading.data ?? []).where(
                (r) => r.id == widget.id,
              );
              final record = records.isEmpty ? null : records.first;
              final ids = items.map((c) => c.id).toSet();
              final progress = record == null
                  ? 0
                  : readingPercentage(record.finished, ids);
              ChapterData? resume;
              if (record != null) {
                for (final chapter in items) {
                  if (chapter.id == record.chapterId) {
                    resume = chapter;
                    break;
                  }
                }
              }
              final start = resume ?? (items.isNotEmpty ? items.last : null);
              final colors = Theme.of(context).colorScheme;
              return Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            vertical: 24,
                            horizontal: 16,
                          ),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: SizedBox(
                                  width: 150,
                                  height: 210,
                                  child: ComicCover(url: widget.cover),
                                ),
                              ),
                              const SizedBox(height: 18),
                              Text(
                                widget.title,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                '${widget.id.startsWith(komikindoPrefix) ? 'KomikIndo' : 'Shinigami'}  ·  ${items.length} chapter',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                              FutureBuilder<Map<String, dynamic>>(
                                future: details,
                                builder: (context, data) {
                                  final json =
                                      data.data?['data']
                                          as Map<String, dynamic>?;
                                  final rating = json?['user_rate'];
                                  return rating is num
                                      ? Padding(
                                          padding: const EdgeInsets.only(
                                            top: 8,
                                          ),
                                          child: Text(
                                            'Rating sumber: $rating / 10',
                                          ),
                                        )
                                      : const SizedBox.shrink();
                                },
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: favoriteBusy ? null : toggleFavorite,
                                icon: Icon(
                                  favorite
                                      ? Icons.bookmark
                                      : Icons.bookmark_border,
                                ),
                                label: Text(
                                  favorite
                                      ? 'Tersimpan di favorit'
                                      : 'Simpan ke favorit',
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: colors.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Progres membaca',
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                          ),
                                    ),
                                  ),
                                  Text('$progress%'),
                                ],
                              ),
                              const SizedBox(height: 8),
                              LinearProgressIndicator(value: progress / 100),
                              const SizedBox(height: 8),
                              Text(
                                record?.chapterLabel ?? 'Belum mulai membaca',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 20),
                        Text(
                          'Informasi & sinopsis',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        FutureBuilder<Map<String, dynamic>>(
                          future: details,
                          builder: (context, data) {
                            final json =
                                data.data?['data'] as Map<String, dynamic>?;
                            final taxonomy =
                                json?['taxonomy'] as Map<String, dynamic>?;
                            final genres =
                                (taxonomy?['Genre'] as List<dynamic>? ?? [])
                                    .whereType<Map<String, dynamic>>()
                                    .map((e) => e['name'])
                                    .whereType<String>()
                                    .toList();
                            if (genres.isEmpty) return const SizedBox.shrink();
                            return Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  for (final genre in genres)
                                    Chip(label: Text(genre)),
                                ],
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        FutureBuilder<Map<String, dynamic>>(future: details, builder: (context, data) {
                          final info = data.data?['data'] as Map<String, dynamic>?;
                          final description = widget.description.isNotEmpty ? widget.description : (info?['description'] as String? ?? '');
                          return Text(description.isEmpty ? 'Sinopsis belum tersedia.' : description);
                        }),
                        const SizedBox(height: 28),
                        Text(
                          'Daftar chapter',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        if (items.isEmpty) const Text('Belum ada chapter.'),
                        for (final chapter in items)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(chapter.label),
                            subtitle:
                                record?.finished.contains(chapter.id) == true
                                ? const Text('Selesai dibaca')
                                : null,
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => open(chapter),
                          ),
                      ],
                    ),
                  ),
                  if (start != null)
                    SafeArea(
                      top: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => open(start),
                            icon: const Icon(Icons.menu_book),
                            label: Text(
                              resume == null
                                  ? 'Mulai membaca · ${start.label}'
                                  : 'Lanjutkan · ${start.label}',
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    ),
  );
}

class ChapterReaderPage extends StatefulWidget {
  const ChapterReaderPage({super.key, required this.record});
  final ReadingRecord record;
  @override
  State<ChapterReaderPage> createState() => _ChapterReaderPageState();
}

class _ChapterReaderPageState extends State<ChapterReaderPage> {
  late Future<List<Uri>> pages;
  late int page;
  late ReadingRecord record;
  List<ChapterData> chapterList = [];
  @override
  void initState() {
    super.initState();
    record = widget.record;
    page = record.page;
    pages = ChapterApi().pages(record.chapterId);
    ChapterApi()
        .list(record.id)
        .then((items) {
          if (mounted) setState(() => chapterList = items);
        })
        .catchError((_) {});
  }

  Future<void> goToChapter(ChapterData chapter) async {
    final next = ReadingRecord(
      id: record.id,
      title: record.title,
      cover: record.cover,
      chapterId: chapter.id,
      chapterLabel: chapter.label,
      page: 0,
      finished: {...record.finished},
    );
    await ReadingStore.save(next);
    if (!mounted) return;
    setState(() {
      record = next;
      page = 0;
      pages = ChapterApi().pages(next.chapterId);
    });
  }

  void save({bool finish = false}) {
    final r = record;
    if (finish) r.finished.add(r.chapterId);
    final done = {...r.finished};
    ReadingStore.save(
      ReadingRecord(
        id: r.id,
        title: r.title,
        cover: r.cover,
        chapterId: r.chapterId,
        chapterLabel: r.chapterLabel,
        page: page,
        finished: done,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Uri>>(
    future: pages,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return Scaffold(
          appBar: AppBar(title: Text(record.chapterLabel)),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      if (snapshot.hasError) {
        return Scaffold(
          appBar: AppBar(title: Text(record.chapterLabel)),
          body: Center(
            child: TextButton(
              onPressed: () =>
                  setState(() => pages = ChapterApi().pages(record.chapterId)),
              child: const Text('Gagal memuat chapter. Coba lagi'),
            ),
          ),
        );
      }
      final chapterIndex = chapterList.indexWhere(
        (chapter) => chapter.id == record.chapterId,
      );
      return ComicReader(
        key: ValueKey(record.chapterId),
        title: record.chapterLabel,
        pages: snapshot.data ?? [],
        initialPage: page,
        onPageChanged: (value) {
          page = value;
          save();
        },
        onFinish: () {
          save(finish: true);
        },
        onPreviousChapter:
            chapterIndex >= 0 && chapterIndex + 1 < chapterList.length
            ? () => goToChapter(chapterList[chapterIndex + 1])
            : null,
        onNextChapter: chapterIndex > 0
            ? () => goToChapter(chapterList[chapterIndex - 1])
            : null,
      );
    },
  );
}
