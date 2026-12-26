import 'dart:async';
import 'package:flutter/foundation.dart' show setEquals;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'cache.dart';
import 'chapter_cache.dart';
import 'mora_loading.dart';

enum ReadingDirection { vertical, leftToRight, rightToLeft }

class ReaderChapter {
  const ReaderChapter({required this.id, required this.title, required this.pages});
  final String id, title;
  final List<Uri> pages;
}

class ComicReader extends StatefulWidget {
  const ComicReader({super.key, required this.title, required this.pages,
    this.chapterId = '', this.initialPage = 0, this.onPageChanged, this.onFinish,
    this.onPreviousChapter, this.onNextChapter, this.loadNextChapter, this.onOpenComic,
    this.onChapterPosition, this.onChapterFinished, this.onChapterProgress, this.pageBuilder, this.cacheSession});
  final String title, chapterId;
  final List<Uri> pages;
  final int initialPage;
  final ValueChanged<int>? onPageChanged;
  final VoidCallback? onFinish, onPreviousChapter, onNextChapter, onOpenComic;
  final Future<ReaderChapter?> Function(String chapterId)? loadNextChapter;
  final void Function(ReaderChapter chapter, int page)? onChapterPosition;
  final void Function(ReaderChapter chapter)? onChapterFinished;
  final void Function(ReaderChapter chapter, int percent)? onChapterProgress;
  final ChapterCacheSession? cacheSession;
  @visibleForTesting
  final Widget Function(Uri uri, VoidCallback onLoaded)? pageBuilder;
  @override State<ComicReader> createState() => _ComicReaderState();
}

class _ComicReaderState extends State<ComicReader> {
  ReadingDirection direction = ReadingDirection.vertical;
  late int current;
  late PageController pageController;
  final scrollController = ScrollController();
  final Map<String, GlobalKey> pageKeys = {};
  final Set<String> lastLoaded = {}, completed = {};
  final Set<String> loadedPages = {};
  final Set<String> activePages = {}, readyPages = {};
  final Map<String, double> pageHeights = {};
  Timer? windowTimer, positionTimer;
  late final List<ReaderChapter> chapters;
  int currentChapter = 0;
  bool needsRestore = true, controls = false, loadingNext = false, noNext = false, nextError = false;
  bool restoring = false;
  bool locked = false;
  final Map<int, Offset> pointers = {};
  double? initialPinchDistance;
  String? lockNotice;
  Timer? lockNoticeTimer;
  String? notice;
  Timer? noticeTimer;
  final Object _cacheOwner = Object();

  String pageKey(int chapter, int page) => '${chapters[chapter].id}:$page';
  @override void initState() {
    super.initState();
    chapters = [ReaderChapter(id: widget.chapterId, title: widget.title, pages: widget.pages)];
    current = widget.pages.isEmpty ? 0 : widget.initialPage.clamp(0, widget.pages.length - 1);
    for (var i = (current - 2).clamp(0, widget.pages.length); i < widget.pages.length && i <= current + 5; i++) {
      activePages.add(pageKey(0, i));
    }
    widget.cacheSession?.attach(_cacheOwner, widget.chapterId, widget.pages);
    widget.cacheSession?.setActive(_cacheOwner, [for (var i = 0; i < widget.pages.length; i++) if (activePages.contains(pageKey(0, i))) widget.pages[i]]);
    restoring = current > 0;
    pageController = PageController(initialPage: current);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }
  @override void dispose() {
    widget.cacheSession?.detach(_cacheOwner);
    noticeTimer?.cancel();
    lockNoticeTimer?.cancel();
    windowTimer?.cancel();
    positionTimer?.cancel();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    pageController.dispose(); scrollController.dispose(); super.dispose();
  }
  void showChapter(ReaderChapter chapter) {
    final number = RegExp(r'chapter\s*(\d+(?:\.\d+)?)', caseSensitive: false).firstMatch(chapter.title)?.group(1) ?? chapter.title;
    noticeTimer?.cancel();
    setState(() => notice = number);
    noticeTimer = Timer(const Duration(seconds: 1), () { if (mounted) setState(() => notice = null); });
  }
  void markFinished(ReaderChapter chapter) {
    if (!lastLoaded.contains(chapter.id) || !completed.add(chapter.id)) return;
    widget.onChapterFinished?.call(chapter);
    if (chapter.id == widget.chapterId) widget.onFinish?.call();
  }
  void pageLoaded(int chapter, int page) {
    final segment = chapters[chapter];
    final key = pageKey(chapter, page);
    loadedPages.add(key);
    final wasReady = readyPages.contains(key);
    readyPages.add(key);
    if (!wasReady && pageHeights.containsKey(key) && mounted) setState(() {});
    schedulePageWindow();
    if (restoring) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !restoring) return;
        final target = pageKeys[pageKey(currentChapter, current)]?.currentContext;
        if (target != null && readyPages.contains(pageKey(currentChapter, current))) {
          Scrollable.ensureVisible(target, duration: Duration.zero);
          restoring = false;
        }
      });
    }
    if (page != segment.pages.length - 1 || !lastLoaded.add(segment.id)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (direction == ReadingDirection.vertical) { updateVerticalPosition(); }
      else if (chapter == currentChapter && current == segment.pages.length - 1) { markFinished(segment); }
    });
  }
  void schedulePageWindow() {
    if (windowTimer?.isActive == true) return;
    windowTimer = Timer(const Duration(milliseconds: 80), () {
      if (!mounted || direction != ReadingDirection.vertical || !scrollController.hasClients) return;
      final viewport = context.findRenderObject();
      if (viewport is! RenderBox) return;
      final top = viewport.localToGlobal(Offset.zero).dy;
      final bottom = top + viewport.size.height;
      final keys = <String>[];
      final pageUris = <Uri>[];
      final chapterIndices = <int>[];
      var first = -1, last = -1;
      for (var c = 0; c < chapters.length; c++) {
        for (var p = 0; p < chapters[c].pages.length; p++) {
          final key = pageKey(c, p);
          keys.add(key);
          pageUris.add(chapters[c].pages[p]);
          chapterIndices.add(c);
          final box = pageKeys[key]?.currentContext?.findRenderObject();
          if (box is! RenderBox || !box.attached || !box.hasSize) continue;
          if (readyPages.contains(key) && box.size.height > 0) pageHeights[key] = box.size.height;
          final y = box.localToGlobal(Offset.zero).dy;
          if (y < bottom && y + box.size.height > top) {
            if (first < 0) first = keys.length - 1;
            last = keys.length - 1;
          }
        }
      }
      if (first < 0) return;
      final start = (first - 2).clamp(0, keys.length);
      // Keep a few more upcoming pages ready so a fast offline scroll does not
      // repeatedly wait for the next image to be decoded at the viewport edge.
      final end = (last + 6).clamp(0, keys.length);
      final next = <String>{
        for (var i = start; i < end; i++)
          if (chapterIndices[i] >= currentChapter - 1 || (i >= first && i <= last)) keys[i],
      };
      if (restoring) next.add(pageKey(currentChapter, current));
      if (setEquals(next, activePages)) return;
      widget.cacheSession?.setActive(_cacheOwner, [
        for (var i = start; i < end; i++) if (next.contains(keys[i])) pageUris[i],
        if (restoring) chapters[currentChapter].pages[current],
      ]);
      readyPages.removeWhere((key) => !next.contains(key));
      setState(() { activePages..clear()..addAll(next); });
    });
  }
  void schedulePositionUpdate() {
    if (positionTimer?.isActive == true) return;
    positionTimer = Timer(const Duration(milliseconds: 80), () {
      if (mounted) updateVerticalPosition();
    });
  }
  void updateVerticalPosition() {
    if (direction != ReadingDirection.vertical || !scrollController.hasClients || restoring) return;
    final viewport = context.findRenderObject();
    if (viewport is! RenderBox) return;
    final cutoff = viewport.localToGlobal(Offset.zero).dy + 160;
    int? foundChapter, foundPage;
    chaptersLoop: for (var c = 0; c < chapters.length; c++) {
      for (var p = 0; p < chapters[c].pages.length; p++) {
        final box = pageKeys[pageKey(c, p)]?.currentContext?.findRenderObject();
        if (box is RenderBox && box.attached) {
          if (box.localToGlobal(Offset.zero).dy > cutoff) break chaptersLoop;
          foundChapter = c; foundPage = p;
        }
      }
    }
    if (foundChapter == null || foundPage == null) return;
    final oldChapter = currentChapter, oldPage = current;
    if (oldChapter != foundChapter || oldPage != foundPage) {
      if (foundChapter > oldChapter) { for (var c = oldChapter; c < foundChapter; c++) { markFinished(chapters[c]); } }
      setState(() { currentChapter = foundChapter!; current = foundPage!; });
      final segment = chapters[foundChapter];
      widget.cacheSession?.visit(segment.id, segment.pages,
        previousChapterId: foundChapter > 0 ? chapters[foundChapter - 1].id : null);
      schedulePageWindow();
      widget.onChapterPosition?.call(segment, foundPage);
      if (segment.id == widget.chapterId) widget.onPageChanged?.call(foundPage);
      if (oldChapter != foundChapter || (foundPage == segment.pages.length - 1 && oldPage != foundPage)) showChapter(segment);
    }
    final currentBox = pageKeys[pageKey(foundChapter, foundPage)]?.currentContext?.findRenderObject();
    if (currentBox is RenderBox && currentBox.attached && currentBox.size.height > 0) {
      final offset = (cutoff - currentBox.localToGlobal(Offset.zero).dy) / currentBox.size.height;
      final fraction = (foundPage + offset.clamp(0.0, 1.0)) / chapters[foundChapter].pages.length;
      widget.onChapterProgress?.call(chapters[foundChapter], (fraction * 100).floor().clamp(0, 99));
    }
    if (noNext && currentChapter == chapters.length - 1 && scrollController.position.extentAfter <= 24) markFinished(chapters.last);
    if (!loadingNext && !noNext && !nextError && scrollController.position.extentAfter < MediaQuery.sizeOf(context).height * 2) loadNext();
  }
  Future<void> loadNext() async {
    if (loadingNext || noNext || widget.loadNextChapter == null) return;
    setState(() { loadingNext = true; nextError = false; });
    try {
      final next = await widget.loadNextChapter!(chapters.last.id);
      if (!mounted) return;
      setState(() {
        if (next == null) { noNext = true; }
        else if (next.pages.isEmpty || chapters.any((c) => c.id == next.id)) { nextError = true; }
        else { chapters.add(next); widget.cacheSession?.register(next.id, next.pages); }
      });
      schedulePageWindow();
      if (noNext) updateVerticalPosition();
    } catch (_) { if (mounted) setState(() => nextError = true); }
    finally { if (mounted) setState(() => loadingNext = false); }
  }
  void restoreVertical() {
    if (!needsRestore || direction != ReadingDirection.vertical || widget.pages.isEmpty) return;
    needsRestore = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = pageKeys[pageKey(currentChapter, current)]?.currentContext;
      if (target != null) Scrollable.ensureVisible(target, duration: Duration.zero);
      schedulePageWindow();
    });
  }
  void changeDirection(ReadingDirection value) {
    if (direction == value) return;
    widget.cacheSession?.setScrolling(_cacheOwner, false);
    setState(() {
      direction = value;
      if (value == ReadingDirection.vertical) { needsRestore = true; restoring = current > 0; }
      else { pageController.dispose(); pageController = PageController(initialPage: current); }
    });
  }
  void showLockNotice(String message) {
    lockNoticeTimer?.cancel();
    setState(() => lockNotice = message);
    lockNoticeTimer = Timer(const Duration(seconds: 3), () { if (mounted) setState(() => lockNotice = null); });
  }
  void lockReader() {
    setState(() { locked = true; controls = false; pointers.clear(); initialPinchDistance = null; });
    showLockNotice('Reader terkunci. Cubit layar untuk membuka kunci.');
  }
  void pointerDown(PointerDownEvent event) {
    if (!locked) return;
    pointers[event.pointer] = event.position;
    if (pointers.length == 2) initialPinchDistance = (pointers.values.first - pointers.values.last).distance;
  }
  void pointerMove(PointerMoveEvent event) {
    if (!locked || !pointers.containsKey(event.pointer)) return;
    pointers[event.pointer] = event.position;
    if (pointers.length != 2 || initialPinchDistance == null) return;
    final distance = (pointers.values.first - pointers.values.last).distance;
    if (initialPinchDistance! - distance >= 40 && distance <= initialPinchDistance! * .72) {
      setState(() { locked = false; controls = false; pointers.clear(); initialPinchDistance = null; });
      showLockNotice('Kunci dibuka');
    }
  }
  void pointerUp(PointerEvent event) {
    pointers.remove(event.pointer);
    if (pointers.length < 2) initialPinchDistance = null;
  }
  Widget animatedBar({required bool top, required Widget child}) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return IgnorePointer(ignoring: !controls, child: AnimatedSwitcher(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 300),
      reverseDuration: reduced ? Duration.zero : const Duration(milliseconds: 200),
      transitionBuilder: (child, animation) => FadeTransition(opacity: animation,
        child: SlideTransition(position: Tween<Offset>(begin: Offset(0, top ? -.3 : .3), end: Offset.zero)
          .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutBack, reverseCurve: Curves.easeIn)), child: child)),
      child: controls ? child : const SizedBox.shrink(key: ValueKey('hidden')),
    ));
  }
  Widget makePage(int c, int p) {
    final uri = chapters[c].pages[p];
    void loaded() => pageLoaded(c, p);
    return KeyedSubtree(key: pageKeys.putIfAbsent(pageKey(c, p), GlobalKey.new),
      child: widget.pageBuilder?.call(uri, loaded) ?? ComicPage(uri: uri, number: p + 1, onLoaded: loaded));
  }
  Widget makeVerticalPage(int c, int p) {
    final key = pageKey(c, p);
    final globalKey = pageKeys.putIfAbsent(key, GlobalKey.new);
    return KeyedSubtree(key: globalKey, child: activePages.contains(key)
      ? SizedBox(height: readyPages.contains(key) ? null : pageHeights[key], child:
          widget.pageBuilder?.call(chapters[c].pages[p], () => pageLoaded(c, p)) ??
          ComicPage(uri: chapters[c].pages[p], number: p + 1, onLoaded: () => pageLoaded(c, p)))
      : SizedBox(height: pageHeights[key] ?? 180, width: double.infinity));
  }
  @override Widget build(BuildContext context) {
    restoreVertical(); final segment = chapters[currentChapter];
    return Scaffold(backgroundColor: Colors.black, body: Stack(children: [
      Positioned.fill(child: Listener(onPointerDown: pointerDown, onPointerMove: pointerMove, onPointerUp: pointerUp, onPointerCancel: pointerUp,
        child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () { if (!locked) setState(() => controls = !controls); },
        child: segment.pages.isEmpty ? const Center(child: Text('Tidak ada halaman untuk chapter ini.', style: TextStyle(color: Colors.white)))
        : direction == ReadingDirection.vertical
        ? NotificationListener<ScrollNotification>(onNotification: (n) {
            if (n is ScrollStartNotification) widget.cacheSession?.setScrolling(_cacheOwner, true);
            if (n is ScrollEndNotification) widget.cacheSession?.setScrolling(_cacheOwner, false);
            if (n is UserScrollNotification && n.direction != ScrollDirection.idle) restoring = false;
            if (n is ScrollUpdateNotification) { schedulePositionUpdate(); schedulePageWindow(); }
            if (n is ScrollEndNotification) { positionTimer?.cancel(); updateVerticalPosition(); schedulePageWindow(); }
            return false; },
          child: SingleChildScrollView(controller: scrollController, child: Column(children: [
            for (var c = 0; c < chapters.length; c++) for (var p = 0; p < chapters[c].pages.length; p++) makeVerticalPage(c, p),
            if (loadingNext) const Padding(padding: EdgeInsets.all(24), child: MoraLoading(size: 55, color: Colors.white)),
            if (nextError) Padding(padding: const EdgeInsets.all(24), child: TextButton(onPressed: loadNext, child: const Text('Chapter berikutnya gagal dimuat. Coba lagi'))),
            if (noNext) const Padding(padding: EdgeInsets.all(24), child: Text('Belum ada chapter berikutnya.', style: TextStyle(color: Colors.white))),
          ])))
        : PageView.builder(controller: pageController, reverse: direction == ReadingDirection.rightToLeft,
          itemCount: segment.pages.length, onPageChanged: (value) { setState(() => current = value); widget.onChapterPosition?.call(segment, value); widget.onChapterProgress?.call(segment, ((value / segment.pages.length) * 100).floor()); if (segment.id == widget.chapterId) widget.onPageChanged?.call(value); if (value == segment.pages.length - 1) { showChapter(segment); markFinished(segment); } },
          itemBuilder: (_, p) => InteractiveViewer(scaleEnabled: !locked, child: Center(child: makePage(currentChapter, p)))),
      ))),
      IgnorePointer(child: SafeArea(child: Align(alignment: Alignment.topCenter,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 76, 16, 0), child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200),
          child: notice == null && lockNotice == null ? const SizedBox.shrink() : DecoratedBox(key: ValueKey(lockNotice ?? notice),
            decoration: BoxDecoration(color: const Color(0xd927211e), borderRadius: BorderRadius.circular(14)),
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Text(lockNotice ?? notice!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14))))))))),
      SafeArea(child: Align(alignment: Alignment.topCenter, child: Padding(padding: const EdgeInsets.all(12),
        child: animatedBar(top: true, child: Material(key: const ValueKey('reader-top-bar'), color: const Color(0xe6211c1a), borderRadius: BorderRadius.circular(18), child: Row(children: [
          IconButton(onPressed: widget.onOpenComic ?? () => Navigator.of(context).maybePop(), tooltip: 'Detail komik', icon: const Icon(Icons.arrow_back, color: Colors.white)),
          Expanded(child: Text(segment.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
          IconButton(onPressed: lockReader, tooltip: 'Kunci reader', icon: const Icon(Icons.lock_outline, color: Colors.white)),
          PopupMenuButton<ReadingDirection>(tooltip: 'Mode baca', iconColor: Colors.white, initialValue: direction, onSelected: changeDirection, itemBuilder: (_) => const [
            PopupMenuItem(value: ReadingDirection.vertical, child: Text('Gulir vertikal')),
            PopupMenuItem(value: ReadingDirection.leftToRight, child: Text('Kiri ke kanan')),
            PopupMenuItem(value: ReadingDirection.rightToLeft, child: Text('Kanan ke kiri')),
          ]),
        ])))))),
      if (segment.pages.isNotEmpty) SafeArea(child: Align(alignment: Alignment.bottomCenter, child: Padding(padding: const EdgeInsets.all(12),
        child: animatedBar(top: false, child: Material(key: const ValueKey('reader-bottom-bar'), color: const Color(0xe6211c1a), borderRadius: BorderRadius.circular(18), child: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(onPressed: widget.onPreviousChapter, tooltip: 'Chapter sebelumnya', icon: const Icon(Icons.skip_previous, color: Colors.white)),
          Text('Halaman ${current + 1} / ${segment.pages.length}', style: const TextStyle(color: Colors.white)),
          IconButton(onPressed: widget.onNextChapter, tooltip: 'Chapter berikutnya', icon: const Icon(Icons.skip_next, color: Colors.white)),
        ])))))),
    ]));
  }
}

class ComicPage extends StatelessWidget {
  const ComicPage({super.key, required this.uri, required this.number, this.onLoaded});
  final Uri uri; final int number; final VoidCallback? onLoaded;
  @override Widget build(BuildContext context) => CachedComicImage(url: uri.toString(), fit: BoxFit.fitWidth, foregroundColor: Colors.white,
    semanticLabel: 'Halaman $number', onLoaded: onLoaded);
}
