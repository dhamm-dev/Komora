import 'dart:convert';
import 'dart:typed_data';
import 'chapters.dart';

class ReadingBackup {
  static const maxBytes = 5 * 1024 * 1024;
  static Uint8List encode(List<ReadingRecord> records) {
    final data = Uint8List.fromList(utf8.encode(jsonEncode({
      'format': 'komora-history', 'version': 1, 'records': records.map((r) => r.toJson()).toList(),
    })));
    if (data.length > maxBytes || records.length > 10000) throw const FormatException('Riwayat terlalu besar');
    return data;
  }
  static List<ReadingRecord> decode(List<int> bytes) {
    if (bytes.length > maxBytes) throw const FormatException('Backup terlalu besar');
    final json = jsonDecode(utf8.decode(bytes));
    if (json is! Map<String, dynamic> || json['format'] != 'komora-history' || json['version'] != 1 || json['records'] is! List) throw const FormatException('Format tidak valid');
    final raw = json['records'] as List;
    if (raw.length > 10000) throw const FormatException('Data terlalu banyak');
    final records = <ReadingRecord>[]; final ids = <String>{};
    for (final item in raw) {
      if (item is! Map<String, dynamic> || item['id'] is! String || (item['id'] as String).isEmpty || item['title'] is! String || item['cover'] is! String || item['chapterId'] is! String || item['chapterLabel'] is! String || item['page'] is! int || (item['page'] as int) < 0 || item['finished'] is! List || !(item['finished'] as List).every((e) => e is String) || !ids.add(item['id'] as String)) throw const FormatException('Data riwayat tidak valid');
      final progress = item['chapterProgress'];
      if (progress != null && (progress is! Map || !progress.entries.every((e) => e.key is String && e.value is int && (e.value as int) >= 0 && (e.value as int) <= 100))) throw const FormatException('Progres chapter tidak valid');
      records.add(ReadingRecord.fromJson(item));
    }
    return records;
  }
}
