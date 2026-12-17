import 'dart:convert';
import 'dart:typed_data';
import 'chapters.dart';

class ReadingBackup {
  static const maxBytes = 5 * 1024 * 1024;
  static Uint8List encode(List<ReadingRecord> records, {List<FavoriteComic>? favorites}) {
    final data = Uint8List.fromList(utf8.encode(jsonEncode({
      'format': 'komora-history', 'version': favorites == null ? 1 : 2, 'records': records.map((r) => r.toJson()).toList(),
      if (favorites != null) 'favorites': favorites.map((f) => f.toJson()).toList(),
    })));
    if (data.length > maxBytes || records.length > 10000 || (favorites?.length ?? 0) > 10000) throw const FormatException('Backup terlalu besar');
    return data;
  }
  static List<ReadingRecord> decode(List<int> bytes) {
    if (bytes.length > maxBytes) throw const FormatException('Backup terlalu besar');
    final json = jsonDecode(utf8.decode(bytes));
    if (json is! Map<String, dynamic> || json['format'] != 'komora-history' || ![1, 2].contains(json['version']) || json['records'] is! List) throw const FormatException('Format tidak valid');
    final raw = json['records'] as List;
    if (raw.length > 10000) throw const FormatException('Data terlalu banyak');
    final records = <ReadingRecord>[]; final ids = <String>{};
    for (final item in raw) {
      if (item is! Map<String, dynamic> || item['id'] is! String || (item['id'] as String).isEmpty || item['title'] is! String || item['cover'] is! String || item['chapterId'] is! String || item['chapterLabel'] is! String || item['page'] is! int || (item['page'] as int) < 0 || item['finished'] is! List || !(item['finished'] as List).every((e) => e is String) || !ids.add(item['id'] as String)) throw const FormatException('Data riwayat tidak valid');
      final progress = item['chapterProgress'];
      if (progress != null && (progress is! Map || !progress.entries.every((e) => e.key is String && e.value is int && (e.value as int) >= 0 && (e.value as int) <= 100))) {
        throw const FormatException('Progres chapter tidak valid');
      }
      records.add(ReadingRecord.fromJson(item));
    }
    return records;
  }
  static List<FavoriteComic>? decodeFavorites(List<int> bytes) {
    decode(bytes);
    final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    if (json['version'] == 1) return null;
    final raw = json['favorites'];
    if (raw is! List || raw.length > 10000) throw const FormatException('Favorit tidak valid');
    final ids = <String>{}; final result = <FavoriteComic>[];
    for (final item in raw) {
      if (item is! Map<String, dynamic> || item['id'] is! String || (item['id'] as String).isEmpty || item['title'] is! String || item['cover'] is! String || item['description'] is! String || !ids.add(item['id'] as String)) throw const FormatException('Favorit tidak valid');
      result.add(FavoriteComic.fromJson(item));
    }
    return result;
  }
}
