import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import 'chapters.dart';
import 'notification_history.dart';
import 'new_chapters.dart';
import 'offline.dart';
import 'updater.dart';

const chapterNotificationsEnabled = 'chapter_notifications_enabled';
const _taskName = 'favorite_chapter_check';
const _workName = 'favorite_chapter_periodic';
final notificationNavigatorKey = GlobalKey<NavigatorState>();
final updateNotificationOpens = ValueNotifier<int>(0);
final _notifications = FlutterLocalNotificationsPlugin();

Future<void> requestDownloadNotificationPermission() async {
  if (!Platform.isAndroid) return;
  try {
    final android = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
  } catch (_) { /* Downloads can still run without notification permission. */ }
}

String chapterBaselineKey(String comicId) =>
    'chapter_baseline_${sha256.convert(utf8.encode(comicId))}';

@pragma('vm:entry-point')
void chapterNotificationDispatcher() {
  Workmanager().executeTask((task, input) async {
    try {
      await _initializeNotifications();
      if (task == _taskName) {
        await checkFavoriteChapters();
      } else if (task == offlineWorkerTask) {
        return await OfflineManager.instance.runBackgroundQueue();
      } else if (task == updateCheckTask || task == updateDownloadTask) {
        return await runBackgroundUpdate(checkOnly: task == updateCheckTask);
      }
      return true;
    } catch (_) {
      return false;
    }
  });
}

Future<void> _initializeNotifications({void Function(String?)? onTap}) async {
  await _notifications.initialize(
    const InitializationSettings(android: AndroidInitializationSettings('ic_notification')),
    onDidReceiveNotificationResponse: (response) {
      if (response.actionId == 'cancel_offline') { OfflineManager.instance.cancel(); return; }
      onTap?.call(response.payload);
    },
  );
}

void _openComic(String? payload) {
  if (payload == null) return;
  if (payload == 'komora_update') { updateNotificationOpens.value++; return; }
  try {
    final data = jsonDecode(payload) as Map<String, dynamic>;
    final comic = FavoriteComic.fromJson(data);
    if (data['notificationId'] is String) NotificationHistory.markRead(data['notificationId'] as String);
    notificationNavigatorKey.currentState?.push(MaterialPageRoute<void>(
      builder: (_) => ChapterListPage(id: comic.id, title: comic.title, cover: comic.cover, description: comic.description),
    ));
  } catch (_) {
    // Ignore a malformed or outdated notification payload.
  }
}

Future<void> initializeChapterNotifications() async {
  if (!Platform.isAndroid) return;
  await _initializeNotifications(onTap: _openComic);
  await Workmanager().initialize(chapterNotificationDispatcher);
  final launch = await _notifications.getNotificationAppLaunchDetails();
  if (launch?.didNotificationLaunchApp == true) {
    final response = launch?.notificationResponse;
    if (response?.actionId == 'cancel_offline') {
      OfflineManager.instance.cancel();
      return;
    }
    final payload = response?.payload;
    if (notificationNavigatorKey.currentState != null) {
      _openComic(payload);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _openComic(payload));
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }
}

Future<bool> setChapterNotifications(bool enabled) async {
  if (!Platform.isAndroid) return false;
  final prefs = await SharedPreferences.getInstance();
  if (!enabled) {
    await prefs.setBool(chapterNotificationsEnabled, false);
    await Workmanager().cancelByUniqueName(_workName);
    return true;
  }
  final android = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  if (await android?.requestNotificationsPermission() == false ||
      await android?.areNotificationsEnabled() == false) {
    return false;
  }
  // Start afresh on re-enabling, so chapters published while disabled are not alerts.
  for (final key in prefs.getKeys().where((key) => key.startsWith('chapter_baseline_'))) {
    await prefs.remove(key);
  }
  await prefs.setBool(chapterNotificationsEnabled, true);
  try {
    await Workmanager().registerPeriodicTask(
      _workName, _taskName,
      frequency: const Duration(hours: 6),
      initialDelay: const Duration(hours: 6),
      constraints: Constraints(networkType: NetworkType.connected),
      existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
    );
    await checkFavoriteChapters();
  } catch (_) {
    await prefs.setBool(chapterNotificationsEnabled, false);
    await Workmanager().cancelByUniqueName(_workName);
    rethrow;
  }
  return true;
}

/// Returns unseen chapter IDs; a missing baseline means first observation only.
List<ChapterData> newFavoriteChapters(List<ChapterData> chapters, Set<String>? known) {
  if (known == null) return [];
  final emitted = <String>{};
  return chapters.where((chapter) => chapter.id.isNotEmpty &&
      !known.contains(chapter.id) && emitted.add(chapter.id)).toList();
}

Future<void> primeFavoriteChapterBaseline(FavoriteComic comic) async {
  if (isRemovedSource(comic.id)) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final key = chapterBaselineKey(comic.id);
    if (!(prefs.getBool(chapterNotificationsEnabled) ?? false) || prefs.containsKey(key)) return;
    final chapters = await ChapterApi().list(comic.id).timeout(const Duration(seconds: 30));
    await prefs.reload();
    if (!(prefs.getBool(chapterNotificationsEnabled) ?? false) || prefs.containsKey(key) ||
        !(await FavoriteStore.all()).any((favorite) => favorite.id == comic.id)) {
      return;
    }
    final ids = chapters.map((chapter) => chapter.id).where((id) => id.isNotEmpty).toSet();
    if (ids.isNotEmpty) await prefs.setStringList(key, ids.toList());
  } catch (_) {
    // The periodic check will establish a baseline when the source is reachable.
  }
}

Future<void> checkFavoriteChapters() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  if (!(prefs.getBool(chapterNotificationsEnabled) ?? false)) return;
  final favorites = await FavoriteStore.all();
  final api = ChapterApi();
  for (final comic in favorites) {
    if (isRemovedSource(comic.id)) continue;
    try {
      await prefs.reload();
      if (!(prefs.getBool(chapterNotificationsEnabled) ?? false)) return;
      final chapters = await api.list(comic.id).timeout(const Duration(seconds: 30));
      // An empty or invalid source response must not erase the last good baseline.
      if (chapters.isEmpty) continue;
      final key = chapterBaselineKey(comic.id);
      final stored = prefs.getStringList(key);
      final known = stored?.toSet();
      if (known == null) {
        await prefs.setStringList(key, chapters.map((chapter) => chapter.id).where((id) => id.isNotEmpty).toSet().toList());
        continue;
      }
      for (final chapter in newFavoriteChapters(chapters, known)) {
        final android = _notifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        if (await android?.areNotificationsEnabled() == false) return;
        final hash = sha256.convert(utf8.encode('${comic.id}\u0000${chapter.id}')).bytes;
        final notificationId = ((hash[0] & 0x7f) << 24) | (hash[1] << 16) | (hash[2] << 8) | hash[3];
        final historyId = notificationHistoryId(comic.id, chapter.id);
        await NewChapterStore.add(NewChapter(comic.id, chapter.id, chapter.label, chapter.number));
        await NotificationHistory.add(ChapterNotification(id: historyId, comic: comic,
          chapterLabel: chapter.label, createdAt: DateTime.now()));
        await _notifications.show(
          notificationId, '📖 Chapter baru tersedia!', '${comic.title} · ${chapter.label}',
          const NotificationDetails(android: AndroidNotificationDetails('new_chapters', 'Chapter baru', channelDescription: 'Chapter baru dari komik favorit', importance: Importance.defaultImportance)),
          payload: jsonEncode({...comic.toJson(), 'notificationId': historyId}),
        );
        known.add(chapter.id);
        await prefs.setStringList(key, known.toList());
      }
    } catch (_) {
      // Other favorites can still be checked; this title will retry next time.
    }
  }
}
