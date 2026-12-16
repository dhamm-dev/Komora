import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('dev.dhamm.komora/updates');
const _repo = 'dhamm-dev/Komora';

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
  UpdateInfo? available;
  String message = 'Belum memeriksa pembaruan.';
  bool busy = false, downloaded = false;
  double? progress;

  Future<void> check() async {
    if (busy) return;
    busy = true; message = 'Memeriksa pembaruan...'; notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
    try {
      final installed = await _channel.invokeMethod<String>('version') ?? '';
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
      final wasDownloaded = available?.version == version && downloaded;
      available = UpdateInfo(version, data['body'] as String? ?? '', url.toString(), digest.substring(7).toLowerCase(), size);
      downloaded = wasDownloaded; message = wasDownloaded ? 'Unduhan terverifikasi. Siap dipasang.' : 'Pembaruan $version tersedia.';
    } catch (_) { available = null; downloaded = false; message = 'Pembaruan tidak dapat diperiksa. Periksa koneksi dan coba lagi.'; }
    finally { client.close(force: true); busy = false; notifyListeners(); }
  }

  Future<String> network() async => await _channel.invokeMethod<String>('network') ?? 'none';

  Future<void> download() async {
    final update = available; if (update == null || busy) return;
    busy = true; progress = 0; message = 'Mengunduh pembaruan...'; notifyListeners();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    File? file;
    try {
      final path = await _channel.invokeMethod<String>('path');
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
      final sink = file.openWrite(); var received = 0;
      try {
        await for (final bytes in response.timeout(const Duration(seconds: 30))) {
          received += bytes.length; if (received > update.size) throw const FormatException('Ukuran APK tidak sesuai');
          sink.add(bytes); progress = received / update.size; notifyListeners();
        }
      } finally { await sink.close(); }
      if (received != update.size || (await sha256.bind(file.openRead()).first).toString() != update.digest) throw const FormatException('Verifikasi APK gagal');
      downloaded = true; message = 'Unduhan terverifikasi. Siap dipasang.';
    } catch (_) { if (file != null && await file.exists()) await file.delete(); downloaded = false; message = 'Unduhan gagal atau verifikasi APK tidak cocok.'; }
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
      if (service.available != null && !service.downloaded) FilledButton(onPressed: service.busy ? null : service.download, child: const Text('Unduh pembaruan')),
      if (service.downloaded) FilledButton(onPressed: service.busy ? null : service.install, child: const Text('Pasang pembaruan')),
    ]),
  ]));
}
