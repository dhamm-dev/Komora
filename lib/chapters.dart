import 'dart:convert';
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'reader.dart';
import 'komikindo.dart';
import 'webtoon.dart';
import 'cache.dart';
import 'chapter_cache.dart';
import 'genres.dart';
import 'offline.dart';
import 'chapter_notifications.dart';
import 'mora_loading.dart';
import 'new_chapters.dart';

final readingChanges = ValueNotifier<int>(0);
final favoriteChanges = ValueNotifier<int>(0);
bool isRemovedSource(String id) => id.startsWith('komiku:');
String comicSource(String id) => isRemovedSource(id) ? 'Sumber dihapus' : id.startsWith(webtoonPrefix) ? 'WEBTOON' : id.startsWith(komikindoPrefix) ? 'KomikIndo' : 'Shinigami';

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
    if (!favorite) await prefs.remove(chapterBaselineKey(comic.id));
    await prefs.setString(
      key,
      jsonEncode(list.map((e) => e.toJson()).toList()),
    );
    if (favorite) unawaited(primeFavoriteChapterBaseline(comic));
    favoriteChanges.value++;
  }
}

class DownloadedComic {
  DownloadedComic(this.comicId, this.title, this.cover, this.chapters);
  final String comicId, title;
  String cover;
  final List<OfflineChapter> chapters;
}

List<DownloadedComic> groupDownloadedComics(List<OfflineChapter> downloads) {
  final groups = <String, DownloadedComic>{};
  for (final item in downloads) {
    final group = groups.putIfAbsent(item.comicId, () => DownloadedComic(item.comicId, item.comicTitle, item.cover, []));
    if (group.cover.isEmpty && item.cover.isNotEmpty) group.cover = item.cover;
    group.chapters.add(item);
  }
  return groups.values.toList();
}

Future<void> openDownloadedChapter(BuildContext context, OfflineChapter item) async {
  final records = await ReadingStore.all();
  final previous = records.where((r) => r.id == item.comicId).firstOrNull;
  final record = ReadingRecord(
    id: item.comicId, title: item.comicTitle, cover: item.cover, chapterId: item.chapterId,
    chapterLabel: item.chapterLabel, page: previous?.chapterId == item.chapterId ? previous!.page : 0,
    finished: previous?.finished ?? <String>{},
    chapterProgress: {...?previous?.chapterProgress, item.chapterId: previous?.chapterProgress[item.chapterId] ?? 0},
  );
  await ReadingStore.save(record);
  if (!context.mounted) return;
  await Navigator.push(context, MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/reader'), builder: (_) => ChapterReaderPage(record: record)));
}

class FavoritesPage extends StatefulWidget {
  const FavoritesPage({super.key, this.initialTab = 0, this.offlineManager});
  final int initialTab;
  @visibleForTesting
  final OfflineManager? offlineManager;
  @override
  State<FavoritesPage> createState() => _FavoritesPageState();
}

class _FavoritesPageState extends State<FavoritesPage> with WidgetsBindingObserver {
  late int tab;
  String query = '';
  bool alphabetical = false;
  OfflineManager get downloadsManager => widget.offlineManager ?? OfflineManager.instance;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    tab = widget.initialTab.clamp(0, 2);
  }
  @override void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }
  @override void dispose() { WidgetsBinding.instance.removeObserver(this); super.dispose(); }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([
      favoriteChanges,
      readingChanges,
      downloadsManager,
      newChapterChanges,
    ]),
    builder: (context, _) => FutureBuilder<List<Object>>(
      future: Future.wait<Object>([
        FavoriteStore.all(),
        ReadingStore.all(),
        downloadsManager.all(),
        NewChapterStore.all(),
      ]),
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: MoraLoading());
        }
        final favorites = List<FavoriteComic>.of(
          snapshot.data![0] as List<FavoriteComic>,
        );
        final history = List<ReadingRecord>.of(
          snapshot.data![1] as List<ReadingRecord>,
        );
        final downloads = List<OfflineChapter>.of(
          snapshot.data![2] as List<OfflineChapter>,
        );
        final newChapters = snapshot.data![3] as List<NewChapter>;
        if (alphabetical) {
          favorites.sort((a, b) => a.title.compareTo(b.title));
          history.sort((a, b) => a.title.compareTo(b.title));
        }
        final downloadGroups = groupDownloadedComics(downloads);
        if (alphabetical) downloadGroups.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
        final term = query.toLowerCase();
        final visibleFavorites = favorites
            .where((e) => e.title.toLowerCase().contains(term))
            .toList();
        final visibleHistory = history
            .where((e) => e.title.toLowerCase().contains(term))
            .toList();
        final visibleDownloads = downloadGroups
            .where((e) => e.title.toLowerCase().contains(term))
            .toList();
        final count = [favorites.length, history.length, downloadGroups.length][tab];
        final empty = [
          visibleFavorites.isEmpty,
          visibleHistory.isEmpty,
          visibleDownloads.isEmpty,
        ][tab];
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 104),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pustaka',
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(fontWeight: FontWeight.w900),
                      ),
                      Text(
                        tab == 2 ? '$count komik · ${downloads.length} chapter tersimpan' : '$count komik tersimpan',
                      ),
                    ],
                  ),
                ),
                Image.asset(
                  'assets/mora.png',
                  width: 62,
                  height: 72,
                  semanticLabel: 'Mora',
                ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              onChanged: (value) => setState(() => query = value.trim()),
              decoration: const InputDecoration(
                labelText: 'Cari di pustaka',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (var i = 0; i < 3; i++)
                  ChoiceChip(
                    label: Text(['Favorit', 'Riwayat', 'Unduhan'][i]),
                    selected: tab == i,
                    onSelected: (_) => setState(() => tab = i),
                  ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => setState(() => alphabetical = !alphabetical),
                icon: const Icon(Icons.sort),
                label: Text(alphabetical ? 'Urut: Judul' : 'Urut: Terbaru'),
              ),
            ),
            if (downloadsManager.running)
              ListTile(
                title: Text(downloadsManager.status),
                subtitle: LinearProgressIndicator(
                  value: downloadsManager.total == 0
                      ? null
                      : downloadsManager.done /
                            downloadsManager.total,
                ),
              ),
            if (!downloadsManager.running &&
                downloadsManager.remaining.isNotEmpty)
              ListTile(
                title: Text(downloadsManager.status),
                trailing: TextButton(
                  onPressed: downloadsManager.retry,
                  child: const Text('Coba lagi'),
                ),
              ),
            AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 220),
              child: Column(key: ValueKey(tab), children: [
            if (empty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  children: [
                    Image.asset(
                      query.isNotEmpty ? 'assets/mora_pencarian_tidak_ditemukan.webp' : [
                        'assets/mora_favorite_kosong.webp', 'assets/mora_riwayat_kosong.webp', 'assets/mora_unduhan_kosong.webp',
                      ][tab],
                      height: 125,
                      semanticLabel: 'Mora',
                    ),
                    const SizedBox(height: 8),
                    Text(
                      query.isNotEmpty
                          ? 'Tidak ada judul yang cocok.'
                          : [
                              'Belum ada favorit. Simpan komik yang kamu suka.',
                              'Riwayat bacaanmu akan muncul di sini.',
                              'Belum ada chapter yang diunduh.',
                            ][tab],
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            if (tab == 0)
              for (final item in visibleFavorites)
                Card(
                  child: ListTile(
                    leading: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(
                      width: 56,
                      height: 72,
                      child: ComicCover(url: item.cover, id: item.id),
                    )),
                    title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Align(alignment: Alignment.centerLeft, child: LibrarySourceLabel(
                      comicSource(item.id),
                    )),
                    trailing: newChapters.any((chapter) => chapter.comicId == item.id)
                      ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text('NEW CHAPTER', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
                          Text(newChapters.firstWhere((chapter) => chapter.comicId == item.id).label, style: Theme.of(context).textTheme.labelSmall),
                          if (newChapters.where((chapter) => chapter.comicId == item.id).length > 1)
                            Text('${newChapters.where((chapter) => chapter.comicId == item.id).length} baru', style: Theme.of(context).textTheme.labelSmall),
                        ])
                      : const Icon(Icons.chevron_right),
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
                ),
            if (tab == 1)
              for (final item in visibleHistory)
                Card(
                  child: ListTile(
                    leading: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(
                      width: 56,
                      height: 72,
                      child: ComicCover(url: item.cover, id: item.id),
                    )),
                    title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '${item.chapterLabel} · ${item.finished.length} chapter selesai',
                    ),
                    trailing: const Icon(Icons.play_circle_outline),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        settings: const RouteSettings(name: '/reader'),
                        builder: (_) => ChapterReaderPage(record: item),
                      ),
                    ),
                  ),
                ),
            if (tab == 2)
              for (final item in visibleDownloads)
                Card(
                  child: ListTile(
                    leading: ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox(
                      width: 56,
                      height: 72,
                      child: ComicCover(url: item.cover, id: item.comicId, errorWidget: const ColoredBox(
                        color: Color(0xff513a30), child: Icon(Icons.menu_book, color: Colors.white70))),
                    )),
                    title: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${comicSource(item.comicId)} · ${item.chapters.length} chapter'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DownloadedComicPage(
                        comicId: item.comicId, title: item.title, manager: downloadsManager)));
                      if (mounted) setState(() {});
                    },
                  ),
                ),
              ]),
            ),
          ],
        );
      },
    ),
  );
}

class DownloadProgressButton extends StatelessWidget {
  const DownloadProgressButton({super.key});
  @override Widget build(BuildContext context) => AnimatedBuilder(
    animation: OfflineManager.instance,
    builder: (context, _) => IconButton(
      tooltip: 'Progres unduhan',
      icon: Badge(isLabelVisible: OfflineManager.instance.running || OfflineManager.instance.remaining.isNotEmpty,
        child: const Icon(Icons.download_for_offline_outlined)),
      onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const DownloadProgressPage())),
    ),
  );
}

class DownloadProgressPage extends StatelessWidget {
  const DownloadProgressPage({super.key, this.offlineManager});
  @visibleForTesting
  final OfflineManager? offlineManager;
  @override Widget build(BuildContext context) {
    final manager = offlineManager ?? OfflineManager.instance;
    return Scaffold(appBar: AppBar(title: const Text('Progres unduhan')), body: AnimatedBuilder(
      animation: manager,
      builder: (context, _) => FutureBuilder<List<OfflineChapter>>(
        future: manager.all(),
        builder: (context, snapshot) {
          if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
          final stored = snapshot.data!;
          final pending = manager.remaining;
          final comics = <String, OfflineChapter>{};
          for (final item in [...pending, ...stored]) { comics.putIfAbsent(item.comicId, () => item); }
          if (comics.isEmpty) return const Center(child: Text('Belum ada unduhan.'));
          return ListView(padding: const EdgeInsets.all(16), children: [
            if (manager.running || pending.isNotEmpty) ...[
              Text(manager.status),
              if (manager.running) TextButton(onPressed: manager.cancel, child: const Text('Hentikan unduhan')),
              if (!manager.running && pending.isNotEmpty) TextButton(onPressed: manager.retry, child: const Text('Coba lagi')),
              const SizedBox(height: 12),
            ],
            for (final entry in comics.entries) Builder(builder: (context) {
              final ready = stored.where((c) => c.comicId == entry.key).length;
              final waiting = pending.where((c) => c.comicId == entry.key && !stored.any((saved) => saved.chapterId == c.chapterId)).length;
              return Card(child: ListTile(
                title: Text(entry.value.comicTitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SizedBox(height: 8),
                  Text('$ready chapter tersimpan${waiting > 0 ? ' · $waiting dalam antrean' : ''}'),
                  if (waiting > 0) ...[const SizedBox(height: 8), LinearProgressIndicator(value: ready / (ready + waiting))],
                ]),
                onTap: ready == 0 ? null : () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => DownloadedComicPage(comicId: entry.key, title: entry.value.comicTitle, manager: manager))),
              ));
            }),
          ]);
        },
      ),
    ));
  }
}

class DownloadedComicPage extends StatelessWidget {
  const DownloadedComicPage({super.key, required this.comicId, required this.title, required this.manager});
  final String comicId, title;
  final OfflineManager manager;

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
    body: AnimatedBuilder(animation: Listenable.merge([manager, readingChanges]), builder: (context, _) =>
      FutureBuilder<List<Object>>(future: Future.wait<Object>([manager.all(), ReadingStore.all()]), builder: (context, snapshot) {
        if (!snapshot.hasData) return const Center(child: MoraLoading());
        final chapters = (snapshot.data![0] as List<OfflineChapter>).where((item) => item.comicId == comicId).toList()
          ..sort((a, b) => b.number.compareTo(a.number));
        final record = (snapshot.data![1] as List<ReadingRecord>).where((item) => item.id == comicId).firstOrNull;
        if (chapters.isEmpty) return const Center(child: Text('Belum ada chapter yang diunduh.'));
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), itemCount: chapters.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(padding: const EdgeInsets.only(bottom: 12),
                child: Text('${chapters.length} chapter terunduh', style: Theme.of(context).textTheme.titleMedium));
            }
            final item = chapters[index - 1];
            final finished = record?.finished.contains(item.chapterId) == true;
            final progress = record?.chapterProgress[item.chapterId];
            return Card(child: ListTile(
              title: Text(item.chapterLabel, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: finished ? const Text('Selesai dibaca') : progress != null ? Text('Sedang dibaca · $progress%') : null,
              onTap: () => openDownloadedChapter(context, item),
              trailing: IconButton(tooltip: 'Hapus unduhan', icon: const Icon(Icons.delete_outline), onPressed: () async {
                final yes = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
                  title: const Text('Hapus unduhan?'), content: Text(item.chapterLabel), actions: [
                    TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
                    TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Hapus')),
                  ]));
                if (yes == true) await manager.remove(item);
              }),
            ));
          },
        );
      })),
  );
}

class LibrarySourceLabel extends StatelessWidget {
  const LibrarySourceLabel(this.source, {super.key});
  final String source;
  @override Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 4), padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: .55), borderRadius: BorderRadius.circular(6)),
    child: Text(source, maxLines: 1, style: Theme.of(context).textTheme.labelSmall),
  );
}

class ComicCover extends StatelessWidget {
  const ComicCover({super.key, required this.url, this.id, this.errorWidget});
  final String url;
  final String? id;
  final Widget? errorWidget;
  @override
  Widget build(BuildContext context) => id != null && isRemovedSource(id!)
      ? const ColoredBox(color: Color(0xff513a30), child: Icon(Icons.menu_book, color: Colors.white70))
      : url.startsWith('https://')
      ? CachedComicImage(url: url, errorWidget: errorWidget)
      : errorWidget ?? const ColoredBox(color: Color(0xff513a30));
}

class CoverHero extends StatefulWidget {
  const CoverHero({super.key, required this.cover, required this.child});
  final String cover;
  final Widget child;
  @override
  State<CoverHero> createState() => _CoverHeroState();
}

class _CoverHeroState extends State<CoverHero> {
  Color? dominant;
  @override
  void initState() {
    super.initState();
    loadColor();
  }

  @override
  void didUpdateWidget(CoverHero old) {
    super.didUpdateWidget(old);
    if (old.cover != widget.cover) loadColor();
  }

  Future<void> loadColor() async {
    final url = widget.cover;
    try {
      final uri = Uri.parse(url);
      final file = await KomoraCache.instance.get(
        uri,
        headers: comicImageHeaders(uri),
      );
      final codec = await ui.instantiateImageCodec(
        await file.readAsBytes(),
        targetWidth: 32,
        targetHeight: 32,
      );
      final frame = await codec.getNextFrame();
      final bytes = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      frame.image.dispose();
      codec.dispose();
      if (bytes == null) return;
      final data = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
      final counts = <int, int>{};
      for (var i = 0; i + 3 < data.length; i += 4) {
        if (data[i + 3] < 128) continue;
        final r = data[i] >> 5, g = data[i + 1] >> 5, b = data[i + 2] >> 5;
        final key = (r << 6) | (g << 3) | b;
        counts[key] = (counts[key] ?? 0) + 1;
      }
      if (counts.isEmpty || !mounted || url != widget.cover) return;
      final key = counts.entries
          .reduce((a, b) => a.value >= b.value ? a : b)
          .key;
      setState(
        () => dominant = Color.fromARGB(
          255,
          ((key >> 6) & 7) * 32 + 16,
          ((key >> 3) & 7) * 32 + 16,
          (key & 7) * 32 + 16,
        ),
      );
    } catch (_) {
      if (mounted && url == widget.cover) setState(() => dominant = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final tint = dominant ?? colors.primary;
    return ClipRRect(borderRadius: BorderRadius.circular(24), child: Stack(children: [
      Positioned.fill(child: ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: ComicCover(url: widget.cover))),
      Positioned.fill(child: ColoredBox(color: colors.surface.withValues(alpha: .82))),
      Container(
      width: double.infinity,
    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tint.withValues(alpha: .24),
            colors.surface.withValues(alpha: .70),
          ],
        ),
      ),
      child: widget.child,
    )]));
  }
}

class FloatingCover extends StatefulWidget {
  const FloatingCover({super.key, required this.url, this.id});
  final String url;
  final String? id;
  @override
  State<FloatingCover> createState() => _FloatingCoverState();
}

class _FloatingCoverState extends State<FloatingCover>
    with SingleTickerProviderStateMixin {
  late final AnimationController motion;
  bool motionEnabled = true;
  @override
  void initState() {
    super.initState();
    motion = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 7),
    );
    SharedPreferences.getInstance().then((prefs) {
      if (mounted) { motionEnabled = prefs.getBool('motion_enabled') ?? true; syncMotion(); }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    syncMotion();
  }

  void syncMotion() {
    if (MediaQuery.disableAnimationsOf(context) || !motionEnabled) {
      motion.stop();
    } else if (!motion.isAnimating) {
      motion.repeat();
    }
  }

  @override
  void dispose() {
    motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      AnimatedBuilder(
        animation: motion,
        builder: (context, child) => Transform.translate(
          offset: Offset(0, math.sin(motion.value * math.pi * 2) * 2),
          child: Transform.rotate(angle: math.sin(motion.value * math.pi * 2) * .022, child: child),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: 170,
            height: 238,
            child: ComicCover(url: widget.url, id: widget.id),
          ),
        ),
      ),
    ],
  );
}

class ExpandableSynopsis extends StatefulWidget {
  const ExpandableSynopsis({super.key, required this.text});
  final String text;
  @override
  State<ExpandableSynopsis> createState() => _ExpandableSynopsisState();
}

class _ExpandableSynopsisState extends State<ExpandableSynopsis> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(context).style;
      final painter = TextPainter(
        text: TextSpan(text: widget.text, style: style),
        textDirection: Directionality.of(context),
        maxLines: 4,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: constraints.maxWidth);
      final long = painter.didExceedMaxLines;
      painter.dispose();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.text,
            maxLines: expanded ? null : 4,
            overflow: expanded ? null : TextOverflow.ellipsis,
          ),
          if (long)
            TextButton(
              onPressed: () => setState(() => expanded = !expanded),
              child: Text(
                expanded ? 'Tampilkan lebih sedikit' : 'Baca selengkapnya',
              ),
            ),
        ],
      );
    },
  );
}

int readingPercentage(Set<String> finished, Set<String> available) =>
    available.isEmpty
    ? 0
    : (finished.intersection(available).length * 100 / available.length)
          .round();

class ChapterData {
  const ChapterData(this.id, this.number, this.title, {this.releaseDate, this.releaseText});
  final String id, title;
  final num number;
  final DateTime? releaseDate;
  final String? releaseText;
  factory ChapterData.fromJson(Map<String, dynamic> value) => ChapterData(
    value['chapter_id'] as String,
    value['chapter_number'] as num,
    value['chapter_title'] as String? ?? '',
    releaseDate: value['release_date'] is String ? DateTime.tryParse(value['release_date'] as String) : null,
  );
  String get label => id.startsWith(webtoonPrefix) ? (title.isEmpty ? 'Episode $number' : title) : 'Chapter $number${title.isEmpty ? '' : ' · $title'}';
}

class RecommendedComic {
  const RecommendedComic(this.id, this.title, this.cover, this.description);
  final String id, title, cover, description;
  factory RecommendedComic.fromJson(Map<String, dynamic> json) {
    final portrait = json['cover_portrait_url'] as String? ?? '';
    return RecommendedComic(json['manga_id'] as String? ?? '', json['title'] as String? ?? 'Tanpa judul',
      portrait.isNotEmpty ? portrait : (json['cover_image_url'] as String? ?? ''), json['description'] as String? ?? '');
  }
}

String? shinigamiStatus(int? status) => switch (status) { 1 => 'Ongoing', 2 => 'Complete', _ => null };
Color genreColor(String genre) {
  switch (canonicalGenre(genre)) {
    case 'action': return const Color(0xffb43d33);
    case 'fantasy': return const Color(0xff774cb2);
    case 'romance': return const Color(0xffb84176);
    case 'mystery': return const Color(0xff286b92);
    case 'comedy': return const Color(0xffa37300);
    case 'horror': return const Color(0xff5d405c);
    case 'adventure': return const Color(0xff36835f);
    case 'drama': return const Color(0xffa25632);
    case 'isekai': return const Color(0xff5e5bb0);
    case 'slice-of-life': return const Color(0xff5a8762);
    case 'martial-arts': return const Color(0xffa74830);
    case 'school-life': return const Color(0xff327d8d);
    case 'sci-fi': return const Color(0xff3260a2);
    case 'sports': return const Color(0xffa96222);
    case 'historical': return const Color(0xff846232);
    case 'supernatural': return const Color(0xff765d9c);
    default:
      var hash = 0;
      for (final unit in canonicalGenre(genre).codeUnits) { hash = (hash * 31 + unit) % 360; }
      return HSVColor.fromAHSV(1, hash.toDouble(), .53, .65).toColor();
  }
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
    Map<String, int>? chapterProgress,
  }) : chapterProgress = chapterProgress ?? {};
  final String id, title, cover, chapterId, chapterLabel;
  final int page;
  final Set<String> finished;
  final Map<String, int> chapterProgress;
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
    chapterProgress: (m['chapterProgress'] is Map ? (m['chapterProgress'] as Map).map((key, value) => MapEntry(key.toString(), value is int ? value.clamp(0, 100) : 0)) : <String, int>{}),
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'cover': cover,
    'chapterId': chapterId,
    'chapterLabel': chapterLabel,
    'page': page,
    'finished': finished.toList(),
    'chapterProgress': chapterProgress,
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

  static Future<void> restore(
    List<ReadingRecord> imported, {
    required bool replace,
  }) {
    final operation = _pending.then((_) async {
      final current = replace ? <ReadingRecord>[] : await all();
      final importedIds = imported.map((r) => r.id).toSet();
      final merged = [
        ...imported,
        ...current.where((r) => !importedIds.contains(r.id)),
      ];
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        key,
        jsonEncode(merged.map((r) => r.toJson()).toList()),
      );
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
    final file = await KomoraCache.instance.get(
      uri,
      ttl: const Duration(minutes: 15),
    );
    try {
      return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      await KomoraCache.instance.remove(uri);
      rethrow;
    }
  }

  Future<List<ChapterData>> list(String id) async {
    if (id.startsWith(webtoonPrefix)) {
      try {
        final online = (await Webtoon().chapters(id)).map((e) => ChapterData(e.id, e.number, e.title, releaseText: e.date)).toList();
        if (online.isNotEmpty) return online;
      } catch (_) {
        final local = (await OfflineManager.instance.all()).where((item) => item.comicId == id).toList()
          ..sort((a, b) => b.number.compareTo(a.number));
        if (local.isEmpty) rethrow;
        return local.map((item) => ChapterData(item.chapterId, item.number, item.chapterLabel)).toList();
      }
      final local = (await OfflineManager.instance.all()).where((item) => item.comicId == id).toList()
        ..sort((a, b) => b.number.compareTo(a.number));
      return local.map((item) => ChapterData(item.chapterId, item.number, item.chapterLabel)).toList();
    }
    if (isRemovedSource(id)) {
      final downloads = (await OfflineManager.instance.all()).where((item) => item.comicId == id).toList()
        ..sort((a, b) => b.number.compareTo(a.number));
      return downloads.map((item) => ChapterData(item.chapterId, item.number, '')).toList();
    }
    if (id.startsWith(komikindoPrefix)) {
      return (await KomikIndo().chapters(id))
          .map((e) => ChapterData(e.id, e.number, e.title, releaseDate: e.releaseDate, releaseText: e.releaseText))
          .toList();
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
    final local = await OfflineManager.instance.pages(id);
    if (local != null) return local;
    if (isRemovedSource(id)) throw const FormatException('Sumber ini sudah dihapus. Chapter tidak tersedia offline.');
    if (id.startsWith(webtoonPrefix)) return Webtoon().pages(id);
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
    this.chapterLoader,
    this.detailsLoader,
  });
  final String id, title, cover, description;
  @visibleForTesting
  final Future<List<ChapterData>> Function(String id)? chapterLoader;
  @visibleForTesting
  final Future<Map<String, dynamic>> Function(String id)? detailsLoader;
  @override
  State<ChapterListPage> createState() => _ChapterListPageState();
}

class _ChapterListPageState extends State<ChapterListPage> {
  final api = ChapterApi();
  final downloadSourceKey = GlobalKey();
  final downloadTargetKey = GlobalKey();

  void animateDownload() {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final overlay = Overlay.of(context);
    final overlayBox = overlay.context.findRenderObject() as RenderBox?;
    final source = downloadSourceKey.currentContext?.findRenderObject() as RenderBox?;
    final target = downloadTargetKey.currentContext?.findRenderObject() as RenderBox?;
    if (overlayBox == null || source == null || target == null || !source.attached || !target.attached) return;
    final from = overlayBox.globalToLocal(source.localToGlobal(source.size.center(Offset.zero)));
    final to = overlayBox.globalToLocal(target.localToGlobal(target.size.center(Offset.zero)));
    late OverlayEntry entry;
    entry = OverlayEntry(builder: (_) => TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 650), curve: Curves.easeInOutCubic,
      onEnd: () => entry.remove(),
      builder: (context, value, _) {
        final position = Offset.lerp(from, to, value)!;
        return Positioned(left: position.dx - 22, top: position.dy - 22, child: IgnorePointer(child: Transform.scale(
          scale: 1 - .45 * value, child: Material(elevation: 8, color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(12), child: const SizedBox(width: 44, height: 44, child: Icon(Icons.inventory_2_rounded))),
        )));
      },
    ));
    overlay.insert(entry);
  }
  late Future<List<ChapterData>> chapters;
  late Future<Map<String, dynamic>> details;
  late Future<List<RecommendedComic>> similar;
  late Future<List<ReadingRecord>> readingRecords;
  bool favorite = false;
  bool favoriteBusy = true;
  @override
  void initState() {
    super.initState();
    chapters = loadChapters();
    readingRecords = ReadingStore.all();
    readingChanges.addListener(refreshReading);
    details =
        (widget.detailsLoader?.call(widget.id) ?? (isRemovedSource(widget.id) ? Future.value(<String, dynamic>{}) : widget.id.startsWith(webtoonPrefix)
                ? Webtoon().details(widget.id) : widget.id.startsWith(komikindoPrefix)
                ? KomikIndo().details(widget.id)
                : api.request('/v1/manga/detail/${widget.id}')))
            .catchError((_) => <String, dynamic>{});
    similar = loadSimilar();
    FavoriteStore.all().then((items) {
      if (mounted) {
        setState(() {
          favorite = items.any((item) => item.id == widget.id);
          favoriteBusy = false;
        });
      }
    });
  }

  Future<List<ChapterData>> loadChapters() => widget.chapterLoader?.call(widget.id) ?? api.list(widget.id);
  void refreshReading() { if (mounted) setState(() { readingRecords = ReadingStore.all(); }); }
  @override void dispose() { readingChanges.removeListener(refreshReading); super.dispose(); }

  Future<List<RecommendedComic>> loadSimilar() async {
    if (isRemovedSource(widget.id) || widget.id.startsWith(webtoonPrefix)) return [];
    if (widget.id.startsWith(komikindoPrefix)) {
      return (await KomikIndo().similar(widget.id)).where((item) => item.id != widget.id).take(10)
          .map((item) => RecommendedComic(item.id, item.title, item.cover, '')).toList();
    }
    final response = await api.request('/v1/manga/${widget.id}/similar');
    final data = response['data'] as Map<String, dynamic>?;
    return (data?['mangas'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>()
        .map(RecommendedComic.fromJson).where((item) => item.id.isNotEmpty && item.id != widget.id).take(10).toList();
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
      chapterProgress: {...?previous?.chapterProgress, chapter.id: previous?.chapterProgress[chapter.id] ?? 0},
    );
    await ReadingStore.save(record);
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/reader'),
        builder: (_) => ChapterReaderPage(record: record, openedFromDetails: true),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> downloadOptions(
    List<ChapterData> items,
    ReadingRecord? record,
  ) async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Semua yang belum dibaca'),
              onTap: () => Navigator.pop(context, 0),
            ),
            ListTile(
              title: const Text('Semua chapter'),
              onTap: () => Navigator.pop(context, 1),
            ),
            ListTile(
              title: const Text('Pilih chapter sendiri'),
              onTap: () => Navigator.pop(context, 2),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    var selected = choice == 0
        ? items
              .where((c) => !(record?.finished.contains(c.id) ?? false))
              .toList()
        : List<ChapterData>.of(items);
    if (choice == 2) {
      final chosen = <String>{};
      final count = TextEditingController();
      final result = await showDialog<List<ChapterData>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, update) => AlertDialog(
            title: Text('Pilih chapter (${chosen.length})'),
            content: SizedBox(
              width: double.maxFinite,
              height: 400,
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: count,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Jumlah dari chapter terlama',
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          final n = int.tryParse(count.text) ?? 0;
                          update(() {
                            chosen
                              ..clear()
                              ..addAll(
                                items.reversed
                                    .take(n.clamp(0, items.length))
                                    .map((c) => c.id),
                              );
                          });
                        },
                        child: const Text('Pilih'),
                      ),
                    ],
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (context, i) => CheckboxListTile(
                        value: chosen.contains(items[i].id),
                        title: Text(items[i].label),
                        onChanged: (value) => update(() {
                          if (value == true) {
                            chosen.add(items[i].id);
                          } else {
                            chosen.remove(items[i].id);
                          }
                        }),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: chosen.isEmpty
                    ? null
                    : () => Navigator.pop(
                        context,
                        items.where((c) => chosen.contains(c.id)).toList(),
                      ),
                child: const Text('Unduh'),
              ),
            ],
          ),
        ),
      );
      count.dispose();
      if (result == null || !mounted) return;
      selected = result;
    }
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak ada chapter untuk diunduh.')),
      );
      return;
    }
    final downloads = selected.reversed
        .map(
          (c) => OfflineChapter(
            comicId: widget.id,
            comicTitle: widget.title,
            cover: widget.cover,
            description: widget.description,
            chapterId: c.id,
            chapterLabel: c.label,
            number: c.number,
          ),
        )
        .toList();
    unawaited(OfflineManager.instance.start(downloads));
    if (!mounted) return;
    animateDownload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Detail Komik', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -0.3)), actions: [DownloadProgressButton(key: downloadTargetKey)]),
    body: FutureBuilder<List<ChapterData>>(
      future: chapters,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: MoraLoading());
        }
        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/mora_gagal_memuat.webp', height: 100, semanticLabel: 'Mora'),
                const Text('Daftar chapter tidak dapat dimuat.'),
                TextButton(
                  onPressed: () =>
                      setState(() { chapters = loadChapters(); }),
                  child: const Text('Coba lagi'),
                ),
              ],
            ),
          );
        }
        final items = snapshot.data ?? [];
        return FutureBuilder<List<ReadingRecord>>(
            future: readingRecords,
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
                    child: CustomScrollView(
                      key: const ValueKey('chapter-detail-scroll'),
                      slivers: [
                        SliverPadding(padding: const EdgeInsets.fromLTRB(20, 12, 20, 0), sliver: SliverToBoxAdapter(child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                        CoverHero(
                          cover: isRemovedSource(widget.id) ? '' : widget.cover,
                          child: Column(
                            children: [
                              FloatingCover(url: widget.cover, id: widget.id),
                              const SizedBox(height: 12),
                              Text(
                                widget.title,
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 10),
                              FutureBuilder<Map<String, dynamic>>(
                                future: details,
                                builder: (context, data) {
                                  final json =
                                      data.data?['data']
                                          as Map<String, dynamic>?;
                                  final rating = json?['user_rate'];
                                  final rawStatus = json?['status'];
                                  final status = json?['status_label'] as String? ?? shinigamiStatus(rawStatus is int ? rawStatus : null) ?? 'Status belum diketahui';
                                  final formats = ((json?['taxonomy'] as Map<String, dynamic>?)?['Format'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>().map((e) => e['name']).whereType<String>();
                                  final format = json?['format_label'] as String? ?? formats.where((name) => ['manga', 'manhwa', 'manhua'].contains(name.toLowerCase())).firstOrNull;
                                  return Wrap(spacing: 6, runSpacing: 4, alignment: WrapAlignment.center, children: [
                                    Chip(label: Text(comicSource(widget.id)), backgroundColor: const Color(0xff256151), labelStyle: const TextStyle(color: Colors.white)),
                                    if (format != null) Chip(label: Text('${format[0].toUpperCase()}${format.substring(1).toLowerCase()}'), avatar: const Icon(Icons.menu_book, size: 16)),
                                    Chip(label: Text('${items.length} chapter')),
                                    Chip(label: Text(status), backgroundColor: status == 'Ongoing' ? const Color(0xff256143) : status == 'Complete' ? const Color(0xff34577a) : null, labelStyle: status == 'Ongoing' || status == 'Complete' ? const TextStyle(color: Colors.white) : null),
                                    if (rating is num && rating > 0 && rating <= 10) Chip(label: Text('★ $rating'), labelStyle: const TextStyle(color: Color(0xffd4a329))),
                                  ]);
                                },
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  OutlinedButton.icon(
                                    onPressed: favoriteBusy
                                        ? null
                                        : toggleFavorite,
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
                                   FilledButton.tonalIcon(
                                     key: downloadSourceKey,
                                      onPressed:
                                          isRemovedSource(widget.id) || items.isEmpty
                                        ? null
                                        : () => downloadOptions(items, record),
                                    icon: const Icon(Icons.download),
                                    label: const Text('Unduh'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (isRemovedSource(widget.id)) const Padding(
                          padding: EdgeInsets.only(top: 16),
                          child: Text('Sumber ini telah dihapus. Hanya chapter yang sudah diunduh yang dapat dibaca.'),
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
                                    ActionChip(
                                      label: Text(genre),
                                      backgroundColor: genreColor(genre).withValues(alpha: Theme.of(context).brightness == Brightness.dark ? .28 : .16),
                                      onPressed: () =>
                                          openExploreGenre(context, genre),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        FutureBuilder<Map<String, dynamic>>(
                          future: details,
                          builder: (context, data) {
                            final info =
                                data.data?['data'] as Map<String, dynamic>?;
                            final description = widget.description.isNotEmpty
                                ? widget.description
                                : (info?['description'] as String? ?? '');
                            return ExpandableSynopsis(
                              text: description.isEmpty
                                  ? 'Sinopsis belum tersedia.'
                                  : description,
                            );
                          },
                        ),
                        FutureBuilder<List<RecommendedComic>>(future: similar, builder: (context, data) {
                          if (data.connectionState != ConnectionState.done) return const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: LinearProgressIndicator());
                          if (data.hasError) { return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Text('Komik serupa belum dapat dimuat.'),
                            TextButton(onPressed: () => setState(() => similar = loadSimilar()), child: const Text('Coba lagi')),
                          ]); }
                          if (data.data == null || data.data!.isEmpty) return const SizedBox.shrink();
                          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const SizedBox(height: 24), Text('Komik Serupa', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 12), SizedBox(height: 158 + MediaQuery.textScalerOf(context).scale(48), child: ListView.separated(scrollDirection: Axis.horizontal,
                              itemCount: data.data!.length, separatorBuilder: (_, _) => const SizedBox(width: 12),
                              itemBuilder: (context, i) { final item = data.data![i]; return SizedBox(width: 110, child: InkWell(
                                onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ChapterListPage(id: item.id, title: item.title, cover: item.cover, description: item.description))),
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [ClipRRect(borderRadius: BorderRadius.circular(10),
                                  child: SizedBox(width: 110, height: 150, child: ComicCover(url: item.cover))), const SizedBox(height: 4),
                                  SizedBox(height: MediaQuery.textScalerOf(context).scale(32), child: Text(item.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.2))), Text(item.id.startsWith(komikindoPrefix) ? 'KomikIndo' : 'Shinigami', maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall)]))); })),
                          ]);
                        }),
                        const SizedBox(height: 28),
                        Text(
                          'Daftar chapter',
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        if (items.isEmpty) const Text('Belum ada chapter.'),
                          ],
                        ))),
                        SliverPadding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), sliver: SliverList(
                          delegate: SliverChildBuilderDelegate((context, index) {
                            final chapter = items[index];
                            return ChapterTile(
                              key: ValueKey(chapter.id),
                              chapter: chapter,
                              finished: record?.finished.contains(chapter.id) == true,
                              progress: record?.chapterProgress[chapter.id] ?? (record?.chapterId == chapter.id ? 0 : null),
                              onTap: () => open(chapter),
                            );
                          }, childCount: items.length),
                        )),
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
        );
      },
    ),
  );
}

class ChapterTile extends StatelessWidget {
  const ChapterTile({
    super.key,
    required this.chapter,
    required this.finished,
    required this.onTap,
    this.progress,
  });
  final ChapterData chapter;
  final bool finished;
  final int? progress;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final releaseLabel = chapter.releaseDate != null ? formatChapterDate(chapter.releaseDate!) : chapter.releaseText;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: finished || progress != null
              ? colors.outlineVariant
              : colors.primary.withValues(alpha: .75),
        ),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14),
        title: Text(
          chapter.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: finished || progress != null ? colors.onSurfaceVariant : colors.primary,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: finished ? const Text('Selesai dibaca') : progress == null ? null : Text('Sedang dibaca · $progress%'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (releaseLabel != null && releaseLabel.isNotEmpty) ...[
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 140), child: Text(releaseLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant))),
            const SizedBox(width: 4),
          ],
          const Icon(Icons.chevron_right),
        ]),
        onTap: onTap,
      ),
    );
  }
}

String formatChapterDate(DateTime date) {
  final local = date.toLocal();
  const days = ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'];
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'];
  return '${days[local.weekday - 1]}, ${local.day} ${months[local.month - 1]} ${local.year}';
}

class ChapterReaderPage extends StatefulWidget {
  const ChapterReaderPage({super.key, required this.record, this.openedFromDetails = false});
  final ReadingRecord record;
  final bool openedFromDetails;
  @override
  State<ChapterReaderPage> createState() => _ChapterReaderPageState();
}

class _ChapterReaderPageState extends State<ChapterReaderPage> {
  late Future<List<Uri>> pages;
  late int page;
  late ReadingRecord record;
  List<ChapterData> chapterList = [];
  late Future<List<ChapterData>> chapterListFuture;
  int readerGeneration = 0;
  bool chapterListFailed = false;
  Timer? progressSaveTimer;
  final chapterCache = ChapterCacheSession();
  void openComicDetails() {
    if (widget.openedFromDetails) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => ChapterListPage(
        id: record.id, title: record.title, cover: record.cover, description: '',
      )));
    }
  }
  @override
  void initState() {
    super.initState();
    record = widget.record;
    unawaited(NewChapterStore.markOpened(record.id, record.chapterId));
    page = record.page;
    pages = ChapterApi().pages(record.chapterId);
    chapterListFuture = ChapterApi().list(record.id);
    chapterListFuture
        .then((items) {
          if (mounted) setState(() => chapterList = items);
        })
        .catchError((_) {
          chapterListFailed = true;
        });
  }

  Future<void> goToChapter(ChapterData chapter) async {
    unawaited(NewChapterStore.markOpened(record.id, chapter.id));
    if (progressSaveTimer?.isActive == true) { progressSaveTimer?.cancel(); save(); }
    final next = ReadingRecord(
      id: record.id,
      title: record.title,
      cover: record.cover,
      chapterId: chapter.id,
      chapterLabel: chapter.label,
      page: 0,
      finished: {...record.finished},
      chapterProgress: {...record.chapterProgress, chapter.id: record.chapterProgress[chapter.id] ?? 0},
    );
    await ReadingStore.save(next);
    if (!mounted) return;
    setState(() {
      record = next;
      page = 0;
      readerGeneration++;
      pages = ChapterApi().pages(next.chapterId);
    });
  }

  Future<void> save({bool finish = false}) {
    final r = record;
    if (finish) r.finished.add(r.chapterId);
    final done = {...r.finished};
    return ReadingStore.save(
      ReadingRecord(
        id: r.id,
        title: r.title,
        cover: r.cover,
        chapterId: r.chapterId,
        chapterLabel: r.chapterLabel,
        page: page,
        finished: done,
        chapterProgress: {...r.chapterProgress},
      ),
    );
  }

  @override void dispose() {
    if (progressSaveTimer?.isActive == true) { progressSaveTimer?.cancel(); save(); }
    chapterCache.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Uri>>(
    future: pages,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return Scaffold(
          appBar: AppBar(leading: IconButton(onPressed: openComicDetails, tooltip: 'Detail komik', icon: const Icon(Icons.arrow_back)), title: Text(record.chapterLabel)),
          body: const Center(child: MoraLoading()),
        );
      }
      if (snapshot.hasError) {
        return Scaffold(
          appBar: AppBar(leading: IconButton(onPressed: openComicDetails, tooltip: 'Detail komik', icon: const Icon(Icons.arrow_back)), title: Text(record.chapterLabel)),
          body: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/mora_gagal_memuat.webp', height: 110, semanticLabel: 'Mora'),
              TextButton(
              onPressed: () =>
                  setState(() => pages = ChapterApi().pages(record.chapterId)),
              child: const Text('Gagal memuat chapter. Coba lagi'),
              ),
            ]),
          ),
        );
      }
      final chapterIndex = chapterList.indexWhere(
        (chapter) => chapter.id == record.chapterId,
      );
      return ComicReader(
        key: ValueKey(readerGeneration),
        title: record.chapterLabel,
        chapterId: record.chapterId,
        pages: snapshot.data ?? [],
        initialPage: page,
        cacheSession: chapterCache,
        onOpenComic: openComicDetails,
        onChapterPosition: (chapter, value) {
          if (record.chapterId != chapter.id) unawaited(NewChapterStore.markOpened(record.id, chapter.id));
          page = value;
          record = ReadingRecord(
            id: record.id,
            title: record.title,
            cover: record.cover,
            chapterId: chapter.id,
            chapterLabel: chapter.title,
            page: value,
            finished: {...record.finished},
            chapterProgress: {...record.chapterProgress, chapter.id: record.finished.contains(chapter.id) ? 100 : ((value / chapter.pages.length) * 100).floor().clamp(0, 99)},
          );
          save();
          if (mounted) setState(() {});
        },
        onChapterFinished: (chapter) {
          record.finished.add(chapter.id);
          record.chapterProgress[chapter.id] = 100;
          unawaited(save().then((_) => chapterCache.markFinished(chapter.id)).catchError((_) {}));
        },
        onChapterProgress: (chapter, percent) {
          if (record.finished.contains(chapter.id) || record.chapterId != chapter.id || record.chapterProgress[chapter.id] == percent) return;
          record.chapterProgress[chapter.id] = percent;
          progressSaveTimer?.cancel();
          progressSaveTimer = Timer(const Duration(milliseconds: 400), save);
        },
        loadNextChapter: (currentId) async {
          if (chapterListFailed) {
            chapterListFailed = false;
            chapterListFuture = ChapterApi().list(record.id);
          }
          late List<ChapterData> all;
          try {
            all = await chapterListFuture;
          } catch (_) {
            chapterListFailed = true;
            rethrow;
          }
          if (mounted && chapterList != all) {
            setState(() => chapterList = all);
          }
          final index = all.indexWhere((chapter) => chapter.id == currentId);
          if (index <= 0) return null;
          final next = all[index - 1];
          return ReaderChapter(
            id: next.id,
            title: next.label,
            pages: await ChapterApi().pages(next.id),
          );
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
