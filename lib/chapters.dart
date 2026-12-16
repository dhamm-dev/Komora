import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader.dart';

final readingChanges = ValueNotifier<int>(0);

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
    return _pending = _pending.then((_) => _save(record));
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
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.getUrl(
        Uri.https('api.shinigami.io', path, params),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != 200) {
        throw const HttpException('Sumber tidak tersedia');
      }
      return jsonDecode(await utf8.decoder.bind(response).join())
          as Map<String, dynamic>;
    } finally {
      client.close(force: true);
    }
  }

  Future<List<ChapterData>> list(String id) async {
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
  @override
  void initState() {
    super.initState();
    chapters = api.list(widget.id);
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
    appBar: AppBar(title: Text(widget.title)),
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
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (widget.description.isNotEmpty) Text(widget.description),
            const SizedBox(height: 18),
            Text(
              'Daftar chapter',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (items.isEmpty) const Text('Belum ada chapter.'),
            for (final chapter in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(chapter.label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => open(chapter),
              ),
          ],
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
  @override
  void initState() {
    super.initState();
    page = widget.record.page;
    pages = ChapterApi().pages(widget.record.chapterId);
  }

  void save({bool finish = false}) {
    final r = widget.record;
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
          appBar: AppBar(title: Text(widget.record.chapterLabel)),
          body: const Center(child: CircularProgressIndicator()),
        );
      }
      if (snapshot.hasError) {
        return Scaffold(
          appBar: AppBar(title: Text(widget.record.chapterLabel)),
          body: Center(
            child: TextButton(
              onPressed: () => setState(
                () => pages = ChapterApi().pages(widget.record.chapterId),
              ),
              child: const Text('Gagal memuat chapter. Coba lagi'),
            ),
          ),
        );
      }
      return ComicReader(
        title: widget.record.chapterLabel,
        pages: snapshot.data ?? [],
        initialPage: page,
        onPageChanged: (value) {
          page = value;
          save();
        },
        onFinish: () {
          save(finish: true);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Chapter ditandai selesai.')),
          );
        },
      );
    },
  );
}
