import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show setEquals;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'chapters.dart';
import 'komikindo.dart';
import 'komiku.dart';
import 'komiku_cover.dart';
import 'cache.dart';
import 'genres.dart';
import 'notification_history.dart';
import 'mora_loading.dart';

class Manga {
  const Manga({
    required this.id,
    required this.title,
    required this.cover,
    required this.banner,
    required this.description,
    this.chapter,
    this.rating,
    this.status,
    this.genres = const {},
  });
  final String id, title, cover, banner, description;
  final num? chapter;
  final num? rating;
  final int? status;
  final Set<String> genres;
  String get source => comicSource(id);
  factory Manga.fromKomikIndo(KomikIndoComic item) => Manga(id: item.id, title: item.title, cover: item.cover, banner: item.cover, description: '');
  factory Manga.fromKomiku(KomikuComic item) => Manga(id: item.id, title: item.title, cover: item.cover, banner: item.cover, description: '');
  factory Manga.fromJson(Map<String, dynamic> json) => Manga(
    id: json['manga_id'] as String? ?? '',
    title: json['title'] as String? ?? 'Tanpa judul',
    cover: (json['cover_portrait_url'] as String?)?.isNotEmpty == true
        ? json['cover_portrait_url'] as String
        : json['cover_image_url'] as String? ?? '',
    banner: json['cover_image_url'] as String? ?? '',
    description: json['description'] as String? ?? '',
    chapter: json['latest_chapter_number'] as num?,
    rating: json['user_rate'] as num?,
    status: json['status'] as int?,
    genres: ((json['taxonomy'] as Map<String, dynamic>?)?['Genre'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>().map((g) => canonicalGenre(g['name'] as String? ?? '')).where((s) => s.isNotEmpty).toSet(),
  );
}

class ShinigamiCatalog {
  Future<List<Manga>> get(String path, Map<String, String> params) async {
      final uri = Uri.https('api.shinigami.io', path, params);
      final file = await KomoraCache.instance.get(uri, ttl: const Duration(minutes: 15));
      Map<String, dynamic> json;
      try { json = jsonDecode(await file.readAsString()) as Map<String, dynamic>; }
      catch (_) { await KomoraCache.instance.remove(uri); rethrow; }
      return (json['data'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .map(Manga.fromJson)
          .where((e) => e.id.isNotEmpty)
          .toList();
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
  Future<List<Manga>> browse(int page, String query, Set<String> genres) => get('/v1/manga/list', {
    'sort': 'latest', 'sort_order': 'desc', 'offset': '${(page - 1) * 24}', 'limit': '24',
    if (query.isNotEmpty) 'q': query,
    if (genres.isNotEmpty) 'genre': genres.join(','),
  });
}

class TrendingController extends ChangeNotifier {
  TrendingController({required this.load});
  final Future<List<Manga>> Function(String period) load;
  final Map<String, List<Manga>> cache = {};
  String selected = 'daily';
  String? shown;
  List<Manga>? items;
  bool loading = false, failed = false, disposed = false;
  int generation = 0;
  Future<void> select(String period, {bool force = false}) async {
    selected = period;
    final request = ++generation;
    if (!force && cache.containsKey(period)) {
      items = cache[period]; shown = period; loading = false; failed = false; notifyListeners(); return;
    }
    loading = true; failed = false; notifyListeners();
    try {
      final result = await load(period);
      if (disposed || request != generation) return;
      cache[period] = result; items = result; shown = period;
    } catch (_) {
      if (disposed || request != generation) return;
      failed = true;
    } finally {
      if (!disposed && request == generation) { loading = false; notifyListeners(); }
    }
  }
  @override void dispose() { disposed = true; generation++; super.dispose(); }
}

class KomoraDashboard extends StatefulWidget {
  const KomoraDashboard({super.key, required this.onSearch, this.motionEnabled});
  final VoidCallback onSearch;
  final bool Function()? motionEnabled;
  @override
  State<KomoraDashboard> createState() => _KomoraDashboardState();
}

List<Manga> bannerSlides(List<Manga> items) => items.take(5).toList();

class _KomoraDashboardState extends State<KomoraDashboard> {
  static const double headerHeight = 76;
  final catalog = ShinigamiCatalog();
  late Future<List<Manga>> banner, latest;
  late TrendingController trending;
  final pageController = PageController();
  final scrollController = ScrollController();
  bool scrolled = false;
  Timer? timer;
  int active = 0;
  bool autoPlay = true;
  List<Manga> slides = [];
  @override
  void initState() {
    super.initState();
    trending = TrendingController(load: catalog.trending)..select('daily');
    reload();
    timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted || !autoPlay || !(widget.motionEnabled?.call() ?? true) ||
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
    banner = catalog.trending('daily');
    latest = catalog.latest();
    unawaited(
      banner.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
    );
    unawaited(latest.then<void>((_) {}, onError: (Object _, StackTrace _) {}));
  }

  @override
  void dispose() {
    timer?.cancel();
    trending.dispose();
    scrollController.dispose();
    pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return NotificationListener<ScrollNotification>(onNotification: (event) {
      if (event.depth == 0 && event.metrics.axis == Axis.vertical) {
        final value = event.metrics.pixels > 8;
        if (value != scrolled) setState(() => scrolled = value);
      }
      return false;
    }, child: Stack(children: [ListView(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(0, headerHeight, 0, 104),
      children: [
        Stack(key: const ValueKey('dashboard-banner-area'), clipBehavior: Clip.none, children: [Padding(padding: const EdgeInsets.only(bottom: 24), child: FutureBuilder<List<Manga>>(
          future: banner,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const SizedBox(
                height: 210,
                child: Center(child: MoraLoading()),
              );
            }
            if (snapshot.hasError) {
              return RetryNotice(onRetry: () => setState(reload));
            }
            slides = bannerSlides(snapshot.data ?? []);
            if (slides.isEmpty) return const Text('Belum ada komik trending.');
            return SizedBox(
              height: 230,
              child: Stack(children: [Positioned.fill(child: PageView.builder(
                controller: pageController,
                itemCount: slides.length,
                onPageChanged: (i) => setState(() => active = i),
                itemBuilder: (context, i) => InkWell(
                  onTap: () => openManga(context, slides[i]),
                  child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Cover(url: slides[i].banner, alignment: Alignment.topCenter),
                        Positioned(top: 44, right: 12, child: SourceBadge(source: slides[i].source)),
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
                          bottom: 36,
                          child: Text(
                            slides[i].title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Positioned(bottom: 0, left: 0, right: 0, height: 20, child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, colors.surface])))),
                        Positioned(top: 12, left: 14, child: TweenAnimationBuilder<double>(key: ValueKey('rank-$i-${i == active}'),
                          tween: Tween(begin: i == active && i < 3 && !MediaQuery.disableAnimationsOf(context) ? .8 : 1, end: 1),
                          duration: const Duration(milliseconds: 400), curve: Curves.easeOutBack,
                          builder: (context, scale, child) => Transform.scale(scale: scale, child: child),
                          child: _Badge(text: '#${i + 1}', color: i == 0 ? const Color(0xff906700) : i == 1 ? const Color(0xff535b61) : i == 2 ? const Color(0xff754126) : const Color(0xff30221d)))),
                      ],
                  ),
                ),
              )),
              Positioned(left: 20, right: 20, top: 10, child: BannerIndicators(count: slides.length, active: active)),
              ]),
            );
          },
        )),
        Positioned(bottom: 0, left: 20, right: 20, child: KomoraSearchBox(onTap: widget.onSearch)),
        ]),
        const SizedBox(height: 28),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: sectionTitle(context, 'Lanjutkan membaca', icon: Icons.menu_book_rounded)),
        const SizedBox(height: 10),
        const Padding(padding: EdgeInsets.symmetric(horizontal: 20), child: ReadingShelf()),
        const SizedBox(height: 28),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: sectionTitle(context, 'Sedang trending', icon: Icons.local_fire_department_rounded)),
        const SizedBox(height: 10),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: ListenableBuilder(listenable: trending, builder: (context, _) => Align(alignment: Alignment.centerLeft, child: SegmentedButton<String>(
          style: ButtonStyle(visualDensity: VisualDensity.compact, textStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12))),
          segments: const [
            ButtonSegment(value: 'daily', label: Text('Harian')),
            ButtonSegment(value: 'weekly', label: Text('Mingguan')),
          ],
          selected: {trending.selected},
          onSelectionChanged: (v) { if (v.first != trending.selected) trending.select(v.first); },
        )))),
        const SizedBox(height: 14),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: ListenableBuilder(listenable: trending, builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (trending.loading) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Memuat ${trending.selected == 'daily' ? 'harian' : 'mingguan'}…')),
          if (trending.loading && trending.items == null) const SizedBox(height: 180, child: Center(child: MoraLoading())),
          if (trending.failed) Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Gagal memuat ${trending.selected == 'daily' ? 'harian' : 'mingguan'}${trending.shown == null ? '.' : '. Menampilkan ${trending.shown == 'daily' ? 'harian' : 'mingguan'}.'}'),
            TextButton(onPressed: () => trending.select(trending.selected, force: true), child: const Text('Coba lagi')),
          ]),
          if (trending.items != null) AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300),
            transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: SlideTransition(position: Tween<Offset>(begin: const Offset(.04, 0), end: Offset.zero).animate(animation), child: child)),
            child: KeyedSubtree(key: ValueKey(trending.shown), child: mangaList(context, AsyncSnapshot.withData(ConnectionState.done, trending.items!), () {}))),
        ]))),
        const SizedBox(height: 28),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: sectionTitle(context, 'Update terbaru', icon: Icons.update_rounded)),
        const SizedBox(height: 14),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 20), child: FutureBuilder<List<Manga>>(
          future: latest,
          builder: (context, snapshot) =>
              mangaList(context, snapshot, () => setState(reload), latestUpdates: true),
        )),
      ],
    ), Positioned(top: 0, left: 0, right: 0, height: headerHeight, child: AnimatedContainer(key: const ValueKey('dashboard-header'),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
      color: colors.surface.withValues(alpha: scrolled ? .86 : 1), padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(children: [const NotificationHeaderButton(), const Spacer(), TextButton(onPressed: () {
        if (!scrollController.hasClients) return;
        if (MediaQuery.disableAnimationsOf(context)) { scrollController.jumpTo(0); } else { scrollController.animateTo(0, duration: const Duration(milliseconds: 500), curve: Curves.easeOutCubic); }
      }, child: Image.asset('assets/komora-wordmark.png', width: 162, height: 42, fit: BoxFit.contain, semanticLabel: 'Komora'))])))]));
  }
}

class NotificationHeaderButton extends StatefulWidget {
  const NotificationHeaderButton({super.key});
  @override State<NotificationHeaderButton> createState() => _NotificationHeaderButtonState();
}

class _NotificationHeaderButtonState extends State<NotificationHeaderButton> with WidgetsBindingObserver {
  @override void initState() { super.initState(); WidgetsBinding.instance.addObserver(this); }
  @override void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }
  @override Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: notificationHistoryChanges,
    builder: (context, _, _) => FutureBuilder<List<ChapterNotification>>(
      future: NotificationHistory.all(),
      builder: (context, snapshot) => IconButton(
        tooltip: 'Notifikasi',
        icon: Badge(isLabelVisible: snapshot.data?.any((entry) => !entry.read) ?? false,
          child: const Icon(Icons.notifications_outlined)),
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NotificationHistoryPage()));
          if (mounted) setState(() {});
        },
      ),
    ),
  );
}

class BannerIndicators extends StatelessWidget {
  const BannerIndicators({super.key, required this.count, required this.active});
  final int count, active;
  @override Widget build(BuildContext context) => Semantics(label: 'Banner ${active + 1} dari $count', child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
    for (var i = (active - 4).clamp(0, (count - 5).clamp(0, count)); i < count && i < (active - 4).clamp(0, (count - 5).clamp(0, count)) + 5; i++) AnimatedContainer(key: ValueKey('banner-dot-$i'), duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
      margin: const EdgeInsets.symmetric(horizontal: 3), width: i == active ? 18 : 6, height: 6,
      decoration: BoxDecoration(color: i == active ? Colors.white : Colors.white60, borderRadius: BorderRadius.circular(4))),
  ]));
}

Widget sectionTitle(BuildContext context, String title, {IconData? icon}) => Row(children: [
  Container(width: 25, height: 25, padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer, borderRadius: BorderRadius.circular(7)),
    child: icon == null
      ? DecoratedBox(decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.onPrimaryContainer, width: 1.5), borderRadius: BorderRadius.circular(2)))
      : Icon(icon, size: 17, color: Theme.of(context).colorScheme.onPrimaryContainer)),
  const SizedBox(width: 9),
  Expanded(child: Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold))),
]);
Widget mangaList(
  BuildContext context,
  AsyncSnapshot<List<Manga>> snapshot,
  VoidCallback retry,
  {bool latestUpdates = false}
) {
  if (snapshot.connectionState != ConnectionState.done) {
    return const SizedBox(
      height: 180,
      child: Center(child: MoraLoading()),
    );
  }
  if (snapshot.hasError) return RetryNotice(onRetry: retry);
  final items = snapshot.data ?? [];
  if (items.isEmpty) return const Text('Belum ada komik untuk ditampilkan.');
  final scale = MediaQuery.textScalerOf(context);
  final titleHeight = scale.scale(14) * 1.35 * 2;
  final chapterHeight = scale.scale(12) * 1.4;
  return SizedBox(
    height: 175 + 8 + titleHeight + 4 + chapterHeight + 10,
    child: ListView.separated(
      scrollDirection: Axis.horizontal,
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(width: 12),
      itemBuilder: (context, i) => SizedBox(
        width: 140,
        child: Material(color: Theme.of(context).colorScheme.surfaceContainerHigh, borderRadius: BorderRadius.circular(14), clipBehavior: Clip.antiAlias, child: InkWell(
          onTap: () => openManga(context, items[i]),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                  height: 175,
                  width: 140,
                  child: Stack(fit: StackFit.expand, children: [Cover(url: items[i].cover, id: items[i].id),
                    if (!latestUpdates) Positioned(top: 5, right: 5, child: SourceBadge(source: items[i].source)),
                    if (latestUpdates && items[i].chapter != null) Positioned(top: 5, right: 5, child: _Badge(text: '🔥 Ch. ${items[i].chapter}', color: const Color(0xffa72822))),
                     if (latestUpdates && (items[i].rating ?? 0) > 0) Positioned(top: 5, left: 5, child: _Badge(text: '★ ${items[i].rating}', color: const Color(0xdd1f1b19))),
                     if (items[i].status == 1 || items[i].status == 2)
                       Positioned(bottom: 6, left: 6, child: _Badge(
                         text: items[i].status == 1 ? 'Ongoing' : 'Complete',
                         color: items[i].status == 1 ? const Color(0xe622694c) : const Color(0xe6315681))),
                   ]),
                ),
              const SizedBox(height: 8),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(height: titleHeight, child: Text(
                items[i].title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.bold),
              )),
              const SizedBox(height: 4),
              SizedBox(height: chapterHeight, child: items[i].chapter == null ? null : Text('Chapter ${items[i].chapter}',
                maxLines: 1, overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, height: 1.3, color: Theme.of(context).colorScheme.onSurfaceVariant))),
              ])),
            ],
          ),
        )),
      ),
    ),
  );
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color});
  final String text; final Color color;
  @override Widget build(BuildContext context) => Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)), child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)));
}

class Cover extends StatelessWidget {
  const Cover({super.key, required this.url, this.id, this.alignment = Alignment.center});
  final String url;
  final String? id;
  final Alignment alignment;
  @override
  Widget build(BuildContext context) => id?.startsWith(komikuPrefix) == true
      ? KomikuCover(id: id!, url: url)
      : url.startsWith('https://')
      ? CachedComicImage(url: url, alignment: alignment)
      : const ColoredBox(color: Color(0xff72503c));
}

class SourceBadge extends StatelessWidget {
  const SourceBadge({super.key, required this.source});
  final String source;
  @override Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
    decoration: BoxDecoration(color: source == 'KomikIndo' ? const Color(0xff164f45) : source == 'Komiku' ? const Color(0xff325e90) : const Color(0xff8f3324), borderRadius: BorderRadius.circular(7)),
    child: Text(source, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
  );
}

class RetryNotice extends StatelessWidget {
  const RetryNotice({super.key, required this.onRetry});
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Center(child: Image.asset('assets/mora_gagal_memuat.webp', height: 90, semanticLabel: 'Mora')),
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
      final textScale = MediaQuery.textScalerOf(context);
      final titleHeight = textScale.scale(14) * 1.35 * 2;
      final chapterHeight = textScale.scale(13) * 1.4;
      final progressHeight = textScale.scale(12) * 1.4;
      return SizedBox(height: 172 + 8 + titleHeight + 4 + chapterHeight + 8 + 5 + 4 + progressHeight + 12, child: ListView.separated(scrollDirection: Axis.horizontal,
        itemCount: records.length, separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final record = records[i];
          return ReadingShelfCard(record: record, chapters: ChapterApi().list(record.id));
        }));
    }));
}

class ReadingShelfCard extends StatelessWidget {
  const ReadingShelfCard({super.key, required this.record, required this.chapters});
  final ReadingRecord record;
  final Future<List<ChapterData>> chapters;

  @override Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final scale = MediaQuery.textScalerOf(context);
    final titleHeight = scale.scale(14) * 1.35 * 2;
    final chapterHeight = scale.scale(13) * 1.4;
    final progressHeight = scale.scale(12) * 1.4;
    return SizedBox(width: 150, child: Material(
      color: colors.surfaceContainerHigh, borderRadius: BorderRadius.circular(14), clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: () => Navigator.push(context, MaterialPageRoute<void>(settings: const RouteSettings(name: '/reader'), builder: (_) => ChapterReaderPage(record: record))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 150, height: 172, child: Stack(fit: StackFit.expand, children: [
            Cover(url: record.cover, id: record.id),
            Positioned(top: 6, right: 6, child: SourceBadge(source: comicSource(record.id))),
            Positioned(bottom: 8, right: 8, child: Container(padding: const EdgeInsets.all(5),
              decoration: const BoxDecoration(color: Color(0xcc211b19), shape: BoxShape.circle),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 22))),
          ])),
          const SizedBox(height: 8),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(height: titleHeight, child: Text(record.title, maxLines: 2, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.bold))),
            const SizedBox(height: 4),
            SizedBox(height: chapterHeight, child: Text(record.chapterLabel, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, height: 1.3, color: colors.onSurfaceVariant))),
            const SizedBox(height: 8),
            FutureBuilder<List<ChapterData>>(future: chapters, builder: (context, snapshot) {
              final percentage = snapshot.hasData ? readingPercentage(record.finished, snapshot.data!.map((c) => c.id).toSet()) : null;
              final label = percentage == null ? (snapshot.hasError ? 'Progres tidak tersedia' : 'Memuat progres') : '$percentage% selesai';
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(
                  value: (percentage ?? 0) / 100, minHeight: 5, backgroundColor: colors.surfaceContainerHighest, color: colors.primary)),
                const SizedBox(height: 4),
                SizedBox(height: progressHeight, child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, height: 1.3, color: colors.onSurfaceVariant))),
              ]);
            }),
          ])),
        ]),
      ),
    ));
  }
}

class KomoraSearchBox extends StatelessWidget {
  const KomoraSearchBox({super.key, this.controller, this.onChanged, this.onTap, this.autofocus = false});
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onTap;
  final bool autofocus;
  @override Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(18), borderSide: BorderSide(color: colors.outlineVariant));
    final decoration = InputDecoration(
      hintText: 'Cari judul komik',
      hintStyle: TextStyle(color: colors.onSurfaceVariant),
      filled: true, fillColor: colors.surfaceContainerHigh,
      contentPadding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      border: border, enabledBorder: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: colors.primary, width: 1.5)),
      prefixIcon: Padding(padding: const EdgeInsets.all(8), child: CircleAvatar(
        backgroundColor: colors.primaryContainer, child: Icon(Icons.search_rounded, color: colors.onPrimaryContainer, size: 21))),
      suffixIcon: controller == null ? _CatEars(color: colors.primary.withValues(alpha: .65)) : ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller!, builder: (context, value, _) => value.text.isEmpty
          ? _CatEars(color: colors.primary.withValues(alpha: .65))
          : IconButton(tooltip: 'Hapus pencarian', onPressed: () { controller!.clear(); onChanged?.call(''); }, icon: const Icon(Icons.close_rounded))),
    );
    if (controller != null) {
      return TextField(controller: controller, autofocus: autofocus,
        textInputAction: TextInputAction.search, onChanged: onChanged, decoration: decoration);
    }
    return Semantics(button: true, label: 'Cari judul komik', child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(18),
      child: IgnorePointer(child: TextField(decoration: decoration))));
  }
}

class _CatEars extends StatelessWidget {
  const _CatEars({required this.color});
  final Color color;
  @override Widget build(BuildContext context) => Center(widthFactor: 1, child: CustomPaint(
    size: const Size(22, 18), painter: _CatEarsPainter(color)));
}

class _CatEarsPainter extends CustomPainter {
  _CatEarsPainter(this.color);
  final Color color;
  @override void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(2, 15)..lineTo(4, 3)..lineTo(9, 7)
      ..quadraticBezierTo(11, 6, 13, 7)..lineTo(18, 3)..lineTo(20, 15);
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.8..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
  }
  @override bool shouldRepaint(_CatEarsPainter oldDelegate) => oldDelegate.color != color;
}

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key, this.autoFocusSearch = false, this.shinigamiLoader, this.komikindoLoader, this.komikuLoader});
  final bool autoFocusSearch;
  @visibleForTesting
  final Future<List<Manga>> Function(int page, String query, Set<String> genres)? shinigamiLoader, komikindoLoader, komikuLoader;
  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final controller = TextEditingController();
  final scroll = ScrollController();
  final catalog = ShinigamiCatalog();
  final komikindo = KomikIndo();
  final komiku = Komiku();
  final List<Manga> items = [];
  Timer? debounce;
  int shiniPage = 0, indoPage = 0, komikuPage = 0, generation = 0;
  bool loading = false, shiniMore = true, indoMore = true, komikuMore = true;
  String query = '', error = '';
  String source = 'Semua';
  @override void initState() {
    super.initState();
    selectedExploreGenres.addListener(onGenresChanged);
    scroll.addListener(() { if (scroll.position.extentAfter < 500 && !loading && error.isEmpty && (shiniMore || indoMore || komikuMore)) loadMore(); });
    loadMore();
  }
  @override
  void dispose() {
    selectedExploreGenres.removeListener(onGenresChanged);
    debounce?.cancel();
    scroll.dispose();
    controller.dispose();
    super.dispose();
  }

  void search(String value) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 350), () {
      final next = value.trim();
      if (next == query) return;
      setState(() { generation++; query = next; shiniPage = 0; indoPage = 0; komikuPage = 0; items.clear(); shiniMore = true; indoMore = true; komikuMore = true; loading = false; error = ''; });
      loadMore();
    });
  }
  void onGenresChanged() {
    if (!mounted) return;
    setState(() { generation++; shiniPage = 0; indoPage = 0; komikuPage = 0; items.clear(); shiniMore = true; indoMore = true; komikuMore = true; loading = false; error = ''; });
    loadMore();
  }
  void selectSource(String value) {
    if (source == value) return;
    setState(() { source = value; });
    onGenresChanged();
  }
  Future<void> openGenreFilter() async {
    final draft = Set<String>.of(selectedExploreGenres.value);
    var filter = '';
    final result = await showModalBottomSheet<Set<String>>(
      context: context, isScrollControlled: true,
      builder: (context) => StatefulBuilder(builder: (context, update) => SafeArea(child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.viewInsetsOf(context).bottom + 16),
        child: SizedBox(height: MediaQuery.sizeOf(context).height * .65, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Filter Genre', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          TextField(onChanged: (value) => update(() => filter = value.trim().toLowerCase()), decoration: const InputDecoration(labelText: 'Cari genre', prefixIcon: Icon(Icons.search))),
          const SizedBox(height: 12),
          Expanded(child: SingleChildScrollView(child: Wrap(spacing: 8, runSpacing: 4, children: [
            for (final genre in {...genreLabels.keys, ...draft})
              if ((genreLabels[genre] ?? genre).toLowerCase().contains(filter))
                FilterChip(label: Text(genreLabels[genre] ?? genre), selected: draft.contains(genre), onSelected: (enabled) => update(() { if (enabled) { draft.add(genre); } else { draft.remove(genre); } })),
          ]))),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            TextButton(onPressed: () => update(draft.clear), child: const Text('Reset')),
            const SizedBox(width: 8), FilledButton(onPressed: () => Navigator.pop(context, draft), child: const Text('Terapkan')),
          ]),
        ])),
      ))),
    );
    if (!mounted || result == null || setEquals(result, selectedExploreGenres.value)) return;
    selectedExploreGenres.value = result;
  }
  Future<void> loadMore() async {
    if (loading) return;
    final thisGeneration = generation;
    final genres = Set<String>.of(selectedExploreGenres.value);
    final previousItems = List<Manga>.of(items);
    final results = <List<Manga>>[[], [], []];
    final rawCounts = <int>[0, 0, 0];
    final succeeded = <bool>[false, false, false];
    setState(() { loading = true; error = ''; });
    var shiniFailed = false, indoFailed = false, komikuFailed = false;
    Future<void> collect(int index, Future<List<Manga>> request) async {
      try {
        final result = await request;
        rawCounts[index] = result.length;
        final List<Manga> matched;
        if (genres.isEmpty) { matched = result; }
        else if (index == 0 || (index == 2 && query.isEmpty && genres.length == 1)) { matched = index == 0 ? result.where((item) => matchesAllGenres(item.genres, genres)).toList() : result; }
        else if (index == 2) {
          matched = [];
          for (final item in result) {
            if (!mounted || thisGeneration != generation) return;
            final info = (await komiku.details(item.id))['data'] as Map<String, dynamic>;
            final taxonomy = info['taxonomy'] as Map<String, dynamic>;
            final available = (taxonomy['Genre'] as List<dynamic>).whereType<Map<String, dynamic>>()
                .map((g) => canonicalGenre(g['name'] as String? ?? '')).toSet();
            if (matchesAllGenres(available, genres)) matched.add(item);
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
        }
        else {
          final checks = await Future.wait(result.map((item) async {
            final data = await komikindo.details(item.id);
            final info = data['data'] as Map<String, dynamic>;
            final taxonomy = info['taxonomy'] as Map<String, dynamic>;
            final available = (taxonomy['Genre'] as List<dynamic>).whereType<Map<String, dynamic>>()
                .map((g) => canonicalGenre(g['name'] as String? ?? '')).toSet();
            return matchesAllGenres(available, genres);
          }));
          matched = [for (var i = 0; i < result.length; i++) if (checks[i]) result[i]];
        }
        if (!mounted || thisGeneration != generation) return;
        setState(() {
          succeeded[index] = true;
          results[index] = matched;
          final seen = previousItems.map((m) => m.id).toSet();
          items..clear()..addAll(previousItems);
          for (var i = 0; i < results[0].length || i < results[1].length || i < results[2].length; i++) {
            for (final list in results) { if (i < list.length && seen.add(list[i].id)) items.add(list[i]); }
          }
        });
      } catch (_) { if (index == 0) { shiniFailed = true; } else if (index == 1) { indoFailed = true; } else { komikuFailed = true; } }
    }
    await Future.wait<void>([
      if (shiniMore && (source == 'Semua' || source == 'Shinigami')) collect(0, widget.shinigamiLoader?.call(shiniPage + 1, query, genres) ?? catalog.browse(shiniPage + 1, query, genres)),
      if (indoMore && (source == 'Semua' || source == 'KomikIndo')) collect(1, widget.komikindoLoader?.call(indoPage + 1, query, genres) ?? komikindo.browse(query: query, page: indoPage + 1, genres: genres).then((list) => list.map(Manga.fromKomikIndo).toList())),
      if (komikuMore && (source == 'Semua' || source == 'Komiku')) collect(2, widget.komikuLoader?.call(komikuPage + 1, query, genres) ?? komiku.browse(query: query, page: komikuPage + 1, genres: genres).then((list) => list.map(Manga.fromKomiku).toList())),
    ]);
    if (!mounted || thisGeneration != generation) return;
    setState(() {
      if ((source != 'Semua' && source != 'Shinigami') || (!shiniFailed && shiniMore && rawCounts[0] < 24)) shiniMore = false;
      if ((source != 'Semua' && source != 'KomikIndo') || (!indoFailed && indoMore && rawCounts[1] == 0)) indoMore = false;
      if ((source != 'Semua' && source != 'Komiku') || (!komikuFailed && komikuMore && (rawCounts[2] == 0 || query.isNotEmpty))) komikuMore = false;
      if (succeeded[0]) shiniPage++;
      if (succeeded[1]) indoPage++;
      if (succeeded[2]) komikuPage++;
      if (shiniFailed || indoFailed || komikuFailed) { error = 'Sebagian sumber gagal dimuat. Coba lagi.'; }
      loading = false;
    });
  }

  @override
  Widget build(BuildContext context) => CustomScrollView(
    controller: scroll, slivers: [
    SliverPadding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 0), sliver: SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      sectionTitle(context, 'Jelajah', icon: Icons.explore_outlined),
      const SizedBox(height: 16),
      KomoraSearchBox(
        controller: controller,
        autofocus: widget.autoFocusSearch,
        onChanged: search,
      ),
      const SizedBox(height: 12),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final item in ['Semua', 'Shinigami', 'KomikIndo', 'Komiku']) Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(
          label: Text(item), selected: source == item, onSelected: (_) => selectSource(item)))
      ])),
      const SizedBox(height: 8),
      OutlinedButton.icon(onPressed: openGenreFilter, icon: const Icon(Icons.tune), label: Text('Filter Genre${selectedExploreGenres.value.isEmpty ? '' : ' · ${selectedExploreGenres.value.length}'}')),
      if (selectedExploreGenres.value.isNotEmpty) Wrap(spacing: 8, children: [
        for (final genre in selectedExploreGenres.value) InputChip(label: Text(genreLabels[genre] ?? genre), onDeleted: () {
          selectedExploreGenres.value = Set.of(selectedExploreGenres.value)..remove(genre);
        }),
      ]),
      const SizedBox(height: 20),
      if (items.isEmpty && !loading && error.isEmpty && !shiniMore && !indoMore && !komikuMore) Center(child: Column(children: [
        Image.asset('assets/mora_pencarian_tidak_ditemukan.webp', height: 125, semanticLabel: 'Mora'),
        const Text('Tidak ada judul yang cocok.'),
      ])),
    ]))),
      SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 20), sliver: SliverGrid(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: MediaQuery.sizeOf(context).width < 700 ? 3 : (MediaQuery.sizeOf(context).width < 1000 ? 4 : 5),
          mainAxisExtent: 210 + MediaQuery.textScalerOf(context).scale(36), crossAxisSpacing: 12, mainAxisSpacing: 16),
        delegate: SliverChildBuilderDelegate((context, i) => InkWell(onTap: () => openManga(context, items[i]), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Stack(fit: StackFit.expand, children: [Cover(url: items[i].cover, id: items[i].id), Positioned(top: 6, right: 6, child: SourceBadge(source: items[i].source))]))),
          const SizedBox(height: 6), SizedBox(height: MediaQuery.textScalerOf(context).scale(36), child: Text(items[i].title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.2, fontWeight: FontWeight.bold))),
        ])), childCount: items.length))),
      SliverPadding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 104), sliver: SliverToBoxAdapter(child: Column(children: [
        if (loading) const Padding(padding: EdgeInsets.all(16), child: Center(child: MoraLoading())),
        if (error.isNotEmpty) Column(children: [Image.asset('assets/mora_gagal_memuat.webp', height: 90, semanticLabel: 'Mora'), Text(error), TextButton(onPressed: loadMore, child: const Text('Coba lagi'))]),
        if (!loading && error.isEmpty && (shiniMore || indoMore || komikuMore)) TextButton(onPressed: loadMore, child: const Text('Muat lebih banyak')),
      ]))),
    ],
  );
}
