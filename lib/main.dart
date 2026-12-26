import 'dart:async';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dashboard.dart';
import 'chapters.dart';
import 'updater.dart';
import 'appearance.dart';
import 'settings_screen.dart';
import 'genres.dart';
import 'liquid_nav.dart';
import 'chapter_notifications.dart';
import 'cache.dart';
import 'offline.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(Komora(prefs: prefs));
  unawaited(initializeNotificationsSafely(initializeChapterNotifications));
}

@visibleForTesting
Future<void> initializeNotificationsSafely(Future<void> Function() initialize) async {
  try {
    await initialize().timeout(const Duration(seconds: 10));
  } catch (error) {
    debugPrint('Inisialisasi notifikasi gagal: $error');
  }
}

class Komora extends StatefulWidget {
  const Komora({super.key, required this.prefs});
  final SharedPreferences prefs;
  @override
  State<Komora> createState() => _KomoraState();
}

class _KomoraState extends State<Komora> with WidgetsBindingObserver {
  late ThemeMode mode;
  int page = 0;
  int pageDirection = 1;
  bool focusExploreSearch = false;
  final updates = UpdateService();
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  late Appearance appearance;
  Timer? updateTimer;
  Timer? noticeTimer;
  Timer? cacheTimer;
  String? lastUpdateNotice;
  String? updateNotice;
  @override
  void initState() {
    super.initState();
    exploreNavigationRequests.addListener(openExplore);
    updateNotificationOpens.addListener(openUpdate);
    WidgetsBinding.instance.addObserver(this);
    unawaited(OfflineManager.instance.restoreQueue());
    unawaited(syncBackgroundUpdateSettings().catchError((_) {}));
    unawaited(KomoraCache.instance.pruneExpired().catchError((_) {}));
    cacheTimer = Timer.periodic(const Duration(hours: 6), (_) => unawaited(KomoraCache.instance.pruneExpired().catchError((_) {})));
    updateTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      if (widget.prefs.getBool('auto_update_download') ?? false) checkUpdates();
    });
    appearance = Appearance(widget.prefs)..addListener(refreshAppearance);
    mode = ThemeMode.values.firstWhere(
      (m) => m.name == widget.prefs.getString('theme'),
      orElse: () => ThemeMode.system,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await checkUpdates();
    });
  }

  void refreshAppearance() { if (mounted) setState(() {}); }
  void navigateTo(int target, {bool focusSearch = false}) {
    if (!mounted) return;
    setState(() { if (target != page) pageDirection = target > page ? 1 : -1; page = target; focusExploreSearch = focusSearch; });
  }
  void openExplore() => navigateTo(1);
  void openUpdate() => navigateTo(3);
  @override void dispose() { exploreNavigationRequests.removeListener(openExplore); updateNotificationOpens.removeListener(openUpdate); updateTimer?.cancel(); noticeTimer?.cancel(); cacheTimer?.cancel(); WidgetsBinding.instance.removeObserver(this); appearance.removeListener(refreshAppearance); appearance.dispose(); super.dispose(); }
  @override void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) checkUpdates(); }
  Future<void> checkUpdates() async {
    if (updates.busy) return;
    await updates.check();
    if (!mounted || updates.available == null) return;
    if ((widget.prefs.getBool('auto_update_download') ?? false) && !updates.downloaded) {
      try {
        final network = await updates.network();
        final wifiOnly = widget.prefs.getBool('auto_update_wifi_only') ?? true;
        if (autoDownloadAllowed(enabled: true, wifiOnly: wifiOnly, network: network)) await updates.download(wifiOnly: wifiOnly);
      } catch (_) { /* A manual check remains available. */ }
    }
    if (!mounted || updates.available == null) return;
    final notice = '${updates.available!.version}:${updates.downloaded}';
    if (notice == lastUpdateNotice) return;
    lastUpdateNotice = notice;
    setState(() => updateNotice = updates.downloaded ? 'Pembaruan ${updates.available!.version} siap dipasang.' : 'Pembaruan ${updates.available!.version} tersedia.');
    noticeTimer?.cancel();
    noticeTimer = Timer(const Duration(seconds: 8), () { if (mounted) setState(() => updateNotice = null); });
  }

  void setMode(ThemeMode value) {
    setState(() => mode = value);
    widget.prefs.setString('theme', value.name);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: notificationNavigatorKey,
      title: 'Komora',
      scaffoldMessengerKey: messengerKey,
      debugShowCheckedModeBanner: false,
      theme: appearance.theme(Brightness.light),
      darkTheme: appearance.theme(Brightness.dark),
      themeMode: appearance.background == BackgroundStyle.defaults ? mode : ThemeMode.dark,
      home: Builder(builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return Scaffold(
        extendBody: true,
        body: Stack(children: [Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: appearance.background == BackgroundStyle.oled ? [colors.surface, colors.surface] : [colors.primaryContainer.withValues(alpha: .38), colors.surface], stops: const [0, .55])), child: SafeArea(bottom: false,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 260),
            transitionBuilder: (child, animation) {
              final incoming = child.key == ValueKey(page);
              final offset = (incoming ? pageDirection : -pageDirection) * .06;
              return IgnorePointer(ignoring: !incoming, child: FadeTransition(opacity: animation, child: SlideTransition(
                position: Tween(begin: Offset(offset, 0), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)), child: child)));
            },
            child: KeyedSubtree(key: ValueKey(page), child: switch (page) {
              0 => KomoraDashboard(onSearch: () => navigateTo(1, focusSearch: true), motionEnabled: () => widget.prefs.getBool('motion_enabled') ?? true),
              1 => ExplorePage(autoFocusSearch: focusExploreSearch),
              2 => const FavoritesPage(),
              _ => KomoraSettings(prefs: widget.prefs, appearance: appearance, mode: mode, onMode: setMode, updates: updates, onUpdatePreferenceChanged: () { unawaited(syncBackgroundUpdateSettings().catchError((_) {})); unawaited(checkUpdates()); }),
            }),
          ),
        ))),
        SafeArea(child: Align(alignment: Alignment.topCenter, child: Padding(padding: const EdgeInsets.all(12), child: AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 300),
          transitionBuilder: (child, animation) => FadeTransition(opacity: animation, child: SlideTransition(position: Tween<Offset>(begin: const Offset(0, -.5), end: Offset.zero).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)), child: child)),
          child: updateNotice == null ? const SizedBox.shrink(key: ValueKey('no-update-notice')) : Material(key: const ValueKey('update-notice'), elevation: 6, color: colors.primaryContainer, borderRadius: BorderRadius.circular(18), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.system_update_rounded, color: colors.onPrimaryContainer), const SizedBox(width: 12),
            Flexible(child: Text(updateNotice!, style: TextStyle(color: colors.onPrimaryContainer))),
            TextButton(onPressed: () { setState(() => updateNotice = null); navigateTo(3); }, child: const Text('Lihat')),
            IconButton(tooltip: 'Tutup', onPressed: () => setState(() => updateNotice = null), icon: const Icon(Icons.close)),
          ]))),
        )))),
        ]),
        bottomNavigationBar: LiquidNavigation(selected: page, onSelected: navigateTo),
      );
      }),
    );
  }
}

class PageShell extends StatelessWidget {
  const PageShell({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(24, 28, 24, 32),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      ),
    ),
  );
}

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.onBrowse});
  final VoidCallback onBrowse;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return PageShell(
      key: const ValueKey('home'),
      children: [
        Text(
          'KOMORA',
          style: text.labelLarge?.copyWith(
            letterSpacing: 2,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 32),
        Text(
          'Ruang untuk\nsetiap cerita.',
          style: text.displaySmall?.copyWith(
            fontWeight: FontWeight.w900,
            height: 1.05,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Komik, manga, manhwa, dan manhua dalam satu tempat.',
          style: text.bodyLarge,
        ),
        const SizedBox(height: 24),
        Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.asset(
              'assets/komora-logo.jpg',
              width: 280,
              fit: BoxFit.contain,
              semanticLabel: 'Mora membaca komik, logo Komora',
            ),
          ),
        ),
        const SizedBox(height: 28),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.menu_book_rounded,
                size: 38,
                color: colors.onPrimaryContainer,
              ),
              const SizedBox(height: 22),
              Text(
                'Cerita berikutnya menunggu',
                style: text.headlineSmall?.copyWith(
                  color: colors.onPrimaryContainer,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Sumber bacaan sedang disiapkan. Pantau halaman Jelajah untuk perkembangannya.',
                style: TextStyle(color: colors.onPrimaryContainer),
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: onBrowse,
                child: const Text('Buka Jelajah'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 32),
        Text(
          'Lanjut membaca',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        const Text('Riwayat bacaanmu akan muncul di sini.'),
      ],
    );
  }
}

class BrowsePage extends StatelessWidget {
  const BrowsePage({super.key});
  @override
  Widget build(BuildContext context) => PageShell(
    key: const ValueKey('browse'),
    children: [
      Text(
        'Jelajah',
        style: Theme.of(context).textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 16),
      const Text('Temukan cerita dari sumber yang tersedia.'),
      const SizedBox(height: 32),
      const EmptyNotice(
        icon: Icons.cloud_off_outlined,
        title: 'Belum ada sumber terhubung',
        message: 'Integrasi Shinigami masih menunggu verifikasi akses dan izin. Katalog dan pencarian akan tersedia setelah sumber terhubung.',
      ),
    ],
  );
}

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});
  @override
  Widget build(BuildContext context) => PageShell(
    key: const ValueKey('library'),
    children: [
      Text(
        'Pustaka',
        style: Theme.of(context).textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 16),
      const Text('Tempat cerita favorit dan riwayat bacamu.'),
      const SizedBox(height: 32),
      const EmptyNotice(
        icon: Icons.bookmarks_outlined,
        title: 'Pustakamu masih kosong',
        message: 'Komik yang kamu simpan akan muncul di sini setelah sumber tersedia.',
      ),
    ],
  );
}

class EmptyNotice extends StatelessWidget {
  const EmptyNotice({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title;
  final String message;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 32),
          const SizedBox(height: 16),
          Text(
            title,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Text(message),
        ],
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.mode,
    required this.onChange,
    required this.updates,
  });
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onChange;
  final UpdateService updates;
  @override
  Widget build(BuildContext context) => PageShell(
    key: const ValueKey('settings'),
    children: [
      Text(
        'Pengaturan',
        style: Theme.of(context).textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 28),
      Text(
        'Tampilan',
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 8),
      const Text('Pilih suasana Komora yang paling nyaman untukmu.'),
      const SizedBox(height: 16),
      RadioGroup<ThemeMode>(
        groupValue: mode,
        onChanged: (v) {
          if (v != null) onChange(v);
        },
        child: Column(
          children: [
            for (final item in [
              (ThemeMode.system, 'Ikuti sistem'),
              (ThemeMode.light, 'Ceria'),
              (ThemeMode.dark, 'Gelap sinematik'),
            ])
              RadioListTile<ThemeMode>(title: Text(item.$2), value: item.$1),
          ],
        ),
      ),
      const SizedBox(height: 24),
      UpdatePanel(service: updates),
    ],
  );
}
