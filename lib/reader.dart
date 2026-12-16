// ignore: deprecated_member_use
import 'package:flutter/material.dart';

enum ReadingDirection { vertical, leftToRight, rightToLeft }

/// A reader for page URLs supplied by a source. The caller owns persistence.
class ComicReader extends StatefulWidget {
  const ComicReader({
    super.key,
    required this.title,
    required this.pages,
    this.initialPage = 0,
    this.onPageChanged,
    this.onFinish,
  });
  final String title;
  final List<Uri> pages;
  final int initialPage;
  final ValueChanged<int>? onPageChanged;
  final VoidCallback? onFinish;

  @override
  State<ComicReader> createState() => _ComicReaderState();
}

class _ComicReaderState extends State<ComicReader> {
  ReadingDirection direction = ReadingDirection.vertical;
  late int current;
  late PageController pageController;
  final ScrollController scrollController = ScrollController();
  final Map<int, GlobalKey> pageKeys = {};
  bool needsRestore = true;

  @override
  void initState() {
    super.initState();
    current = widget.pages.isEmpty
        ? 0
        : widget.initialPage.clamp(0, widget.pages.length - 1);
    pageController = PageController(initialPage: current);
  }

  @override
  void dispose() {
    pageController.dispose();
    scrollController.dispose();
    super.dispose();
  }

  void updatePage(int value) {
    if (current == value) return;
    setState(() => current = value);
    widget.onPageChanged?.call(value);
  }

  void updateVerticalPage() {
    // Use actual page positions, not a fraction of scroll extent: comic pages
    // frequently have different heights.
    final viewport = context.findRenderObject();
    if (viewport is! RenderBox) return;
    final screenTop = viewport.localToGlobal(Offset.zero).dy;
    int candidate = 0;
    for (var i = 0; i < widget.pages.length; i++) {
      final box = pageKeys[i]?.currentContext?.findRenderObject();
      if (box is RenderBox &&
          box.attached &&
          box.localToGlobal(Offset.zero).dy <= screenTop + 160) {
        candidate = i;
      }
    }
    updatePage(candidate);
  }

  void restoreVertical() {
    if (!needsRestore ||
        direction != ReadingDirection.vertical ||
        widget.pages.isEmpty) {
      return;
    }
    needsRestore = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = pageKeys[current]?.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(target, duration: Duration.zero);
      }
    });
  }

  void changeDirection(ReadingDirection value) {
    if (direction == value) return;
    setState(() {
      direction = value;
      if (value == ReadingDirection.vertical) {
        needsRestore = true;
      } else {
        pageController.dispose();
        pageController = PageController(initialPage: current);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    restoreVertical();
    final pages = widget.pages;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          PopupMenuButton<ReadingDirection>(
            tooltip: 'Mode baca',
            initialValue: direction,
            onSelected: changeDirection,
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: ReadingDirection.vertical,
                child: Text('Gulir vertikal'),
              ),
              PopupMenuItem(
                value: ReadingDirection.leftToRight,
                child: Text('Kiri ke kanan'),
              ),
              PopupMenuItem(
                value: ReadingDirection.rightToLeft,
                child: Text('Kanan ke kiri'),
              ),
            ],
          ),
        ],
      ),
      body: pages.isEmpty
          ? const Center(child: Text('Tidak ada halaman untuk chapter ini.'))
          : direction == ReadingDirection.vertical
          ? NotificationListener<ScrollEndNotification>(
              onNotification: (_) {
                updateVerticalPage();
                return false;
              },
              child: SingleChildScrollView(
                controller: scrollController,
                child: Column(
                  children: [
                    for (var i = 0; i < pages.length; i++)
                      ComicPage(
                        key: pageKeys.putIfAbsent(i, GlobalKey.new),
                        uri: pages[i],
                        number: i + 1,
                      ),
                  ],
                ),
              ),
            )
          : PageView.builder(
              controller: pageController,
              reverse: direction == ReadingDirection.rightToLeft,
              itemCount: pages.length,
              onPageChanged: updatePage,
              itemBuilder: (_, i) => InteractiveViewer(
                child: Center(
                  child: ComicPage(uri: pages[i], number: i + 1),
                ),
              ),
            ),
      bottomNavigationBar: pages.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Text('Halaman ${current + 1} / ${pages.length}'),
                  if (widget.onFinish != null) TextButton(onPressed: widget.onFinish, child: const Text('Tandai selesai')),
                ]),
              ),
            ),
    );
  }
}

class ComicPage extends StatefulWidget {
  const ComicPage({super.key, required this.uri, required this.number});
  final Uri uri;
  final int number;
  @override
  State<ComicPage> createState() => _ComicPageState();
}

class _ComicPageState extends State<ComicPage> {
  int attempt = 0;
  @override
  Widget build(BuildContext context) => Image.network(
    widget.uri.toString(),
    key: ValueKey('${widget.uri}-$attempt'),
    width: double.infinity,
    fit: BoxFit.fitWidth,
    semanticLabel: 'Halaman ${widget.number}',
    loadingBuilder: (context, child, progress) => progress == null
        ? child
        : const SizedBox(
            height: 180,
            child: Center(child: CircularProgressIndicator()),
          ),
    errorBuilder: (context, error, stack) => SizedBox(
      height: 180,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('Halaman ${widget.number} gagal dimuat.'),
            TextButton(
              onPressed: () {
                NetworkImage(widget.uri.toString()).evict();
                setState(() => attempt++);
              },
              child: const Text('Coba lagi'),
            ),
          ],
        ),
      ),
    ),
  );
}
