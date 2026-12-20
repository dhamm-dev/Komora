import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';
import 'chapter_notifications.dart';

const _channel = MethodChannel('dev.dhamm.komora/updates');
const _repo = 'dhamm-dev/Komora';
const updateCheckTask = 'background_update_check';
const updateDownloadTask = 'background_update_download';
const _updateCheckName = 'komora_update_periodic';
const _updateDownloadName = 'komora_update_download';
const _updateStatusKey = 'background_update_status_v1';
const _installedVersionKey = 'background_installed_version_v1';
const _verifiedVersionKey = 'verified_update_version_v1';
const _verifiedDigestKey = 'verified_update_digest_v1';

Future<void> syncBackgroundUpdateSettings() async {
  if (!Platform.isAndroid) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  await Workmanager().initialize(chapterNotificationDispatcher);
  if (!(prefs.getBool('auto_update_download') ?? false)) {
    await Workmanager().cancelByUniqueName(_updateCheckName);
    return;
  }
  final wifiOnly = prefs.getBool('auto_update_wifi_only') ?? true;
  await Workmanager().registerPeriodicTask(_updateCheckName, updateCheckTask,
    frequency: const Duration(hours: 6),
    constraints: Constraints(networkType: wifiOnly ? NetworkType.unmetered : NetworkType.connected),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.replace);
}

Future<void> scheduleBackgroundUpdate({bool wifiOnly = false}) async {
  await Workmanager().initialize(chapterNotificationDispatcher);
  await Workmanager().registerOneOffTask(_updateDownloadName, updateDownloadTask,
    constraints: Constraints(networkType: wifiOnly ? NetworkType.unmetered : NetworkType.connected),
    existingWorkPolicy: ExistingWorkPolicy.keep,
    foregroundServiceConfig: ForegroundServiceConfig(notificationTitle: 'Mengunduh pembaruan',
      notificationText: 'Menyiapkan pembaruan...', notificationChannelId: 'komora_update_downloads',
      notificationChannelName: 'Unduhan pembaruan', notificationId: 7203,
      foregroundServiceType: ForegroundServiceType.dataSync));
}

Future<bool> runBackgroundUpdate({required bool checkOnly}) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final installed = prefs.getString(_installedVersionKey);
  if (installed == null || installed.isEmpty) return false;
  final service = UpdateService(backgroundWorker: true);
  await service.check(installedVersion: installed);
  if (service.available == null || service.downloaded) {
    if (!checkOnly) await service._backgroundStatus(service.message, active: false);
    return true;
  }
  if (checkOnly) {
    if (!(prefs.getBool('auto_update_download') ?? false)) return true;
    await scheduleBackgroundUpdate(wifiOnly: prefs.getBool('auto_update_wifi_only') ?? true);
    return true;
  }
  await service.download();
  return service.downloaded;
}

bool autoDownloadAllowed({required bool enabled, required bool wifiOnly, required String network}) =>
    enabled && (network == 'wifi' || (!wifiOnly && network == 'mobile'));

bool newerVersion(String candidate, String installed) {
  List<int>? parse(String v) {
    final match = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)$').firstMatch(v);
    return match == null ? null : [for (var i = 1; i <= 3; i++) int.parse(match[i]!)];
  }
  final a = parse(candidate), b = parse(installed);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) { if (a[i] != b[i]) return a[i] > b[i]; }
  return false;
}

class UpdateInfo {
  const UpdateInfo(this.version, this.notes, this.url, this.digest, this.size);
  final String version, notes, url, digest;
  final int size;
}

class UpdateService extends ChangeNotifier {
  UpdateService({this.backgroundWorker = false});
  final bool backgroundWorker;
  UpdateInfo? available;
  String message = 'Belum memeriksa pembaruan.';
  bool busy = false, downloaded = false;
  double? progress;
  Timer? _poll;

  Future<void> _backgroundStatus(String text, {double? value, bool active = true}) async {
    if (!backgroundWorker) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_updateStatusKey, jsonEncode({'message': text, 'progress': value, 'busy': active}));
    final notifications = FlutterLocalNotificationsPlugin();
    try {
      await notifications.show(active ? 7203 : 7204, 'Pembaruan Komora', text,
        NotificationDetails(android: AndroidNotificationDetails(active ? 'komora_update_downloads' : 'komora_download_results',
          active ? 'Unduhan pembaruan' : 'Hasil unduhan', importance: active ? Importance.low : Importance.defaultImportance,
          priority: active ? Priority.low : Priority.defaultPriority, ongoing: active, onlyAlertOnce: true,
          showProgress: active && value != null, maxProgress: 100, progress: ((value ?? 0) * 100).floor(), icon: 'ic_notification')),
        payload: 'komora_update');
    } catch (_) { /* Notifications are optional when permission is denied. */ }
  }

  Future<void> _refreshBackgroundStatus() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    try {
      final data = jsonDecode(prefs.getString(_updateStatusKey) ?? '{}') as Map<String, dynamic>;
      busy = data['busy'] == true;
      message = data['message'] as String? ?? message;
      progress = (data['progress'] as num?)?.toDouble();
      if (busy && !await Workmanager().isScheduledByUniqueName(_updateDownloadName)) {
        busy = false; progress = null; message = 'Unduhan terhenti. Coba lagi.';
        await prefs.setString(_updateStatusKey, jsonEncode({'message': message, 'progress': null, 'busy': false}));
      }
      if (!busy) {
        _poll?.cancel(); _poll = null;
        final update = available;
        downloaded = update != null && prefs.getString(_verifiedVersionKey) == update.version && prefs.getString(_verifiedDigestKey) == update.digest;
      }
      notifyListeners();
    } catch (_) { /* Preserve the previous status if an update is in progress. */ }
  }

  Future<void> check({String? installedVersion}) async {
    if (busy) return;
    busy = true; message = 'Memeriksa pembaruan...'; notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final installed = installedVersion ?? await _channel.invokeMethod<String>('version') ?? '';
      if (!backgroundWorker) { final prefs = await SharedPreferences.getInstance(); await prefs.setString(_installedVersionKey, installed); }
      final request = await client.getUrl(Uri.https('api.github.com', '/repos/$_repo/releases/latest'));
      request.headers.set(HttpHeaders.userAgentHeader, 'Komora Android');
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final response = await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode == 404) { available = null; message = 'Belum ada rilis Komora.'; return; }
      if (response.statusCode != 200) throw HttpException('GitHub HTTP ${response.statusCode}');
      final data = jsonDecode(await utf8.decoder.bind(response).join()) as Map<String, dynamic>;
      final version = data['tag_name'] as String? ?? '';
      if (!newerVersion(version, installed)) { available = null; message = 'Komora sudah versi terbaru ($installed).'; return; }
      final assets = (data['assets'] as List<dynamic>? ?? []).whereType<Map<String, dynamic>>();
      final apk = assets.where((a) => a['name'] == 'Komora.apk').firstOrNull;
      if (apk == null) throw const FormatException('Rilis tidak memiliki Komora.apk');
      final url = Uri.tryParse(apk['browser_download_url'] as String? ?? '');
      final digest = apk['digest'] as String? ?? '';
      final size = apk['size'] as int? ?? 0;
      if (url == null || url.scheme != 'https' || url.host != 'github.com' || !url.path.startsWith('/$_repo/releases/download/') || !RegExp(r'^sha256:[0-9a-fA-F]{64}$').hasMatch(digest) || size <= 0 || size > 250 * 1024 * 1024) {
        throw const FormatException('Informasi APK atau checksum tidak valid');
      }
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final existing = File('${(await getTemporaryDirectory()).path}/komora-update.apk');
      var wasDownloaded = prefs.getString(_verifiedVersionKey) == version && prefs.getString(_verifiedDigestKey) == digest.substring(7).toLowerCase() && await existing.exists();
      if (wasDownloaded) wasDownloaded = await existing.length() == size && (await sha256.bind(existing.openRead()).first).toString() == digest.substring(7).toLowerCase();
      available = UpdateInfo(version, data['body'] as String? ?? '', url.toString(), digest.substring(7).toLowerCase(), size);
      downloaded = wasDownloaded; message = wasDownloaded ? 'Unduhan terverifikasi. Siap dipasang.' : 'Pembaruan $version tersedia.';
    } catch (_) { available = null; downloaded = false; message = 'Pembaruan tidak dapat diperiksa. Periksa koneksi dan coba lagi.'; }
    finally { client.close(force: true); busy = false; notifyListeners(); }
    if (Platform.isAndroid && !backgroundWorker && await Workmanager().isScheduledByUniqueName(_updateDownloadName)) {
      await _refreshBackgroundStatus();
      _poll?.cancel(); _poll = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_refreshBackgroundStatus()));
    }
  }

  Future<String> network() async => await _channel.invokeMethod<String>('network') ?? 'none';

  Future<void> download({bool wifiOnly = false}) async {
    final update = available; if (update == null || busy) return;
    if (Platform.isAndroid && !backgroundWorker) {
      busy = true; progress = 0; message = 'Menunggu unduhan pembaruan...'; notifyListeners();
      try {
        await requestDownloadNotificationPermission();
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_updateStatusKey, jsonEncode({'message': message, 'progress': 0, 'busy': true}));
        await scheduleBackgroundUpdate(wifiOnly: wifiOnly);
        _poll?.cancel(); _poll = Timer.periodic(const Duration(seconds: 1), (_) => unawaited(_refreshBackgroundStatus()));
      } catch (_) { busy = false; progress = null; message = 'Gagal menjadwalkan unduhan.'; notifyListeners(); }
      return;
    }
    busy = true; progress = 0; message = 'Mengunduh pembaruan...'; notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    File? file;
    try {
      final path = backgroundWorker ? '${(await getTemporaryDirectory()).path}/komora-update.apk' : await _channel.invokeMethod<String>('path');
      if (path == null) throw const FileSystemException('Direktori tidak tersedia');
      file = File(path);
      var url = Uri.parse(update.url);
      HttpClientResponse? response;
      for (var redirects = 0; redirects < 6; redirects++) {
        if (url.scheme != 'https' || !(url.host == 'github.com' || url.host == 'githubusercontent.com' || url.host.endsWith('.githubusercontent.com'))) throw const FormatException('Alamat unduhan tidak aman');
        final request = await client.getUrl(url); request.followRedirects = false;
        final res = await request.close().timeout(const Duration(seconds: 30));
        if ([301, 302, 303, 307, 308].contains(res.statusCode)) {
          final location = res.headers.value(HttpHeaders.locationHeader); await res.drain<void>();
          if (location == null) throw const FormatException('Redirect tidak valid');
          url = url.resolve(location); continue;
        }
        response = res; break;
      }
      if (response == null || response.statusCode != 200) throw const HttpException('Unduhan gagal');
      final prefsBefore = await SharedPreferences.getInstance();
      await prefsBefore.remove(_verifiedVersionKey);
      await prefsBefore.remove(_verifiedDigestKey);
      final sink = file.openWrite(); var received = 0; var lastPercent = -1;
      try {
        await for (final bytes in response.timeout(const Duration(seconds: 30))) {
          received += bytes.length; if (received > update.size) throw const FormatException('Ukuran APK tidak sesuai');
          sink.add(bytes); progress = received / update.size; notifyListeners();
          final percent = (progress! * 100).floor();
          if (backgroundWorker && percent != lastPercent) { lastPercent = percent; await _backgroundStatus('Mengunduh pembaruan · $percent%', value: progress); }
        }
      } finally { await sink.close(); }
      if (received != update.size || (await sha256.bind(file.openRead()).first).toString() != update.digest) throw const FormatException('Verifikasi APK gagal');
      downloaded = true; message = 'Unduhan terverifikasi. Siap dipasang.';
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_verifiedVersionKey, update.version);
      await prefs.setString(_verifiedDigestKey, update.digest);
      await _backgroundStatus(message, active: false);
    } catch (_) { if (file != null && await file.exists()) await file.delete(); downloaded = false; message = 'Unduhan gagal atau verifikasi APK tidak cocok.'; await _backgroundStatus(message, active: false); }
    finally { client.close(force: true); busy = false; progress = null; notifyListeners(); }
  }

  Future<void> install() async {
    if (!downloaded) return;
    try {
      final launched = await _channel.invokeMethod<bool>('install') ?? false;
      message = launched ? 'Konfirmasi pemasangan pada Android.' : 'Izinkan pemasangan dari Komora, lalu kembali dan tekan Pasang.';
    } catch (_) { message = 'Pemasang Android tidak dapat dibuka.'; }
    notifyListeners();
  }
  @override void dispose() { _poll?.cancel(); super.dispose(); }
}

class UpdatePanel extends StatelessWidget {
  const UpdatePanel({super.key, required this.service});
  final UpdateService service;
  @override Widget build(BuildContext context) => ListenableBuilder(listenable: service, builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('Pembaruan aplikasi', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
    const SizedBox(height: 8), Text(service.message),
    if (service.available?.notes.isNotEmpty == true) Padding(padding: const EdgeInsets.only(top: 8), child: Text(service.available!.notes)),
    if (service.progress != null) Padding(padding: const EdgeInsets.only(top: 12), child: LinearProgressIndicator(value: service.progress)),
    const SizedBox(height: 8), Wrap(spacing: 8, children: [
      OutlinedButton(onPressed: service.busy ? null : service.check, child: const Text('Periksa pembaruan')),
      if (service.available != null && !service.downloaded) FilledButton(onPressed: service.busy ? null : () => service.download(), child: const Text('Unduh pembaruan')),
      if (service.downloaded) FilledButton(onPressed: service.busy ? null : service.install, child: const Text('Pasang pembaruan')),
    ]),
  ]));
}
