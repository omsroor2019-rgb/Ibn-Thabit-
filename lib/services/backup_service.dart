import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/json_store.dart';

/// Plain JSON import/export. The file is intentionally human-readable;
/// application PIN protects access to the app, not encryption of this file.
class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();
  static const String backupExtension = 'json';
  static const int _maxBackupBytes = 64 * 1024 * 1024;
  bool _restoreInProgress = false;

  Future<Uint8List> createPortableBackup() async {
    final snapshot = await JsonStore.instance.createConsistentSnapshot();
    if (snapshot.length > _maxBackupBytes) throw StateError('حجم ملف البيانات تجاوز الحد المسموح للنسخة');
    final source = jsonDecode(utf8.decode(snapshot));
    final prefs = await SharedPreferences.getInstance();
    final profile = <String, String>{};
    for (final key in ['store_name', 'store_phone', 'store_address', 'store_activity', 'theme_mode']) {
      final value = prefs.getString(key);
      if (value != null) profile[key] = value;
    }
    final envelope = <String, dynamic>{
      'format': 'bin-thabit-backup-json',
      'version': 1,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'profile': profile,
      'data': source,
    };
    return Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent('  ').convert(envelope)));
  }

  Future<void> sharePortableBackup() async {
    final bytes = await createPortableBackup();
    final temp = await getTemporaryDirectory();
    final file = File('${temp.path}${Platform.pathSeparator}bin_thabit_${DateTime.now().millisecondsSinceEpoch}.json');
    await file.writeAsBytes(bytes, flush: true);
    await _cleanupOldSharedBackups(temp);
    await SharePlus.instance.share(ShareParams(
      title: 'نسخة احتياطية - بن ثابت',
      text: 'ملف بيانات JSON لتطبيق بن ثابت. احتفظ به في مكان آمن؛ الملف غير مشفر.',
      files: [XFile(file.path, mimeType: 'application/json')],
    ));
  }

  Future<void> _cleanupOldSharedBackups(Directory directory) async {
    if (!await directory.exists()) return;
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    await for (final item in directory.list()) {
      if (item is! File || !item.uri.pathSegments.last.startsWith('bin_thabit_') || !item.path.endsWith('.json')) continue;
      try {
        if ((await item.lastModified()).isBefore(cutoff)) await item.delete();
      } catch (_) { /* cleanup is best effort */ }
    }
  }

  Future<bool> restoreFromPicker() async {
    if (_restoreInProgress) throw StateError('هناك عملية استعادة قيد التنفيذ');
    _restoreInProgress = true;
    try {
      final picked = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['json']);
      if (picked == null) return false;
      final length = picked.lengthSync() ?? await picked.length();
      if (length == null || length <= 0 || length > _maxBackupBytes) {
        throw const FormatException('ملف النسخة فارغ أو أكبر من الحد المسموح');
      }
      final bytes = await picked.readAsBytes();
      await JsonStore.instance.replaceFromJsonBytes(bytes);
      await _restoreProfile(bytes);
      return true;
    } finally {
      _restoreInProgress = false;
    }
  }

  Future<void> createLocalBackup() async {
    final bytes = await createPortableBackup();
    final docs = await getApplicationDocumentsDirectory();
    final folder = Directory('${docs.path}${Platform.pathSeparator}bin_thabit_backups');
    await folder.create(recursive: true);
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final file = File('${folder.path}${Platform.pathSeparator}backup_$stamp.json');
    final temp = File('${file.path}.tmp');
    try {
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } finally {
      if (await temp.exists()) {
        try { await temp.delete(); } catch (_) { /* stale file is ignored */ }
      }
    }
    final backups = folder.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
      ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    for (final old in backups.skip(7)) {
      try { await old.delete(); } catch (_) { /* retain other backups */ }
    }
  }

  Future<void> restoreLatestLocalBackup() async {
    if (_restoreInProgress) throw StateError('هناك عملية استعادة قيد التنفيذ');
    _restoreInProgress = true;
    try {
      final docs = await getApplicationDocumentsDirectory();
      final folder = Directory('${docs.path}${Platform.pathSeparator}bin_thabit_backups');
      if (!await folder.exists()) throw const FormatException('لا توجد نسخة احتياطية على هذا الجهاز');
      final backups = folder.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
        ..sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
      if (backups.isEmpty) throw const FormatException('لا توجد نسخة احتياطية على هذا الجهاز');
      final file = backups.first;
      if (await file.length() > _maxBackupBytes) throw const FormatException('ملف النسخة أكبر من الحد المسموح');
      final bytes = await file.readAsBytes();
      await JsonStore.instance.replaceFromJsonBytes(bytes);
      await _restoreProfile(bytes);
    } finally {
      _restoreInProgress = false;
    }
  }

  Future<void> _restoreProfile(List<int> bytes) async {
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map || decoded['format'] != 'bin-thabit-backup-json' || decoded['profile'] is! Map) return;
    const allowed = {'store_name', 'store_phone', 'store_address', 'store_activity', 'theme_mode'};
    final prefs = await SharedPreferences.getInstance();
    for (final entry in (decoded['profile'] as Map).entries) {
      if (entry.key is String && allowed.contains(entry.key) && entry.value is String && (entry.value as String).length <= 500) {
        await prefs.setString(entry.key as String, entry.value as String);
      }
    }
  }
}
