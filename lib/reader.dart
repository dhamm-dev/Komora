// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum ReadingDirection { vertical, leftToRight, rightToLeft }

class ComicReader extends StatefulWidget {
  const ComicReader({super.key, required this.title, required this.pages,
    this.initialPage = 0, this.onPageChanged, this.onFinish, this.onPreviousChapter, this.onNextChapter});
  final String title;
  final List<Uri> pages;
  final int initialPage;
  final ValueChanged<int>? onPageChanged;
  final VoidCallback? onFinish;
  final VoidCallback? onPreviousChapter;
  final VoidCallback? onNextChapter;
  @override
  State<ComicReader> createState() => _ComicReaderState();
}

class _ComicReaderState extends State<ComicReader> {
  ReadingDirection direction = ReadingDirection.vertical;
  late int current;
  late PageController pageController;
  final scrollController = ScrollController();
  final Map<int, GlobalKey> pageKeys = {};
  bool needsRestore = true, controls = false, lastLoaded = false, finished = false, reachedEnd = false;

  @override
  void initState() {
    super.initState();
    current = widget.pages.isEmpty ? 0 : widget.initialPage.clamp(0, widget.pages.length - 1);
    pageController = PageController(initialPage: current);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    pageController.dispose();
    scrollController.dispose();
    super.dispose();
  }

  void maybeFinish() {
    if (finished || !lastLoaded || widget.pages.isEmpty) return;
    final atEnd = direction == ReadingDirection.vertical
        ? reachedEnd && scrollController.hasClients && scrollController.position.extentAfter <= 24
        : current == widget.pages.length - 1;
    if (atEnd) { finished = true; widget.onFinish?.call(); }
  }

  void pageLoaded(int index) {
    if (index != widget.pages.length - 1 || lastLoaded) return;
    lastLoaded = true;
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) maybeFinish(); });
  }

  void updatePage(int value) {
    if (current != value) {
      setState(() => current = value);
      widget.onPageChanged?.call(value);
    }
    maybeFinish();
  }

  void updateVerticalPage() {
    final viewport = context.findRenderObject();
    if (viewport is! RenderBox) return;
    final screenTop = viewport.localToGlobal(Offset.zero).dy;
    var candidate = 0;
    for (var i = 0; i < widget.pages.length; i++) {
      final box = pageKeys[i]?.currentContext?.findRenderObject();
      if (box is RenderBox && box.attached && box.localToGlobal(Offset.zero).dy <= screenTop + 160) {
        candidate = i;
      }
    }
    updatePage(candidate);
  }

  void restoreVertical() {
    if (!needsRestore || direction != ReadingDirection.vertical || widget.pages.isEmpty) return;
    needsRestore = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = pageKeys[current]?.currentContext;
      if (target != null) Scrollable.ensureVisible(target, duration: Duration.zero);
    });
  }

  void changeDirection(ReadingDirection value) {
    if (direction == value) return;
    setState(() {
      direction = value;
      if (value == ReadingDirection.vertical) { needsRestore = true; }
      else { pageController.dispose(); pageController = PageController(initialPage: current); }
    });
  }

  @override
  Widget build(BuildContext context) {
    restoreVertical();
    final pages = widget.pages;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(children: [
        Positioned.fill(child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => controls = !controls),
          child: pages.isEmpty
              ? const Center(child: Text('Tidak ada halaman untuk chapter ini.', style: TextStyle(color: Colors.white)))
              : direction == ReadingDirection.vertical
              ? NotificationListener<ScrollEndNotification>(
                  onNotification: (_) { reachedEnd = scrollController.hasClients && scrollController.position.extentAfter <= 24; updateVerticalPage(); return false; },
                  child: SingleChildScrollView(controller: scrollController,
                    child: Column(children: [for (var i = 0; i < pages.length; i++)
                      ComicPage(key: pageKeys.putIfAbsent(i, GlobalKey.new), uri: pages[i], number: i + 1, onLoaded: () => pageLoaded(i))])),
                )
              : PageView.builder(controller: pageController, reverse: direction == ReadingDirection.rightToLeft,
                  itemCount: pages.length, onPageChanged: updatePage,
                  itemBuilder: (_, i) => InteractiveViewer(child: Center(child: ComicPage(uri: pages[i], number: i + 1, onLoaded: () => pageLoaded(i))))),
        )),
        if (controls) SafeArea(child: Align(alignment: Alignment.topCenter, child: Padding(
          padding: const EdgeInsets.all(12),
          child: Material(color: const Color(0xe6211c1a), borderRadius: BorderRadius.circular(18), child: Row(children: [
            IconButton(onPressed: () => Navigator.of(context).maybePop(), tooltip: 'Kembali', icon: const Icon(Icons.arrow_back, color: Colors.white)),
            Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold))),
            PopupMenuButton<ReadingDirection>(tooltip: 'Mode baca', iconColor: Colors.white, initialValue: direction, onSelected: changeDirection, itemBuilder: (_) => const [
              PopupMenuItem(value: ReadingDirection.vertical, child: Text('Gulir vertikal')),
              PopupMenuItem(value: ReadingDirection.leftToRight, child: Text('Kiri ke kanan')),
              PopupMenuItem(value: ReadingDirection.rightToLeft, child: Text('Kanan ke kiri')),
            ]),
          ])),
        ))),
        if (controls && pages.isNotEmpty) SafeArea(child: Align(alignment: Alignment.bottomCenter, child: Padding(
          padding: const EdgeInsets.all(12), child: Material(color: const Color(0xe6211c1a), borderRadius: BorderRadius.circular(18),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(onPressed: widget.onPreviousChapter, tooltip: 'Chapter sebelumnya', icon: const Icon(Icons.skip_previous, color: Colors.white)),
              Text('Halaman ${current + 1} / ${pages.length}', style: const TextStyle(color: Colors.white)),
              IconButton(onPressed: widget.onNextChapter, tooltip: 'Chapter berikutnya', icon: const Icon(Icons.skip_next, color: Colors.white)),
            ]))))),
      ]),
    );
  }
}

class ComicPage extends StatefulWidget {
  const ComicPage({super.key, required this.uri, required this.number, this.onLoaded});
  final Uri uri;
  final int number;
  final VoidCallback? onLoaded;
  @override State<ComicPage> createState() => _ComicPageState();
}
class _ComicPageState extends State<ComicPage> {
  int attempt = 0;
  bool reported = false;
  @override Widget build(BuildContext context) => Image.network(widget.uri.toString(),
    key: ValueKey('${widget.uri}-$attempt'), width: double.infinity, fit: BoxFit.fitWidth,
    semanticLabel: 'Halaman ${widget.number}',
    frameBuilder: (context, child, frame, synchronous) {
      if ((frame != null || synchronous) && !reported) {
        reported = true;
        WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) widget.onLoaded?.call(); });
      }
      return child;
    },
    loadingBuilder: (context, child, progress) => progress == null ? child : const SizedBox(height: 180, child: Center(child: CircularProgressIndicator())),
    errorBuilder: (context, error, stack) => SizedBox(height: 180, child: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Text('Halaman ${widget.number} gagal dimuat.', style: const TextStyle(color: Colors.white)),
      TextButton(onPressed: () { NetworkImage(widget.uri.toString()).evict(); setState(() { attempt++; reported = false; }); }, child: const Text('Coba lagi')),
    ]))),
  );
}
