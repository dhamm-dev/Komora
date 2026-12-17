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
import 'dart:convert';
import 'package:flutter/services.dart';
import 'intro.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(Komora(prefs: prefs));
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
  final updates = UpdateService();
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  final navigatorKey = GlobalKey<NavigatorState>();
  late Appearance appearance;
  Timer? updateTimer;
  String? lastUpdateNotice;
  @override
  void initState() {
    super.initState();
    exploreNavigationRequests.addListener(openExplore);
    favoriteChanges.addListener(syncFavorites);
    syncFavorites();
    const MethodChannel('dev.dhamm.komora/updates').setMethodCallHandler((call) async {
      if (call.method == 'notificationOpened') await openPendingComic();
    });
    WidgetsBinding.instance.addObserver(this);
    updateTimer = Timer.periodic(const Duration(minutes: 15), (_) {
      if (widget.prefs.getBool('auto_update_download') ?? false) checkUpdates();
    });
    appearance = Appearance(widget.prefs)..addListener(refreshAppearance);
    mode = ThemeMode.values.firstWhere(
      (m) => m.name == widget.prefs.getString('theme'),
      orElse: () => ThemeMode.system,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await openPendingComic();
      await checkUpdates();
    });
  }

  void refreshAppearance() { if (mounted) setState(() {}); }
  void openExplore() { if (mounted) setState(() => page = 1); }
  Future<void> syncFavorites() async {
    try { final items = await FavoriteStore.all(); await const MethodChannel('dev.dhamm.komora/updates').invokeMethod<void>('syncFavorites', {'favorites': jsonEncode(items.map((e) => e.toJson()).toList())}); } catch (_) { }
  }
  @override void dispose() { const MethodChannel('dev.dhamm.komora/updates').setMethodCallHandler(null); favoriteChanges.removeListener(syncFavorites); exploreNavigationRequests.removeListener(openExplore); updateTimer?.cancel(); WidgetsBinding.instance.removeObserver(this); appearance.removeListener(refreshAppearance); appearance.dispose(); super.dispose(); }
  @override void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) { checkUpdates(); openPendingComic(); } }
  Future<void> openPendingComic() async {
    try {
      final id = await const MethodChannel('dev.dhamm.komora/updates').invokeMethod<String>('pendingComic');
      if (id == null || !mounted) return;
      final favorites = await FavoriteStore.all();
      final item = favorites.where((e) => e.id == id).firstOrNull;
      if (item != null && mounted) navigatorKey.currentState?.push(MaterialPageRoute<void>(builder: (_) => ChapterListPage(id: item.id, title: item.title, cover: item.cover, description: item.description)));
    } catch (_) { }
  }
  Future<void> checkUpdates() async {
    if (updates.busy) return;
    await updates.check();
    if (!mounted || updates.available == null) return;
    if ((widget.prefs.getBool('auto_update_download') ?? false) && !updates.downloaded) {
      try {
        final network = await updates.network();
        final wifiOnly = widget.prefs.getBool('auto_update_wifi_only') ?? true;
        if (autoDownloadAllowed(enabled: true, wifiOnly: wifiOnly, network: network)) await updates.download();
      } catch (_) { /* A manual check remains available. */ }
    }
    if (!mounted || updates.available == null) return;
    final notice = '${updates.available!.version}:${updates.downloaded}';
    if (notice == lastUpdateNotice) return;
    lastUpdateNotice = notice;
    messengerKey.currentState?.showSnackBar(SnackBar(
      content: Text(updates.downloaded ? 'Pembaruan ${updates.available!.version} siap dipasang.' : 'Pembaruan ${updates.available!.version} tersedia.'),
      action: SnackBarAction(label: 'Lihat', onPressed: () => setState(() => page = 3)),
    ));
  }

  void setMode(ThemeMode value) {
    setState(() => mode = value);
    widget.prefs.setString('theme', value.name);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Komora',
      scaffoldMessengerKey: messengerKey,
      navigatorKey: navigatorKey,
      debugShowCheckedModeBanner: false,
      theme: appearance.theme(Brightness.light),
      darkTheme: appearance.theme(Brightness.dark),
      themeMode: appearance.background == BackgroundStyle.defaults ? mode : ThemeMode.dark,
      home: KomoraIntro(child: Builder(builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return Scaffold(
        extendBody: true,
        body: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
          colors: appearance.background == BackgroundStyle.oled ? [colors.surface, colors.surface] : [colors.primaryContainer.withValues(alpha: .38), colors.surface], stops: const [0, .55])), child: SafeArea(bottom: false,
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            child: switch (page) {
              0 => KomoraDashboard(onSearch: () => setState(() => page = 1), motionEnabled: () => widget.prefs.getBool('motion_enabled') ?? true),
              1 => const ExplorePage(),
              2 => const FavoritesPage(),
              _ => KomoraSettings(prefs: widget.prefs, appearance: appearance, mode: mode, onMode: setMode, updates: updates, onUpdatePreferenceChanged: checkUpdates),
            },
          ),
        )),
        bottomNavigationBar: LiquidNavigation(selected: page, onSelected: (value) => setState(() => page = value)),
      );
      })),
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
