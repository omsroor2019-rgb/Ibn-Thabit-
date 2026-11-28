import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

String _normalizeSearch(String input) {
  var value = input.trim()
      .replaceAll('٬', ',')
      .replaceAll('٫', '.')
      .replaceAll('٠', '0').replaceAll('١', '1').replaceAll('٢', '2')
      .replaceAll('٣', '3').replaceAll('٤', '4').replaceAll('٥', '5')
      .replaceAll('٦', '6').replaceAll('٧', '7').replaceAll('٨', '8')
      .replaceAll('٩', '9')
      .replaceAll('۰', '0').replaceAll('۱', '1').replaceAll('۲', '2')
      .replaceAll('۳', '3').replaceAll('۴', '4').replaceAll('۵', '5')
      .replaceAll('۶', '6').replaceAll('۷', '7').replaceAll('۸', '8')
      .replaceAll('۹', '9');
  if (RegExp(r'^[0-9,]+(?:\.[0-9]{1,2})?$').hasMatch(value)) {
    value = value.replaceAll(',', '');
  }
  return value.toLowerCase();
}

/// Local JSON store. One document keeps related financial records together.
/// Writes are serialized and committed through a temporary file + recovery copy.
class JsonStore {
  JsonStore._();
  static final JsonStore instance = JsonStore._();

  static const int _formatVersion = 1;
  static const int _maxAmountMinor = 0x7fffffffffffffff;

  Map<String, dynamic>? _data;
  String? _filePath;
  Future<void>? _initializing;
  Future<void> _writeQueue = Future<void>.value();

  Future<String> get dataPath async {
    await initialize();
    return _filePath!;
  }

  Future<void> initialize() async {
    if (_data != null) return;
    final pending = _initializing;
    if (pending != null) return pending;
    final future = _load();
    _initializing = future;
    try {
      await future;
    } finally {
      if (identical(_initializing, future)) _initializing = null;
    }
  }

  Future<void> _load() async {
    final root = await getApplicationDocumentsDirectory();
    await root.create(recursive: true);
    _filePath = '${root.path}${Platform.pathSeparator}bin_thabit_data.json';
    final file = File(_filePath!);
    final backup = File('${_filePath!}.bak');
    final temp = File('${_filePath!}.tmp');

    // Recover an interrupted atomic replacement before reading the main file.
    if (!await file.exists() && await backup.exists()) {
      await backup.rename(file.path);
    }
    if (await temp.exists()) {
      try { await temp.delete(); } catch (_) { /* stale temp is not authoritative */ }
    }

    if (!await file.exists()) {
      final fresh = _emptyData();
      await _persist(fresh);
      _data = fresh;
      return;
    }

    try {
      final decoded = jsonDecode(await file.readAsString());
      _data = _validateAndNormalize(decoded);
    } catch (error) {
      // If a previous commit was interrupted or the current file is damaged,
      // keep the damaged copy and try the last known-good atomic recovery copy.
      if (await backup.exists()) {
        final damaged = File('$_filePath.corrupt_${DateTime.now().millisecondsSinceEpoch}');
        try {
          await file.rename(damaged.path);
          await backup.rename(file.path);
          final recovered = jsonDecode(await file.readAsString());
          _data = _validateAndNormalize(recovered);
          return;
        } catch (recoveryError) {
          throw StateError('ملف البيانات غير صالح وتعذر استخدام نسخة الاسترداد. احتُفظ بالملفات: $recoveryError');
        }
      }
      if (error is FormatException) {
        throw FormatException('ملف بيانات بن ثابت غير صالح. لم يتم حذفه أو استبداله: ${error.message}');
      }
      throw StateError('تعذر قراءة ملف بيانات بن ثابت، وتم الاحتفاظ بالملف كما هو: $error');
    }
  }

  Map<String, dynamic> _emptyData() => <String, dynamic>{
    'format': 'bin-thabit-json',
    'version': _formatVersion,
    'created_at': DateTime.now().toUtc().toIso8601String(),
    'updated_at': DateTime.now().toUtc().toIso8601String(),
    'next_party_id': 1,
    'next_transaction_id': 1,
    'next_audit_id': 1,
    'parties': <dynamic>[],
    'transactions': <dynamic>[],
    'audit_logs': <dynamic>[],
  };

  Map<String, dynamic> _validateAndNormalize(Object? value) {
    if (value is! Map) throw const FormatException('محتوى ملف JSON يجب أن يكون كائنًا');
    final map = Map<String, dynamic>.from(value);
    if (map['format'] != 'bin-thabit-json' || map['version'] != _formatVersion) {
      throw const FormatException('صيغة ملف البيانات أو إصداره غير مدعوم');
    }
    for (final key in ['parties', 'transactions', 'audit_logs']) {
      if (map[key] is! List) throw FormatException('القسم $key غير صالح');
      for (final row in map[key] as List) {
        if (row is! Map) throw FormatException('سجل غير صالح في القسم $key');
      }
    }
    final result = _emptyData();
    result.addAll(map);
    result['parties'] = (map['parties'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    result['transactions'] = (map['transactions'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    result['audit_logs'] = (map['audit_logs'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    _validateRecords(result);
    result['next_party_id'] = _nextId(result['parties'] as List, map['next_party_id']);
    result['next_transaction_id'] = _nextId(result['transactions'] as List, map['next_transaction_id']);
    result['next_audit_id'] = _nextId(result['audit_logs'] as List, map['next_audit_id']);
    return result;
  }

  void _validateRecords(Map<String, dynamic> data) {
    final parties = data['parties'] as List<Map<String, dynamic>>;
    final transactions = data['transactions'] as List<Map<String, dynamic>>;
    final partyIds = <int>{};
    final accountNumbers = <int>{};
    for (final party in parties) {
      final id = party['id'];
      final number = party['account_no'];
      final kind = party['kind'];
      if (id is! int || id <= 0 || !partyIds.add(id) || number is! int || !accountNumbers.add(number)) {
        throw const FormatException('معرّف أو رقم حساب مكرر/غير صالح');
      }
      if (kind == 'customer') {
        if (number < 100001 || number > 199999) throw const FormatException('رقم العميل خارج النطاق المحجوز');
      } else if (kind == 'supplier') {
        if (number < 200001) throw const FormatException('رقم المورد خارج النطاق المحجوز');
      } else {
        throw const FormatException('نوع الحساب غير معروف');
      }
      if (party['name'] is! String || (party['name'] as String).trim().isEmpty ||
          party['phone'] is! String || party['address'] is! String || party['notes'] is! String ||
          party['created_at'] is! String) {
        throw const FormatException('بيانات أحد الحسابات غير مكتملة');
      }
      if (party['archived_at'] != null && party['archived_at'] is! String) {
        throw const FormatException('تاريخ أرشفة الحساب غير صالح');
      }
    }

    final transactionIds = <int>{};
    final balances = <String, int>{};
    for (final tx in transactions) {
      final id = tx['id'];
      final amount = tx['amount_minor'];
      final partyId = tx['party_id'];
      final type = tx['type'];
      final currency = tx['currency'];
      if (id is! int || id <= 0 || !transactionIds.add(id) || amount is! int || amount <= 0 || amount > _maxAmountMinor) {
        throw const FormatException('رقم أو مبلغ إحدى الحركات غير صالح');
      }
      if (!['SAR', 'YER'].contains(currency) || tx['note'] is! String ||
          tx['occurred_at'] is! String || tx['created_at'] is! String) {
        throw const FormatException('بيانات إحدى الحركات غير مكتملة');
      }
      if (partyId == null) {
        if (!['expense', 'income'].contains(type)) throw const FormatException('نوع العملية العامة غير صالح');
      } else {
        if (partyId is! int || !partyIds.contains(partyId) || !['charge', 'payment'].contains(type)) {
          throw const FormatException('ارتباط إحدى الحركات بحساب غير صالح');
        }
        if (tx['deleted_at'] == null) {
          final key = '$partyId:$currency';
          balances[key] = (balances[key] ?? 0) + (type == 'charge' ? amount : -amount);
        }
      }
      if (tx['deleted_at'] != null && tx['deleted_at'] is! String) {
        throw const FormatException('تاريخ حذف الحركة غير صالح');
      }
    }
    if (balances.values.any((balance) => balance < 0)) {
      throw const FormatException('النسخة تحتوي على رصيد حساب سالب');
    }

    final auditIds = <int>{};
    for (final audit in data['audit_logs'] as List<Map<String, dynamic>>) {
      final id = audit['id'];
      if (id is! int || id <= 0 || !auditIds.add(id) || audit['entity_type'] is! String ||
          audit['entity_id'] is! int || audit['action'] is! String || audit['details'] is! String ||
          audit['created_at'] is! String) {
        throw const FormatException('سجل التدقيق غير صالح');
      }
    }
  }

  int _nextId(List rows, Object? stored) {
    var maxId = 0;
    for (final row in rows) {
      if (row is Map && row['id'] is num) {
        final id = (row['id'] as num).toInt();
        if (id > maxId) maxId = id;
      }
    }
    final saved = stored is num ? stored.toInt() : 1;
    return saved > maxId ? saved : maxId + 1;
  }

  Future<void> _persist(Map<String, dynamic> value) async {
    final path = _filePath;
    if (path == null) throw StateError('مسار ملف البيانات غير مهيأ');
    final file = File(path);
    final backup = File('$path.bak');
    final temp = File('$path.tmp');
    value['updated_at'] = DateTime.now().toUtc().toIso8601String();
    await temp.writeAsString(const JsonEncoder.withIndent('  ').convert(value), flush: true);
    var movedOld = false;
    try {
      if (await backup.exists()) await backup.delete();
      if (await file.exists()) {
        await file.rename(backup.path);
        movedOld = true;
      }
      await temp.rename(file.path);
      if (await backup.exists()) await backup.delete();
    } catch (_) {
      if (!await file.exists() && movedOld && await backup.exists()) {
        await backup.rename(file.path);
      }
      rethrow;
    } finally {
      if (await temp.exists()) {
        try { await temp.delete(); } catch (_) { /* next start removes stale temp */ }
      }
    }
  }

  Future<T> _write<T>(T Function(Map<String, dynamic> draft) action) async {
    await initialize();
    final previous = _writeQueue;
    final done = Completer<void>();
    _writeQueue = done.future;
    await previous;
    try {
      final draft = jsonDecode(jsonEncode(_data)) as Map<String, dynamic>;
      final result = action(draft);
      await _persist(draft);
      _data = draft;
      return result;
    } finally {
      done.complete();
    }
  }

  Future<Map<String, dynamic>> _readData() async {
    await initialize();
    while (true) {
      final pending = _writeQueue;
      await pending;
      if (identical(pending, _writeQueue)) return _data!;
    }
  }

  List<Map<String, dynamic>> _parties(Map<String, dynamic> data) =>
      (data['parties'] as List).cast<Map<String, dynamic>>();
  List<Map<String, dynamic>> _transactions(Map<String, dynamic> data) =>
      (data['transactions'] as List).cast<Map<String, dynamic>>();
  List<Map<String, dynamic>> _audit(Map<String, dynamic> data) =>
      (data['audit_logs'] as List).cast<Map<String, dynamic>>();

  void _log(Map<String, dynamic> data, String entityType, int entityId, String action, String details) {
    final id = (data['next_audit_id'] as num).toInt();
    data['next_audit_id'] = id + 1;
    _audit(data).add({
      'id': id,
      'entity_type': entityType,
      'entity_id': entityId,
      'action': action,
      'details': details,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  int _balance(List<Map<String, dynamic>> transactions, int partyId, String currency, {int? excludingId}) {
    var total = 0;
    for (final row in transactions) {
      if (row['party_id'] != partyId || row['currency'] != currency || row['deleted_at'] != null || row['id'] == excludingId) continue;
      if (row['type'] == 'charge') total += (row['amount_minor'] as num).toInt();
      if (row['type'] == 'payment') total -= (row['amount_minor'] as num).toInt();
    }
    return total;
  }

  Map<String, Object?> _partyRow(Map<String, dynamic> row, List<Map<String, dynamic>> transactions) {
    final id = (row['id'] as num).toInt();
    return <String, Object?>{
      ...row,
      'balance_sar': _balance(transactions, id, 'SAR'),
      'balance_yer': _balance(transactions, id, 'YER'),
    };
  }

  Map<String, Object?> _joinedTransaction(Map<String, dynamic> tx, List<Map<String, dynamic>> parties) {
    final partyId = tx['party_id'];
    Map<String, dynamic>? party;
    if (partyId != null) {
      for (final item in parties) {
        if (item['id'] == partyId) { party = item; break; }
      }
    }
    return <String, Object?>{
      ...tx,
      'party_name': party?['name'],
      'account_no': party?['account_no'],
      'party_kind': party?['kind'],
      'party_archived_at': party?['archived_at'],
    };
  }

  Future<int> createParty({
    required String kind,
    required String name,
    String phone = '',
    String address = '',
    String notes = '',
  }) async {
    final cleanName = name.trim();
    final cleanPhone = phone.trim();
    final cleanAddress = address.trim();
    final cleanNotes = notes.trim();
    if (cleanName.isEmpty) throw ArgumentError('الاسم مطلوب');
    if (cleanName.length > 120 || cleanPhone.length > 32 || cleanAddress.length > 240 || cleanNotes.length > 1000) {
      throw ArgumentError('بعض بيانات الحساب أطول من الحد المسموح');
    }
    if (kind != 'customer' && kind != 'supplier') throw ArgumentError('نوع الحساب غير صحيح');

    return _write((data) {
      final parties = _parties(data);
      final base = kind == 'customer' ? 100001 : 200001;
      var maxNo = base - 1;
      for (final row in parties) {
        if (row['kind'] == kind && row['account_no'] is num) {
          final number = (row['account_no'] as num).toInt();
          if (number > maxNo) maxNo = number;
        }
      }
      final accountNo = maxNo + 1;
      if (kind == 'customer' && accountNo > 199999) {
        throw StateError('اكتمل نطاق أرقام العملاء المحجوز');
      }
      final id = (data['next_party_id'] as num).toInt();
      data['next_party_id'] = id + 1;
      final now = DateTime.now().toUtc().toIso8601String();
      parties.add({
        'id': id, 'account_no': accountNo, 'kind': kind,
        'name': cleanName, 'phone': cleanPhone, 'address': cleanAddress,
        'notes': cleanNotes, 'created_at': now, 'archived_at': null,
      });
      _log(data, 'party', id, 'create', 'account_no=$accountNo;kind=$kind');
      return id;
    });
  }

  Future<void> updateParty({
    required int id,
    required String name,
    String phone = '',
    String address = '',
    String notes = '',
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('الاسم مطلوب');
    if (cleanName.length > 120 || phone.trim().length > 32 || address.trim().length > 240 || notes.trim().length > 1000) {
      throw ArgumentError('بعض بيانات الحساب أطول من الحد المسموح');
    }
    await _write((data) {
      final row = _parties(data).where((e) => e['id'] == id && e['archived_at'] == null).firstOrNull;
      if (row == null) throw StateError('الحساب غير موجود أو مؤرشف');
      row['name'] = cleanName;
      row['phone'] = phone.trim();
      row['address'] = address.trim();
      row['notes'] = notes.trim();
      _log(data, 'party', id, 'update_profile', 'profile_updated=true');
    });
  }

  Future<List<Map<String, Object?>>> getParties(String kind, {String search = ''}) async {
    if (kind != 'customer' && kind != 'supplier') throw ArgumentError('نوع الحساب غير صحيح');
    final data = await _readData();
    final q = _normalizeSearch(search);
    final parties = _parties(data).where((p) {
      if (p['kind'] != kind || p['archived_at'] != null) return false;
      if (q.isEmpty) return true;
      return [p['name'], p['phone'], p['account_no']].any((v) => (v ?? '').toString().toLowerCase().contains(q));
    }).toList();
    parties.sort((a, b) => (a['name'] as String).toLowerCase().compareTo((b['name'] as String).toLowerCase()));
    return parties.map((row) => _partyRow(row, _transactions(data))).toList();
  }

  Future<Map<String, Object?>?> getParty(int id) async {
    final data = await _readData();
    final row = _parties(data).where((e) => e['id'] == id).firstOrNull;
    return row == null ? null : Map<String, Object?>.from(row);
  }

  Future<Map<String, int>> getBalances(int partyId) async {
    final data = await _readData();
    final transactions = _transactions(data);
    return {'SAR': _balance(transactions, partyId, 'SAR'), 'YER': _balance(transactions, partyId, 'YER')};
  }

  Future<List<Map<String, Object?>>> getPartyTransactions(int partyId) async {
    final data = await _readData();
    final parties = _parties(data);
    final rows = _transactions(data).where((t) => t['party_id'] == partyId && t['deleted_at'] == null).toList();
    rows.sort(_sortTransactions);
    return rows.map((t) => _joinedTransaction(t, parties)).toList();
  }

  Future<int> countParties(String kind) async {
    if (kind != 'customer' && kind != 'supplier') throw ArgumentError('نوع الحساب غير صحيح');
    final data = await _readData();
    return _parties(data).where((p) => p['kind'] == kind && p['archived_at'] == null).length;
  }

  Future<void> addPartyTransaction({
    required int partyId,
    required String type,
    required int amountMinor,
    required String currency,
    required DateTime occurredAt,
    String note = '',
  }) async {
    _validatePartyTransaction(type, amountMinor, currency, note);
    await _write((data) {
      final parties = _parties(data);
      final party = parties.where((p) => p['id'] == partyId).firstOrNull;
      if (party == null) throw StateError('الحساب غير موجود');
      if (party['archived_at'] != null && type != 'payment') {
        throw StateError('الحساب مؤرشف؛ يمكن تسجيل سداد الرصيد المتبقي فقط');
      }
      final transactions = _transactions(data);
      if (type == 'payment' && amountMinor > _balance(transactions, partyId, currency)) {
        throw StateError('المبلغ أكبر من الرصيد المتبقي بهذه العملة');
      }
      final id = (data['next_transaction_id'] as num).toInt();
      data['next_transaction_id'] = id + 1;
      final now = DateTime.now().toUtc().toIso8601String();
      transactions.add({
        'id': id, 'party_id': partyId, 'type': type, 'amount_minor': amountMinor,
        'currency': currency, 'note': note.trim(), 'occurred_at': occurredAt.toUtc().toIso8601String(),
        'created_at': now, 'updated_at': null, 'deleted_at': null,
      });
      _log(data, 'transaction', id, 'create', 'party_id=$partyId;type=$type;amount_minor=$amountMinor;currency=$currency');
    });
  }

  void _validatePartyTransaction(String type, int amountMinor, String currency, String note) {
    if (!['charge', 'payment'].contains(type)) throw ArgumentError('نوع العملية غير صحيح');
    if (amountMinor <= 0 || amountMinor > _maxAmountMinor) throw ArgumentError('أدخل مبلغًا صحيحًا ضمن الحد المسموح');
    if (!['SAR', 'YER'].contains(currency)) throw ArgumentError('العملة غير مدعومة');
    if (note.trim().length > 1000) throw ArgumentError('ملاحظات العملية أطول من الحد المسموح');
  }

  Future<void> updatePartyTransaction({
    required int transactionId,
    required int partyId,
    required String type,
    required int amountMinor,
    required String currency,
    required DateTime occurredAt,
    String note = '',
  }) async {
    _validatePartyTransaction(type, amountMinor, currency, note);
    await _write((data) {
      final transactions = _transactions(data);
      final old = transactions.where((t) => t['id'] == transactionId && t['party_id'] == partyId && t['deleted_at'] == null).firstOrNull;
      if (old == null) throw StateError('العملية غير موجودة أو تم حذفها');
      final party = _parties(data).where((p) => p['id'] == partyId && p['archived_at'] == null).firstOrNull;
      if (party == null) throw StateError('لا يمكن تعديل عملية حساب مؤرشف');
      final oldCurrency = old['currency'] as String;
      if (oldCurrency != currency && _balance(transactions, partyId, oldCurrency, excludingId: transactionId) < 0) {
        throw StateError('لا يمكن نقل العملية إلى عملة أخرى لوجود مدفوعات مرتبطة بالعملة الأصلية');
      }
      final available = _balance(transactions, partyId, currency, excludingId: transactionId);
      final projected = available + (type == 'charge' ? amountMinor : -amountMinor);
      if (projected < 0) throw StateError('لا يمكن أن يتجاوز إجمالي السداد إجمالي الديون المسجلة');
      final oldDetails = 'old_type=${old['type']};old_amount=${old['amount_minor']};old_currency=${old['currency']}';
      old['type'] = type;
      old['amount_minor'] = amountMinor;
      old['currency'] = currency;
      old['note'] = note.trim();
      old['occurred_at'] = occurredAt.toUtc().toIso8601String();
      old['updated_at'] = DateTime.now().toUtc().toIso8601String();
      _log(data, 'transaction', transactionId, 'update', '$oldDetails;new_type=$type;new_amount=$amountMinor;new_currency=$currency');
    });
  }

  Future<void> addGeneralTransaction({
    required String type,
    required int amountMinor,
    required String currency,
    required DateTime occurredAt,
    String note = '',
  }) async {
    _validateGeneralTransaction(type, amountMinor, currency, note);
    await _write((data) {
      final id = (data['next_transaction_id'] as num).toInt();
      data['next_transaction_id'] = id + 1;
      final now = DateTime.now().toUtc().toIso8601String();
      _transactions(data).add({
        'id': id, 'party_id': null, 'type': type, 'amount_minor': amountMinor,
        'currency': currency, 'note': note.trim(), 'occurred_at': occurredAt.toUtc().toIso8601String(),
        'created_at': now, 'updated_at': null, 'deleted_at': null,
      });
      _log(data, 'transaction', id, 'create', 'type=$type;amount_minor=$amountMinor;currency=$currency');
    });
  }

  void _validateGeneralTransaction(String type, int amountMinor, String currency, String note) {
    if (!['expense', 'income'].contains(type) || amountMinor <= 0 || amountMinor > _maxAmountMinor ||
        note.trim().length > 1000 || !['SAR', 'YER'].contains(currency)) {
      throw ArgumentError('بيانات العملية غير صحيحة');
    }
  }

  Future<void> updateGeneralTransaction({
    required int transactionId,
    required String type,
    required int amountMinor,
    required String currency,
    required DateTime occurredAt,
    String note = '',
  }) async {
    _validateGeneralTransaction(type, amountMinor, currency, note);
    await _write((data) {
      final row = _transactions(data).where((t) => t['id'] == transactionId && t['party_id'] == null && t['deleted_at'] == null && ['expense', 'income'].contains(t['type'])).firstOrNull;
      if (row == null) throw StateError('العملية العامة غير موجودة أو محذوفة');
      final old = 'old_type=${row['type']};old_amount=${row['amount_minor']};old_currency=${row['currency']}';
      row['type'] = type;
      row['amount_minor'] = amountMinor;
      row['currency'] = currency;
      row['note'] = note.trim();
      row['occurred_at'] = occurredAt.toUtc().toIso8601String();
      row['updated_at'] = DateTime.now().toUtc().toIso8601String();
      _log(data, 'transaction', transactionId, 'update', '$old;new_type=$type;new_amount=$amountMinor;new_currency=$currency');
    });
  }

  Future<void> softDeleteTransaction(int id) async {
    await _write((data) {
      final row = _transactions(data).where((t) => t['id'] == id && t['deleted_at'] == null).firstOrNull;
      if (row == null) return;
      final partyId = row['party_id'];
      final currency = row['currency'] as String;
      final amount = (row['amount_minor'] as num).toInt();
      if (partyId != null && row['type'] == 'charge') {
        final balance = _balance(_transactions(data), (partyId as num).toInt(), currency);
        if (balance < amount) throw StateError('لا يمكن حذف هذا الدين لأنه مرتبط بمدفوعات مسجلة؛ راجع كشف الحساب أولًا');
      }
      row['deleted_at'] = DateTime.now().toUtc().toIso8601String();
      _log(data, 'transaction', id, 'soft_delete', 'amount_minor=$amount;currency=$currency;party_id=${partyId ?? ''}');
    });
  }

  Future<void> archiveParty(int id) async {
    await _write((data) {
      final row = _parties(data).where((p) => p['id'] == id && p['archived_at'] == null).firstOrNull;
      if (row == null) return;
      row['archived_at'] = DateTime.now().toUtc().toIso8601String();
      _log(data, 'party', id, 'archive', 'preserve_history=true');
    });
  }

  Future<void> restoreParty(int id) async {
    await _write((data) {
      final row = _parties(data).where((p) => p['id'] == id && p['archived_at'] != null).firstOrNull;
      if (row == null) return;
      row['archived_at'] = null;
      _log(data, 'party', id, 'restore', 'account_reopened=true');
    });
  }

  Future<List<Map<String, Object?>>> getArchivedParties(String kind) async {
    final data = await _readData();
    final rows = _parties(data).where((p) => p['kind'] == kind && p['archived_at'] != null).toList()
      ..sort((a, b) => (b['archived_at'] as String).compareTo(a['archived_at'] as String));
    return rows.map((p) => Map<String, Object?>.from(p)).toList();
  }

  Future<Map<String, int>> getDashboardTotals(String kind) async {
    final data = await _readData();
    final ids = _parties(data).where((p) => p['kind'] == kind).map((p) => p['id']).toSet();
    var sar = 0;
    var yer = 0;
    for (final tx in _transactions(data)) {
      if (!ids.contains(tx['party_id']) || tx['deleted_at'] != null) continue;
      final amount = (tx['amount_minor'] as num).toInt() * (tx['type'] == 'charge' ? 1 : -1);
      if (tx['currency'] == 'SAR') sar += amount;
      if (tx['currency'] == 'YER') yer += amount;
    }
    return {'SAR': sar, 'YER': yer};
  }

  int _sortTransactions(Map<String, dynamic> a, Map<String, dynamic> b) {
    final dateCompare = (b['occurred_at'] as String).compareTo(a['occurred_at'] as String);
    return dateCompare != 0 ? dateCompare : (b['id'] as num).compareTo(a['id'] as num);
  }

  Future<List<Map<String, Object?>>> getRecentTransactions({int limit = 12}) async {
    final data = await _readData();
    final rows = _transactions(data).where((t) => t['deleted_at'] == null).toList()..sort(_sortTransactions);
    return rows.take(limit).map((t) => _joinedTransaction(t, _parties(data))).toList();
  }

  Future<Map<String, int>> getGeneralTotals(String currency) async {
    final data = await _readData();
    final result = <String, int>{'expense': 0, 'income': 0};
    for (final tx in _transactions(data)) {
      if (tx['party_id'] != null || tx['deleted_at'] != null || tx['currency'] != currency) continue;
      final type = tx['type'] as String;
      if (result.containsKey(type)) result[type] = result[type]! + (tx['amount_minor'] as num).toInt();
    }
    return result;
  }

  Future<List<Map<String, Object?>>> getAllTransactions({
    String search = '',
    String? currency,
    DateTime? fromInclusive,
    DateTime? toExclusive,
  }) async {
    if (currency != null && !['SAR', 'YER'].contains(currency)) throw ArgumentError('العملة غير مدعومة');
    final data = await _readData();
    final q = _normalizeSearch(search);
    final from = fromInclusive?.toUtc().toIso8601String();
    final to = toExclusive?.toUtc().toIso8601String();
    final rows = _transactions(data).where((tx) {
      if (tx['deleted_at'] != null) return false;
      if (currency != null && tx['currency'] != currency) return false;
      final date = tx['occurred_at'] as String;
      if (from != null && date.compareTo(from) < 0) return false;
      if (to != null && date.compareTo(to) >= 0) return false;
      if (q.isNotEmpty) {
        final party = _parties(data).where((p) => p['id'] == tx['party_id']).firstOrNull;
        final searchable = [
          party?['name'], party?['phone'], party?['account_no'], tx['note'],
          tx['amount_minor'], '${(tx['amount_minor'] as num) / 100}', date, tx['currency'], tx['type'],
        ].map((v) => (v ?? '').toString().toLowerCase()).join(' ');
        if (!searchable.contains(q)) return false;
      }
      return true;
    }).toList()..sort(_sortTransactions);
    return rows.map((t) => _joinedTransaction(t, _parties(data))).toList();
  }

  Future<List<int>> createConsistentSnapshot() async {
    final data = await _readData();
    return utf8.encode(const JsonEncoder.withIndent('  ').convert(data));
  }

  Future<void> replaceFromJsonBytes(List<int> bytes) async {
    if (bytes.isEmpty || bytes.length > 64 * 1024 * 1024) throw const FormatException('ملف النسخة فارغ أو يتجاوز الحد المسموح');
    final decoded = jsonDecode(utf8.decode(bytes));
    final Map<String, dynamic> validated;
    if (decoded is Map && decoded['format'] == 'bin-thabit-backup-json') {
      if (decoded['version'] != 1) throw const FormatException('إصدار ملف النسخة غير مدعوم');
      validated = _validateAndNormalize(decoded['data']);
    } else {
      validated = _validateAndNormalize(decoded);
    }

    try {
      await initialize();
    } catch (_) {
      // An explicit restore can replace an unreadable current JSON file. The
      // damaged file is archived first; it is never silently discarded.
      final path = _filePath;
      if (path == null) rethrow;
      final previous = _writeQueue;
      final done = Completer<void>();
      _writeQueue = done.future;
      await previous;
      try {
        final current = File(path);
        if (await current.exists()) {
          await current.rename('$path.corrupt_${DateTime.now().millisecondsSinceEpoch}');
        }
        final recovery = File('$path.bak');
        if (await recovery.exists()) {
          await recovery.rename('$path.recovery_${DateTime.now().millisecondsSinceEpoch}');
        }
        await _persist(validated);
        _data = validated;
      } finally {
        done.complete();
      }
      return;
    }

    await _write((draft) {
      draft
        ..clear()
        ..addAll(validated);
      return true;
    });
  }

  Future<void> restoreLatestSnapshot(List<int> bytes) => replaceFromJsonBytes(bytes);

  Future<void> close() async { await _writeQueue; }
  Future<void> reopen() => initialize();
}

extension _FirstOrNullExtension<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    return iterator.moveNext() ? iterator.current : null;
  }
}
