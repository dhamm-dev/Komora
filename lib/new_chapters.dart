import 'dart:convert';
import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

final newChapterChanges = ValueNotifier<int>(0);
const _prefix = 'new_chapter_v1_';
String _key(String comicId, String chapterId) => '$_prefix${sha256.convert(utf8.encode('$comicId\u0000$chapterId'))}';

class NewChapter {
  const NewChapter(this.comicId, this.chapterId, this.label, this.number);
  final String comicId, chapterId, label;
  final num number;
}

class NewChapterStore {
  static Future<List<NewChapter>> all() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final items = <NewChapter>[];
    for (final key in prefs.getKeys().where((key) => key.startsWith(_prefix))) {
      try {
        final value = jsonDecode(prefs.getString(key)!) as Map<String, dynamic>;
        items.add(NewChapter(value['comic'] as String, value['chapter'] as String, value['label'] as String, value['number'] as num));
      } catch (_) { /* Skip malformed entries. */ }
    }
    items.sort((a, b) => b.number.compareTo(a.number));
    return items;
  }
  static Future<void> add(NewChapter item) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key(item.comicId, item.chapterId), jsonEncode({'comic': item.comicId, 'chapter': item.chapterId, 'label': item.label, 'number': item.number}));
    newChapterChanges.value++;
  }
  static Future<void> markOpened(String comicId, String chapterId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key(comicId, chapterId));
    newChapterChanges.value++;
  }
}
