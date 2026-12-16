// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dashboard.dart';
import 'chapters.dart';
import 'updater.dart';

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

class _KomoraState extends State<Komora> {
  late ThemeMode mode;
  int page = 0;
  final updates = UpdateService();
  final messengerKey = GlobalKey<ScaffoldMessengerState>();
  @override
  void initState() {
    super.initState();
    mode = ThemeMode.values.firstWhere(
      (m) => m.name == widget.prefs.getString('theme'),
      orElse: () => ThemeMode.system,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await updates.check();
      if (!mounted || updates.available == null) return;
      messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text('Pembaruan ${updates.available!.version} tersedia.'),
          action: SnackBarAction(
            label: 'Lihat',
            onPressed: () => setState(() => page = 3),
          ),
        ),
      );
    });
  }

  void setMode(ThemeMode value) {
    setState(() => mode = value);
    widget.prefs.setString('theme', value.name);
  }

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness brightness) {
      final dark = brightness == Brightness.dark;
      final scheme = ColorScheme.fromSeed(
        seedColor: const Color(0xffb4462c),
        brightness: brightness,
        surface: dark ? const Color(0xff201d20) : const Color(0xfffff8f0),
      );
      return ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: scheme.surface,
      );
    }

    return MaterialApp(
      title: 'Komora',
      scaffoldMessengerKey: messengerKey,
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: mode,
      home: Scaffold(
        body: SafeArea(
          child: AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            child: switch (page) {
              0 => KomoraDashboard(onSearch: () => setState(() => page = 1)),
              1 => const ExplorePage(),
              2 => const FavoritesPage(),
              _ => SettingsPage(
                mode: mode,
                onChange: setMode,
                updates: updates,
              ),
            },
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: page,
          onDestinationSelected: (value) => setState(() => page = value),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              label: 'Beranda',
            ),
            NavigationDestination(icon: Icon(Icons.search), label: 'Jelajah'),
            NavigationDestination(
              icon: Icon(Icons.book_outlined),
              label: 'Pustaka',
            ),
            NavigationDestination(icon: Icon(Icons.tune), label: 'Pengaturan'),
          ],
        ),
      ),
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
