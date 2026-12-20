import 'dart:io';
import 'package:file_picker/file_picker.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'appearance.dart';
import 'cache.dart';
import 'chapters.dart';
import 'updater.dart';
import 'backup.dart';
import 'offline.dart';
import 'chapter_notifications.dart';

class KomoraSettings extends StatefulWidget {
  const KomoraSettings({super.key, required this.prefs, required this.appearance, required this.mode, required this.onMode, required this.updates, required this.onUpdatePreferenceChanged});
  final SharedPreferences prefs;
  final Appearance appearance;
  final ThemeMode mode;
  final ValueChanged<ThemeMode> onMode;
  final UpdateService updates;
  final VoidCallback onUpdatePreferenceChanged;
  @override State<KomoraSettings> createState() => _KomoraSettingsState();
}

class _KomoraSettingsState extends State<KomoraSettings> {
  static const channel = MethodChannel('dev.dhamm.komora/updates');
  static const colors = <(String, int)>[('Oranye', 0xffff8b36), ('Merah', 0xffd04c43), ('Biru', 0xff236ba5), ('Hijau', 0xff218460), ('Ungu', 0xff7954a7)];
  late Future<String> version;
  bool working = false;
  bool notificationWorking = false;
  @override void initState() {
    super.initState();
    version = channel.invokeMethod<String>('version').then((v) => v ?? '?').catchError((_) => '?');
  }
  void message(String text) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text))); }
  Future<void> changeChapterNotifications(bool value) async {
    setState(() => notificationWorking = true);
    try {
      final success = await setChapterNotifications(value);
      await widget.prefs.reload();
      if (!success) message('Izinkan notifikasi Komora di pengaturan Android.');
    } catch (_) {
      message('Pengaturan notifikasi tidak dapat disimpan. Coba lagi.');
    } finally {
      if (mounted) setState(() => notificationWorking = false);
    }
  }
  Future<void> clearCache() async {
    setState(() => working = true);
    try { await KomoraCache.instance.clear(); message('Cache berhasil dihapus.'); }
    catch (_) { message('Cache tidak dapat dihapus.'); }
    finally { if (mounted) setState(() => working = false); }
  }
  Future<void> backup() async {
    setState(() => working = true);
    try {
      final records = await ReadingStore.all();
      final bytes = ReadingBackup.encode(records);
      final path = await FilePicker.platform.saveFile(dialogTitle: 'Simpan backup riwayat', fileName: 'komora-riwayat.json', bytes: bytes, type: FileType.custom, allowedExtensions: ['json']);
      if (path != null) message('Backup riwayat berhasil disimpan.');
    } catch (_) { message('Backup riwayat gagal disimpan.'); }
    finally { if (mounted) setState(() => working = false); }
  }
  Future<void> restore() async {
    setState(() => working = true);
    try {
      final selected = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: ['json'], withData: true);
      if (selected == null) return;
      final file = selected.files.single;
      if (file.size > 5 * 1024 * 1024) throw const FormatException('Backup terlalu besar');
      final bytes = file.bytes ?? (file.path != null ? await File(file.path!).readAsBytes() : null);
      if (bytes == null || bytes.length > 5 * 1024 * 1024) throw const FormatException('Backup tidak tersedia');
      final records = ReadingBackup.decode(bytes);
      if (!mounted) return;
      final replace = await showDialog<bool>(context: context, builder: (context) => AlertDialog(title: const Text('Pulihkan riwayat'),
        content: Text('${records.length} judul ditemukan. Gabungkan akan memakai data backup jika judul sama.'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Gabungkan')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Ganti riwayat'))]));
      if (replace == null) return;
      await ReadingStore.restore(records, replace: replace); message('Riwayat berhasil dipulihkan.');
    } catch (_) { message('Backup tidak valid atau gagal dibaca. Riwayat tidak diubah.'); }
    finally { if (mounted) setState(() => working = false); }
  }
  Widget colorChoices(String title, int selected, ValueChanged<int> change) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: Theme.of(context).textTheme.titleSmall), const SizedBox(height: 8),
    Wrap(spacing: 8, runSpacing: 8, children: [for (final color in colors) ChoiceChip(label: Text(color.$1), selected: selected == color.$2,
      avatar: CircleAvatar(backgroundColor: Color(color.$2), radius: 10), onSelected: (_) => change(color.$2))]),
  ]);
  Widget section(BuildContext context, List<Widget> children) {
    final colors = Theme.of(context).colorScheme;
    return Container(width: double.infinity, padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [colors.primaryContainer.withValues(alpha: .55), colors.surfaceContainerHigh]),
        border: Border.all(color: colors.primary.withValues(alpha: .22)),
        boxShadow: [BoxShadow(color: colors.shadow.withValues(alpha: .09), blurRadius: 14, offset: const Offset(0, 5))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children));
  }
  @override Widget build(BuildContext context) {
    final appearance = widget.appearance;
    final auto = widget.prefs.getBool('auto_update_download') ?? false;
    final wifiOnly = widget.prefs.getBool('auto_update_wifi_only') ?? true;
    return ListView(padding: const EdgeInsets.fromLTRB(22, 24, 22, 104), children: [
      Text('Pengaturan', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900)),
      const SizedBox(height: 24),
      section(context, [Text('Tampilan & tema', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 12), colorChoices('Warna utama', appearance.primary, appearance.setPrimary),
      const SizedBox(height: 16), colorChoices('Warna aksen', appearance.accent, appearance.setAccent),
      const SizedBox(height: 16), const Text('Latar belakang'),
      Wrap(spacing: 8, children: [for (final item in [(BackgroundStyle.defaults, 'Default'), (BackgroundStyle.oled, 'OLED'), (BackgroundStyle.midnight, 'Midnight')])
        ChoiceChip(label: Text(item.$2), selected: appearance.background == item.$1, onSelected: (_) => appearance.setBackground(item.$1))]),
      if (appearance.background == BackgroundStyle.defaults) ...[
        const SizedBox(height: 12), const Text('Mode tema'), const SizedBox(height: 8),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: SegmentedButton<ThemeMode>(
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('Sistem'), icon: Icon(Icons.brightness_auto_outlined)),
            ButtonSegment(value: ThemeMode.light, label: Text('Terang'), icon: Icon(Icons.light_mode_outlined)),
            ButtonSegment(value: ThemeMode.dark, label: Text('Gelap'), icon: Icon(Icons.dark_mode_outlined)),
          ], selected: {widget.mode}, onSelectionChanged: (value) => widget.onMode(value.first))),
      ],
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Gerakan otomatis banner dan cover'), value: widget.prefs.getBool('motion_enabled') ?? true,
        onChanged: (value) async { await widget.prefs.setBool('motion_enabled', value); if (mounted) setState(() {}); }),
      ]),
      const SizedBox(height: 24), section(context, [
        Text('Notifikasi', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Chapter baru favorit'),
          subtitle: const Text('Periksa semua favorit sekitar setiap 6 jam. Setiap chapter baru mendapat satu notifikasi.'),
          value: widget.prefs.getBool(chapterNotificationsEnabled) ?? false,
          onChanged: notificationWorking ? null : changeChapterNotifications),
        if (notificationWorking) const LinearProgressIndicator(),
      ]),
      const SizedBox(height: 24), section(context, [Text('Penyimpanan & riwayat', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      const SizedBox(height: 8), FutureBuilder<int>(future: OfflineManager.instance.size(), builder: (context, data) => Text(data.hasData ? 'Unduhan offline: ${(data.data! / 1000000).toStringAsFixed(1)} MB' : 'Menghitung unduhan...')),
      ListenableBuilder(listenable: OfflineManager.instance, builder: (context, _) {
        final manager = OfflineManager.instance;
        if (manager.remaining.isEmpty) return const SizedBox.shrink();
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(manager.status),
          if (!manager.running) TextButton(onPressed: manager.retry, child: const Text('Lanjutkan unduhan tertunda')),
        ]);
      }),
      TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: const Text('Unduhan')), body: const FavoritesPage(initialTab: 2)))), child: const Text('Kelola unduhan')),
      const SizedBox(height: 8), Wrap(spacing: 8, children: [OutlinedButton.icon(onPressed: working ? null : clearCache, icon: const Icon(Icons.delete_outline), label: const Text('Hapus cache')),
        OutlinedButton.icon(onPressed: working ? null : backup, icon: const Icon(Icons.upload_file), label: const Text('Backup riwayat')),
        OutlinedButton.icon(onPressed: working ? null : restore, icon: const Icon(Icons.restore), label: const Text('Restore riwayat'))]),
      ]),
      const SizedBox(height: 24), section(context, [UpdatePanel(service: widget.updates),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Unduh otomatis pembaruan'), subtitle: const Text('Periksa dan unduh pembaruan di latar belakang. Pemasangan tetap perlu konfirmasi.'), value: auto,
        onChanged: (v) async { await widget.prefs.setBool('auto_update_download', v); if (mounted) { setState(() {}); widget.onUpdatePreferenceChanged(); } }),
      if (auto) SingleChildScrollView(scrollDirection: Axis.horizontal, child: SegmentedButton<bool>(
        segments: const [ButtonSegment(value: true, label: Text('Wi-Fi saja')), ButtonSegment(value: false, label: Text('Wi-Fi & seluler'))],
        selected: {wifiOnly}, onSelectionChanged: (selection) async { await widget.prefs.setBool('auto_update_wifi_only', selection.first); if (mounted) { setState(() {}); widget.onUpdatePreferenceChanged(); } })),
      ]),
      const SizedBox(height: 32), Center(child: Image.asset('assets/mora_tentang.webp', height: 160, semanticLabel: 'Mora, teman baca Komora')),
      const SizedBox(height: 12), FutureBuilder<String>(future: version, builder: (context, snapshot) => Center(child: Text('Komora App v${snapshot.data ?? '...'}', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)))),
      const Center(child: Text('Powered by dhamm-dev')), const SizedBox(height: 12),
      const Text('Komora adalah ruang untuk menikmati cerita dari berbagai sumber. Mora, gadis kucing yang penasaran, menemanimu menemukan bacaan berikutnya.', textAlign: TextAlign.center),
    ]);
  }
}
