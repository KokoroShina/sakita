import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/category_model.dart';
import '../../../core/models/transaction_item.dart';
import '../../../core/models/wallet.dart';

/// Layanan backup & restore lokal mandiri (Offline-First) dalam format
/// JSON (snapshot penuh seluruh tabel) dan CSV (transaksi, RFC 4180).
class BackupService {
  BackupService(this._db);

  final DatabaseHelper _db;

  static const String backupFormatId = 'sakita_backup';
  static const int backupFormatVersion = 1;

  /// Kolom yang dikenali per tabel (kolom asing diabaikan saat import JSON).
  static const Map<String, List<String>> tableColumns = {
    'wallets': [
      'id',
      'name',
      'type',
      'balance',
      'package_name_hint',
      'created_at',
      'updated_at',
    ],
    'categories': ['id', 'name', 'type', 'icon', 'color_hex', 'is_default'],
    'transactions': [
      'id',
      'wallet_id',
      'target_wallet_id',
      'category_id',
      'type',
      'amount',
      'merchant_name',
      'note',
      'source',
      'needs_review',
      'transaction_date',
      'raw_payload',
      'created_at',
    ],
    'offline_queue': [
      'id',
      'source',
      'raw_text',
      'image_path',
      'package_name',
      'status',
      'retry_count',
      'created_at',
    ],
    'monthly_budgets': [
      'id',
      'year_month',
      'total_limit',
      'fixed_expenses',
      'created_at',
    ],
  };

  static const Map<String, List<String>> _requiredColumns = {
    'wallets': ['id', 'name', 'type', 'created_at', 'updated_at'],
    'categories': ['id', 'name', 'type', 'icon'],
    'transactions': [
      'id',
      'wallet_id',
      'type',
      'amount',
      'source',
      'transaction_date',
      'created_at',
    ],
    'offline_queue': ['source', 'raw_text', 'created_at'],
    'monthly_budgets': ['year_month', 'total_limit', 'created_at'],
  };

  /// Header CSV transaksi (lengkap agar dapat di-import kembali tanpa
  /// kehilangan data).
  static const List<String> csvHeaders = [
    'id',
    'transaction_date',
    'type',
    'amount',
    'wallet_id',
    'wallet_name',
    'wallet_type',
    'wallet_balance',
    'wallet_package_hint',
    'target_wallet_id',
    'target_wallet_name',
    'target_wallet_type',
    'target_wallet_balance',
    'target_wallet_package_hint',
    'category_id',
    'category_name',
    'category_type',
    'category_icon',
    'category_color_hex',
    'merchant_name',
    'note',
    'source',
    'needs_review',
    'raw_payload',
    'created_at',
  ];

  static const Set<String> _walletTypes = {'bank', 'ewallet', 'cash'};
  static const Set<String> _transactionTypes = {
    'expense',
    'income',
    'transfer',
  };
  static const Set<String> _categoryTypes = {'expense', 'income'};
  static const Set<String> _sources = {'notification', 'natural_text', 'manual'};

  // ===========================================================================
  // JSON
  // ===========================================================================

  /// Mengekspor snapshot penuh database + metadata versi ke JSON terformat.
  Future<String> exportToJsonString() async {
    final snapshot = await _db.exportFullDatabase();
    final payload = <String, dynamic>{
      'format': backupFormatId,
      'backup_version': backupFormatVersion,
      'app_name': AppConstants.appName,
      'db_version': AppConstants.dbVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'record_counts': {
        for (final entry in snapshot.entries) entry.key: entry.value.length,
      },
      'data': snapshot,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Memvalidasi struktur JSON backup lalu memulihkan seluruh tabel
  /// (menggantikan data yang ada secara atomik).
  Future<void> importFromJsonString(String jsonContent) async {
    final snapshot = parseJsonBackup(jsonContent);
    await _db.importFullDatabase(snapshot);
  }

  /// Parse & validasi JSON backup menjadi snapshot siap import.
  /// Melempar [FormatException] bila struktur tidak valid.
  static Map<String, List<Map<String, dynamic>>> parseJsonBackup(
    String jsonContent,
  ) {
    final content = _stripBom(jsonContent).trim();
    if (content.isEmpty) {
      throw const FormatException('File backup kosong.');
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(content);
    } on FormatException catch (e) {
      throw FormatException('File backup bukan JSON yang valid: ${e.message}');
    }
    if (decoded is! Map) {
      throw const FormatException('Struktur backup JSON tidak valid.');
    }

    final Map<dynamic, dynamic> rawData;
    if (decoded.containsKey('data')) {
      final format = decoded['format'];
      if (format != null && format != backupFormatId) {
        throw FormatException('Format backup tidak dikenali: $format');
      }
      final version = decoded['backup_version'];
      if (version is num && version.toInt() > backupFormatVersion) {
        throw FormatException(
          'Versi backup ($version) lebih baru dari yang didukung aplikasi ini '
          '($backupFormatVersion). Perbarui aplikasi terlebih dahulu.',
        );
      }
      final data = decoded['data'];
      if (data is! Map) {
        throw const FormatException('Bagian "data" pada backup tidak valid.');
      }
      rawData = data;
    } else {
      rawData = decoded;
    }

    if (!rawData.containsKey('wallets') ||
        !rawData.containsKey('transactions')) {
      throw const FormatException(
        'Backup tidak memuat tabel wajib (wallets & transactions).',
      );
    }

    final result = <String, List<Map<String, dynamic>>>{};
    for (final entry in tableColumns.entries) {
      final table = entry.key;
      final raw = rawData[table];
      if (raw == null) {
        result[table] = <Map<String, dynamic>>[];
        continue;
      }
      if (raw is! List) {
        throw FormatException('Tabel "$table" pada backup harus berupa daftar.');
      }
      final required = _requiredColumns[table] ?? const <String>[];
      final rows = <Map<String, dynamic>>[];
      for (var i = 0; i < raw.length; i++) {
        final row = raw[i];
        if (row is! Map) {
          throw FormatException('Baris ${i + 1} tabel "$table" tidak valid.');
        }
        final clean = <String, dynamic>{};
        for (final column in entry.value) {
          if (row.containsKey(column)) {
            clean[column] = _normalizeJsonValue(row[column]);
          }
        }
        for (final column in required) {
          if (clean[column] == null) {
            throw FormatException(
              'Kolom wajib "$column" kosong pada baris ${i + 1} '
              'tabel "$table".',
            );
          }
        }
        rows.add(clean);
      }
      result[table] = rows;
    }
    return result;
  }

  static Object? _normalizeJsonValue(Object? value) {
    if (value == null || value is String || value is int) return value;
    if (value is bool) return value ? 1 : 0;
    if (value is double) {
      return value == value.truncateToDouble() ? value.toInt() : value;
    }
    if (value is num) return value;
    return value.toString();
  }

  // ===========================================================================
  // CSV
  // ===========================================================================

  /// Escape satu field CSV sesuai RFC 4180.
  static String escapeCsvField(Object? value) {
    if (value == null) return '';
    final text = value.toString();
    final needsQuoting =
        text.contains(',') ||
        text.contains('"') ||
        text.contains('\n') ||
        text.contains('\r') ||
        text.startsWith(' ') ||
        text.endsWith(' ');
    if (!needsQuoting) return text;
    return '"${text.replaceAll('"', '""')}"';
  }

  /// Parser CSV RFC 4180: mendukung field berkutip, koma/baris baru di dalam
  /// kutip, kutip ganda yang di-escape (`""`), serta akhir baris CRLF/LF/CR.
  /// Baris kosong diabaikan.
  static List<List<String>> parseCsv(String input) {
    final text = _stripBom(input);
    final rows = <List<String>>[];
    var row = <String>[];
    final field = StringBuffer();
    var inQuotes = false;
    var rowHasContent = false;
    var i = 0;

    while (i < text.length) {
      final c = text[i];
      if (inQuotes) {
        if (c == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            field.write('"');
            i += 2;
            continue;
          }
          inQuotes = false;
          i++;
          continue;
        }
        field.write(c);
        i++;
        continue;
      }

      if (c == '"') {
        inQuotes = true;
        rowHasContent = true;
        i++;
      } else if (c == ',') {
        row.add(field.toString());
        field.clear();
        rowHasContent = true;
        i++;
      } else if (c == '\r' || c == '\n') {
        if (rowHasContent) {
          row.add(field.toString());
          rows.add(row);
        }
        field.clear();
        row = <String>[];
        rowHasContent = false;
        if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') {
          i++;
        }
        i++;
      } else {
        field.write(c);
        rowHasContent = true;
        i++;
      }
    }

    if (inQuotes) {
      throw const FormatException(
        'CSV tidak valid: terdapat tanda kutip yang tidak ditutup.',
      );
    }
    if (rowHasContent) {
      row.add(field.toString());
      rows.add(row);
    }
    return rows;
  }

  /// Mengekspor seluruh transaksi (urut terlama → terbaru) beserta info
  /// dompet & kategori ke CSV RFC 4180 (CRLF).
  Future<String> exportTransactionsToCsvString() async {
    final wallets = <int, Wallet>{
      for (final w in await _db.getWallets())
        if (w.id != null) w.id!: w,
    };
    final categories = <int, CategoryModel>{
      for (final c in await _db.getCategories())
        if (c.id != null) c.id!: c,
    };
    final transactions = (await _db.getTransactions()).reversed.toList();

    final buffer = StringBuffer()
      ..write(csvHeaders.join(','))
      ..write('\r\n');

    for (final tx in transactions) {
      final wallet = wallets[tx.walletId];
      final target = tx.targetWalletId == null
          ? null
          : wallets[tx.targetWalletId];
      final category = tx.categoryId == null
          ? null
          : categories[tx.categoryId];

      final values = <Object?>[
        tx.id,
        tx.transactionDate,
        tx.type,
        tx.amount,
        tx.walletId,
        wallet?.name,
        wallet?.type,
        wallet?.balance,
        wallet?.packageNameHint,
        tx.targetWalletId,
        target?.name,
        target?.type,
        target?.balance,
        target?.packageNameHint,
        tx.categoryId,
        category?.name,
        category?.type,
        category?.icon,
        category?.colorHex,
        tx.merchantName,
        tx.note,
        tx.source,
        tx.needsReview ? 1 : 0,
        tx.rawPayload,
        tx.createdAt,
      ];
      buffer
        ..write(values.map(escapeCsvField).join(','))
        ..write('\r\n');
    }
    return buffer.toString();
  }

  /// Mengimpor transaksi dari CSV: memastikan dompet/kategori tersedia
  /// (dibuat otomatis bila belum ada), memasukkan transaksi ke SQLite sambil
  /// menyesuaikan saldo, dan melewati transaksi duplikat yang sudah ada.
  ///
  /// Dompet yang baru dibuat oleh proses import akan disetel saldonya sama
  /// dengan kolom `wallet_balance` hasil export, sehingga restore ke perangkat
  /// bersih menghasilkan saldo identik.
  ///
  /// Mengembalikan jumlah transaksi yang berhasil dimasukkan.
  Future<int> importTransactionsFromCsvString(String csvContent) async {
    final rows = parseCsv(csvContent);
    if (rows.isEmpty) {
      throw const FormatException('File CSV kosong.');
    }

    final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
    final columnIndex = <String, int>{};
    for (var i = 0; i < header.length; i++) {
      columnIndex.putIfAbsent(header[i], () => i);
    }
    for (final required in const ['transaction_date', 'type', 'amount']) {
      if (!columnIndex.containsKey(required)) {
        throw FormatException(
          'Kolom wajib "$required" tidak ditemukan pada header CSV.',
        );
      }
    }

    // ---- Fase 1: validasi & parse seluruh baris (tanpa menulis DB) ----
    final drafts = <_CsvTransactionDraft>[];
    for (var r = 1; r < rows.length; r++) {
      final row = rows[r];
      String? raw(String column) {
        final index = columnIndex[column];
        if (index == null || index >= row.length) return null;
        final value = row[index];
        return value.isEmpty ? null : value;
      }

      String? trimmed(String column) {
        final value = raw(column)?.trim();
        return (value == null || value.isEmpty) ? null : value;
      }

      final rowLabel = 'baris data ke-$r';

      final type = trimmed('type')?.toLowerCase();
      if (type == null || !_transactionTypes.contains(type)) {
        throw FormatException(
          'Tipe transaksi tidak valid ("${raw('type') ?? ''}") pada $rowLabel.',
        );
      }

      final amount = _parseAmount(trimmed('amount'));
      if (amount == null || amount <= 0) {
        throw FormatException(
          'Nominal tidak valid ("${raw('amount') ?? ''}") pada $rowLabel.',
        );
      }

      final transactionDate = _normalizeIsoDate(trimmed('transaction_date'));
      if (transactionDate == null) {
        throw FormatException(
          'Tanggal transaksi tidak valid '
          '("${raw('transaction_date') ?? ''}") pada $rowLabel.',
        );
      }

      final walletType = trimmed('wallet_type')?.toLowerCase();
      final targetWalletType = trimmed('target_wallet_type')?.toLowerCase();
      final categoryType = trimmed('category_type')?.toLowerCase();
      final source = trimmed('source')?.toLowerCase();

      drafts.add(
        _CsvTransactionDraft(
          type: type,
          amount: amount,
          transactionDate: transactionDate,
          createdAt:
              _normalizeIsoDate(trimmed('created_at')) ??
              DateTime.now().toUtc().toIso8601String(),
          walletName: trimmed('wallet_name'),
          walletType: _walletTypes.contains(walletType) ? walletType : null,
          walletBalance: _parseSignedInt(trimmed('wallet_balance')),
          walletPackageHint: trimmed('wallet_package_hint'),
          targetWalletName: trimmed('target_wallet_name'),
          targetWalletType: _walletTypes.contains(targetWalletType)
              ? targetWalletType
              : null,
          targetWalletBalance: _parseSignedInt(
            trimmed('target_wallet_balance'),
          ),
          targetWalletPackageHint: trimmed('target_wallet_package_hint'),
          categoryName: trimmed('category_name'),
          categoryType: _categoryTypes.contains(categoryType)
              ? categoryType
              : null,
          categoryIcon: trimmed('category_icon'),
          categoryColorHex: trimmed('category_color_hex'),
          merchantName: raw('merchant_name'),
          note: raw('note'),
          source: _sources.contains(source) ? source! : 'manual',
          needsReview: _parseBool(trimmed('needs_review')),
          rawPayload: raw('raw_payload'),
        ),
      );
    }

    if (drafts.isEmpty) return 0;

    // ---- Fase 2: resolusi dompet & kategori, lalu insert ----
    final walletByName = <String, Wallet>{};
    for (final w in await _db.getWallets()) {
      walletByName.putIfAbsent(w.name.trim().toLowerCase(), () => w);
    }
    // walletId -> saldo hasil export (untuk dompet yang dibuat oleh import).
    final createdWalletBalances = <int, int?>{};

    Future<int> resolveWallet({
      required String? name,
      required String? type,
      required int? exportedBalance,
      required String? packageHint,
    }) async {
      if (name == null) {
        final fallback = await _db.ensureDefaultCashWallet();
        walletByName.putIfAbsent(
          fallback.name.trim().toLowerCase(),
          () => fallback,
        );
        return fallback.id!;
      }
      final key = name.toLowerCase();
      final existing = walletByName[key];
      if (existing != null) {
        final id = existing.id!;
        if (createdWalletBalances.containsKey(id) &&
            createdWalletBalances[id] == null &&
            exportedBalance != null) {
          createdWalletBalances[id] = exportedBalance;
        }
        return id;
      }
      final now = DateTime.now().toUtc().toIso8601String();
      final wallet = Wallet(
        name: name,
        type: type ?? _inferWalletType(name, packageHint),
        balance: 0,
        packageNameHint: packageHint,
        createdAt: now,
        updatedAt: now,
      );
      final id = await _db.insertWallet(wallet);
      walletByName[key] = wallet.copyWith(id: id);
      createdWalletBalances[id] = exportedBalance;
      return id;
    }

    final categoryByKey = <String, CategoryModel>{};
    final categoryByName = <String, CategoryModel>{};
    for (final c in await _db.getCategories()) {
      final name = c.name.trim().toLowerCase();
      categoryByKey.putIfAbsent('${c.type}|$name', () => c);
      categoryByName.putIfAbsent(name, () => c);
    }

    Future<int?> resolveCategory(_CsvTransactionDraft draft) async {
      final name = draft.categoryName;
      if (name == null) return null;
      final lower = name.toLowerCase();
      final type =
          draft.categoryType ?? (draft.type == 'income' ? 'income' : 'expense');
      final exact = categoryByKey['$type|$lower'];
      if (exact != null) return exact.id;
      if (draft.categoryType == null) {
        final byName = categoryByName[lower];
        if (byName != null) return byName.id;
      }
      final category = CategoryModel(
        name: name,
        type: type,
        icon: draft.categoryIcon ?? 'more_horiz',
        colorHex: draft.categoryColorHex ?? '#64748B',
        isDefault: false,
      );
      final id = await _db.insertCategory(category);
      final created = category.copyWith(id: id);
      categoryByKey['$type|$lower'] = created;
      categoryByName.putIfAbsent(lower, () => created);
      return id;
    }

    final existingSignatures = <String>{
      for (final tx in await _db.getTransactions()) _signature(tx),
    };

    var inserted = 0;
    for (final draft in drafts) {
      final walletId = await resolveWallet(
        name: draft.walletName,
        type: draft.walletType,
        exportedBalance: draft.walletBalance,
        packageHint: draft.walletPackageHint,
      );
      int? targetWalletId;
      if (draft.targetWalletName != null) {
        targetWalletId = await resolveWallet(
          name: draft.targetWalletName,
          type: draft.targetWalletType,
          exportedBalance: draft.targetWalletBalance,
          packageHint: draft.targetWalletPackageHint,
        );
      }
      final categoryId = await resolveCategory(draft);

      final item = TransactionItem(
        walletId: walletId,
        targetWalletId: targetWalletId,
        categoryId: categoryId,
        type: draft.type,
        amount: draft.amount,
        merchantName: draft.merchantName,
        note: draft.note,
        source: draft.source,
        needsReview: draft.needsReview,
        transactionDate: draft.transactionDate,
        rawPayload: draft.rawPayload,
        createdAt: draft.createdAt,
      );

      if (existingSignatures.contains(_signature(item))) {
        continue; // Transaksi identik sudah ada → lewati (anti duplikat).
      }
      await _db.insertTransactionWithBalance(item);
      inserted++;
    }

    // Sinkronkan saldo dompet baru dengan saldo hasil export.
    final now = DateTime.now().toUtc().toIso8601String();
    for (final entry in createdWalletBalances.entries) {
      final exported = entry.value;
      if (exported == null) continue;
      final wallet = await _db.getWalletById(entry.key);
      if (wallet == null || wallet.balance == exported) continue;
      await _db.updateWallet(wallet.copyWith(balance: exported, updatedAt: now));
    }

    return inserted;
  }

  static String _signature(TransactionItem tx) {
    return [
      tx.transactionDate,
      tx.type,
      tx.amount,
      tx.walletId,
      tx.targetWalletId ?? '',
      tx.merchantName ?? '',
      tx.note ?? '',
    ].join('\u0001');
  }

  static String _inferWalletType(String name, String? packageHint) {
    final app = AppConstants.findAppByPackage(packageHint);
    if (app != null) return app.defaultWalletType;
    final lower = name.toLowerCase();
    for (final candidate in AppConstants.supportedFinancialApps) {
      if (lower.contains(candidate.walletHint.toLowerCase())) {
        return candidate.defaultWalletType;
      }
    }
    if (lower.contains('tunai') || lower.contains('cash')) return 'cash';
    return 'cash';
  }

  static int? _parseAmount(String? value) {
    if (value == null) return null;
    final direct = int.tryParse(value);
    if (direct != null) return direct.abs();
    final asDouble = double.tryParse(value);
    if (asDouble != null && asDouble == asDouble.truncateToDouble()) {
      return asDouble.toInt().abs();
    }
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return int.tryParse(digits);
  }

  static int? _parseSignedInt(String? value) {
    if (value == null) return null;
    return int.tryParse(value);
  }

  static bool _parseBool(String? value) {
    if (value == null) return false;
    switch (value.toLowerCase()) {
      case '1':
      case 'true':
      case 'yes':
      case 'ya':
      case 'y':
        return true;
      default:
        return false;
    }
  }

  static String? _normalizeIsoDate(String? value) {
    if (value == null) return null;
    final parsed = DateTime.tryParse(value);
    if (parsed == null) return null;
    return parsed.toUtc().toIso8601String();
  }

  static String _stripBom(String input) {
    if (input.isNotEmpty && input.codeUnitAt(0) == 0xFEFF) {
      return input.substring(1);
    }
    return input;
  }

  // ===========================================================================
  // FILE I/O, SHARE & PICK
  // ===========================================================================

  static String _fileTimestamp(DateTime date) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${date.year}${two(date.month)}${two(date.day)}_'
        '${two(date.hour)}${two(date.minute)}${two(date.second)}';
  }

  /// Menyimpan backup ke direktori dokumen aplikasi lalu membagikannya via
  /// share sheet. Mengembalikan path file lokal.
  Future<String> saveAndShareBackup({required bool asCsv}) async {
    final content = asCsv
        ? await exportTransactionsToCsvString()
        : await exportToJsonString();

    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(documents.path, 'backups'));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final stamp = _fileTimestamp(DateTime.now());
    final fileName = asCsv
        ? 'sakita_transaksi_$stamp.csv'
        : 'sakita_backup_$stamp.json';
    final file = File(p.join(directory.path, fileName));
    await file.writeAsString(content, flush: true);

    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path)],
          text: asCsv
              ? 'Backup transaksi Sakita (CSV) - $fileName'
              : 'Backup lengkap Sakita (JSON) - $fileName',
        ),
      );
    } on MissingPluginException {
      // Platform tanpa share sheet (desktop/test): file tetap tersimpan lokal.
    }
    return file.path;
  }

  /// Memilih file `.json` / `.csv` lalu mengimpornya.
  /// Mengembalikan pesan status, atau `null` bila pengguna membatalkan.
  Future<String?> pickAndImportBackup() async {
    final List<PlatformFile> files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['json', 'csv'],
    );
    if (files.isEmpty) return null;

    final picked = files.first;
    final path = picked.path;
    final content = path != null
        ? await File(path).readAsString()
        : await picked.xFile.readAsString();

    var extension = p.extension(picked.name).replaceFirst('.', '');
    if (extension.isEmpty && path != null) {
      extension = p.extension(path).replaceFirst('.', '');
    }
    extension = extension.toLowerCase();

    final isJson =
        extension == 'json' ||
        (extension != 'csv' && _stripBom(content).trimLeft().startsWith('{'));

    if (isJson) {
      await importFromJsonString(content);
      return 'Backup JSON berhasil dipulihkan dari ${picked.name}.';
    }
    final count = await importTransactionsFromCsvString(content);
    return '$count transaksi berhasil diimpor dari ${picked.name}.';
  }
}

class _CsvTransactionDraft {
  final String type;
  final int amount;
  final String transactionDate;
  final String createdAt;
  final String? walletName;
  final String? walletType;
  final int? walletBalance;
  final String? walletPackageHint;
  final String? targetWalletName;
  final String? targetWalletType;
  final int? targetWalletBalance;
  final String? targetWalletPackageHint;
  final String? categoryName;
  final String? categoryType;
  final String? categoryIcon;
  final String? categoryColorHex;
  final String? merchantName;
  final String? note;
  final String source;
  final bool needsReview;
  final String? rawPayload;

  const _CsvTransactionDraft({
    required this.type,
    required this.amount,
    required this.transactionDate,
    required this.createdAt,
    required this.walletName,
    required this.walletType,
    required this.walletBalance,
    required this.walletPackageHint,
    required this.targetWalletName,
    required this.targetWalletType,
    required this.targetWalletBalance,
    required this.targetWalletPackageHint,
    required this.categoryName,
    required this.categoryType,
    required this.categoryIcon,
    required this.categoryColorHex,
    required this.merchantName,
    required this.note,
    required this.source,
    required this.needsReview,
    required this.rawPayload,
  });
}
