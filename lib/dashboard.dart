import 'dart:async';
import 'dart:convert';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'chapters.dart';

class Manga {
  const Manga({
    required this.id,
    required this.title,
    required this.cover,
    required this.banner,
    required this.description,
    this.chapter,
  });
  final String id, title, cover, banner, description;
  final num? chapter;
  factory Manga.fromJson(Map<String, dynamic> json) => Manga(
    id: json['manga_id'] as String? ?? '',
    title: json['title'] as String? ?? 'Tanpa judul',
    cover: (json['cover_portrait_url'] as String?)?.isNotEmpty == true
        ? json['cover_portrait_url'] as String
        : json['cover_image_url'] as String? ?? '',
    banner: json['cover_image_url'] as String? ?? '',
    description: json['description'] as String? ?? '',
    chapter: json['latest_chapter_number'] as num?,
  );
}

class ShinigamiCatalog {
  Future<List<Manga>> get(String path, Map<String, String> params) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      final request = await client.getUrl(
        Uri.https('api.shinigami.io', path, params),
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != 200) {
        throw const HttpException('Sumber tidak tersedia');
      }
      final json = jsonDecode(
        await utf8.decoder.bind(response).join(),
      ) as Map<String, dynamic>;
      return (json['data'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(Manga.fromJson)
          .where((e) => e.id.isNotEmpty)
          .toList();
    } finally {
      client.close(force: true);
    }
  }

  Future<List<Manga>> trending(String period) =>
      get('/v1/manga/top', {'filter': period, 'limit': '10'});
  Future<List<Manga>> latest() => get('/v1/manga/list', {
    'type': 'project',
    'is_update': 'true',
    'sort': 'latest',
    'sort_order': 'desc',
    'offset': '0',
    'limit': '20',
  });
  Future<List<Manga>> search(String query) =>
      get('/v1/manga/list', {'q': query, 'page_size': '20'});
}

class KomoraDashboard extends StatefulWidget {
  const KomoraDashboard({super.key, required this.onSearch});
  final VoidCallback onSearch;
  @override
  State<KomoraDashboard> createState() => _KomoraDashboardState();
}

class _KomoraDashboardState extends State<KomoraDashboard> {
  final catalog = ShinigamiCatalog();
  late Future<List<Manga>> popular, latest;
  String period = 'daily';
  final pageController = PageController();
  Timer? timer;
  int active = 0;
  bool autoPlay = true;
  List<Manga> slides = [];
  @override
  void initState() {
    super.initState();
    reload();
    timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !autoPlay ||
          MediaQuery.disableAnimationsOf(context) ||
          slides.length < 2 ||
          !pageController.hasClients) {
        return;
      }
      pageController.animateToPage(
        (active + 1) % slides.length,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOut,
      );
    });
  }

  void reload() {
    popular = catalog.trending(period);
    latest = catalog.latest();
    unawaited(
      popular.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    );
    unawaited(latest.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
  }

  @override
  void dispose() {
    timer?.cancel();
    pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        Text(
          'KOMORA',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w900, letterSpacing: 1),
        ),
        const SizedBox(height: 18),
        FutureBuilder<List<Manga>>(
          future: popular,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 210,
                child: Center(child: CircularProgressIndicator()),
              );
            }
            if (snapshot.hasError) {
              return RetryNotice(onRetry: () => setState(reload));
            }
            slides = snapshot.data ?? [];
            if (slides.isEmpty) return const Text('Belum ada komik trending.');
            return SizedBox(
              height: 230,
              child: PageView.builder(
                controller: pageController,
                itemCount: slides.length,
                onPageChanged: (i) => setState(() => active = i),
                itemBuilder: (context, i) => InkWell(
                  onTap: () => openManga(context, slides[i]),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Cover(url: slides[i].banner),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Colors.black87],
                            ),
                          ),
                        ),
                        Positioned(
                          left: 18,
                          right: 18,
                          bottom: 18,
                          child: Text(
                            '${i + 1}. ${slides[i].title}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Positioned(top: 8, right: 8, child: Material(
                          color: const Color(0xb0000000), shape: const CircleBorder(),
                          child: IconButton(
                            tooltip: autoPlay ? 'Jeda banner otomatis' : 'Putar banner otomatis',
                            onPressed: () => setState(() => autoPlay = !autoPlay),
                            icon: Icon(autoPlay ? Icons.pause : Icons.play_arrow, color: Colors.white),
                          ),
                        )),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: widget.onSearch,
          icon: const Icon(Icons.search),
          label: const Text('Cari judul komik'),
        ),
        const SizedBox(height: 28),
        sectionTitle(context, 'Lanjutkan membaca'),
        const SizedBox(height: 10),
        const ReadingShelf(),
        const SizedBox(height: 28),
        sectionTitle(context, 'Sedang trending'),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'daily', label: Text('Harian')),
            ButtonSegment(value: 'weekly', label: Text('Mingguan')),
          ],
          selected: {period},
          onSelectionChanged: (v) => setState(() {
            period = v.first;
            active = 0;
            popular = catalog.trending(period);
            unawaited(
              popular.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
            );
          }),
        ),
        const SizedBox(height: 14),
        FutureBuilder<List<Manga>>(
          future: popular,
          builder: (context, snapshot) =>
              mangaList(context, snapshot, () => setState(reload)),
        ),
        const SizedBox(height: 28),
        sectionTitle(context, 'Update terbaru'),
        const SizedBox(height: 14),
        FutureBuilder<List<Manga>>(
          future: latest,
          builder: (context, snapshot) =>
              mangaList(context, snapshot, () => setState(reload)),
        ),
        const SizedBox(height: 16),
        Text(
          'Sumber: Shinigami',
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

Widget sectionTitle(BuildContext context, String title) => Text(
  title,
  style: Theme.of(context).textTheme.titleLarge
      ?.copyWith(fontWeight: FontWeight.bold),
);
Widget mangaList(
  BuildContext context,
  AsyncSnapshot<List<Manga>> snapshot,
  VoidCallback retry,
) {
  if (snapshot.connectionState != ConnectionState.done) {
    return const SizedBox(
      height: 180,
      child: Center(child: CircularProgressIndicator()),
    );
  }
  if (snapshot.hasError) return RetryNotice(onRetry: retry);
  final items = snapshot.data ?? [];
  if (items.isEmpty) return const Text('Belum ada komik untuk ditampilkan.');
  return SizedBox(
    height: 315,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, i) => SizedBox(
        width: 140,
        child: InkWell(
          onTap: () => openManga(context, items[i]),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 175,
                  width: 140,
                  child: Cover(url: items[i].cover),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                items[i].title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              if (items[i].chapter != null) Text('Chapter ${items[i].chapter}'),
              TextButton(onPressed: () => openManga(context, items[i]), child: const Text('Baca')),
            ],
          ),
        ),
      ),
    ),
  );
}

class Cover extends StatelessWidget {
  const Cover({super.key, required this.url});
  final String url;
  @override
  Widget build(BuildContext context) => url.startsWith('https://')
      ? Image.network(
          url,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => const ColoredBox(
            color: Color(0xff72503c),
            child: Center(child: Icon(Icons.broken_image_outlined)),
          ),
        )
      : const ColoredBox(color: Color(0xff72503c));
}

class RetryNotice extends StatelessWidget {
  const RetryNotice({super.key, required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text('Sumber tidak dapat dimuat. Periksa koneksi internet.'),
      TextButton(onPressed: onRetry, child: const Text('Coba lagi')),
    ],
  );
}

void openManga(BuildContext context, Manga item) => Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => ChapterListPage(id: item.id, title: item.title, cover: item.cover, description: item.description)),
);

class ReadingShelf extends StatelessWidget {
  const ReadingShelf({super.key});
  @override Widget build(BuildContext context) => ValueListenableBuilder<int>(valueListenable: readingChanges, builder: (context, _, _) => FutureBuilder<List<ReadingRecord>>(
    future: ReadingStore.all(), builder: (context, snapshot) {
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final records = snapshot.data!;
      if (records.isEmpty) return const Text('Riwayat bacaanmu akan muncul di sini.');
      return SizedBox(height: 290, child: ListView.separated(scrollDirection: Axis.horizontal,
        itemCount: records.length, separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final record = records[i];
          return SizedBox(width: 150, child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ChapterReaderPage(record: record))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(width: 150, height: 172,
                child: Stack(fit: StackFit.expand, children: [Cover(url: record.cover),
                  const Align(alignment: Alignment.bottomRight, child: Padding(padding: EdgeInsets.all(8), child: Icon(Icons.play_circle_fill, color: Colors.white, size: 36)))]))),
              const SizedBox(height: 7), Text(record.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(record.chapterLabel, maxLines: 1, overflow: TextOverflow.ellipsis),
              FutureBuilder<List<ChapterData>>(future: ChapterApi().list(record.id), builder: (context, chapters) {
                if (!chapters.hasData) return Text(chapters.hasError ? 'Progres tidak tersedia' : 'Memuat progres', style: Theme.of(context).textTheme.bodySmall);
                final percentage = readingPercentage(record.finished, chapters.data!.map((c) => c.id).toSet());
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  LinearProgressIndicator(value: percentage / 100), Text('$percentage% selesai', style: Theme.of(context).textTheme.bodySmall)]);
              }),
            ])));
        }));
    }));
}

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});
  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final controller = TextEditingController();
  final catalog = ShinigamiCatalog();
  Future<List<Manga>>? result;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void search() {
    final q = controller.text.trim();
    if (q.isNotEmpty) setState(() => result = catalog.search(q));
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(20),
    children: [
      sectionTitle(context, 'Jelajah'),
      const SizedBox(height: 16),
      TextField(
        controller: controller,
        textInputAction: TextInputAction.search,
        onSubmitted: (_) => search(),
        decoration: InputDecoration(
          labelText: 'Cari judul komik',
          suffixIcon: IconButton(
            onPressed: search,
            icon: const Icon(Icons.search),
            tooltip: 'Cari',
          ),
        ),
      ),
      const SizedBox(height: 20),
      if (result == null)
        const Text('Ketik judul komik untuk mencari di Shinigami.')
      else
        FutureBuilder<List<Manga>>(
          future: result,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snapshot.hasError) return RetryNotice(onRetry: search);
            final items = snapshot.data ?? [];
            if (items.isEmpty) return const Text('Tidak ada judul yang cocok.');
            return Column(
              children: [
                for (final item in items)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: SizedBox(width: 48, child: Cover(url: item.cover)),
                    title: Text(item.title),
                    onTap: () => openManga(context, item),
                  ),
              ],
            );
          },
        ),
    ],
  );
}
