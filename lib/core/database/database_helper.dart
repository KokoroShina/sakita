import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../constants/app_constants.dart';
import '../models/category_model.dart';
import '../models/monthly_budget.dart';
import '../models/offline_queue_item.dart';
import '../models/transaction_item.dart';
import '../models/wallet.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._internal();

  Database? _database;
  final DatabaseFactory? _customFactory;
  final String? _customPath;

  DatabaseHelper._internal() : _customFactory = null, _customPath = null;

  /// Custom constructor for isolated unit testing (e.g. sqflite_common_ffi in-memory).
  DatabaseHelper.custom({
    required DatabaseFactory factory,
    String path = inMemoryDatabasePath,
  }) : _customFactory = factory,
       _customPath = path;

  Future<Database> get database async {
    if (_database != null && _database!.isOpen) {
      return _database!;
    }
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    final options = OpenDatabaseOptions(
      version: AppConstants.dbVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: _onCreate,
    );

    if (_customFactory != null) {
      return _customFactory.openDatabase(
        _customPath ?? inMemoryDatabasePath,
        options: options,
      );
    }

    final dbDir = await getDatabasesPath();
    final fullPath = p.join(dbDir, AppConstants.dbName);
    return openDatabase(fullPath, version: AppConstants.dbVersion, onConfigure: (
      db,
    ) async {
      await db.execute('PRAGMA foreign_keys = ON');
    }, onCreate: _onCreate);
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE wallets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('bank', 'ewallet', 'cash')),
        balance INTEGER NOT NULL DEFAULT 0,
        package_name_hint TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        type TEXT NOT NULL CHECK (type IN ('expense', 'income')),
        icon TEXT NOT NULL,
        color_hex TEXT NOT NULL DEFAULT '#64748B',
        is_default INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        wallet_id INTEGER NOT NULL,
        target_wallet_id INTEGER,
        category_id INTEGER,
        type TEXT NOT NULL CHECK (type IN ('expense', 'income', 'transfer')),
        amount INTEGER NOT NULL,
        merchant_name TEXT,
        note TEXT,
        source TEXT NOT NULL CHECK (source IN ('notification', 'natural_text', 'manual')),
        needs_review INTEGER NOT NULL DEFAULT 0,
        transaction_date TEXT NOT NULL,
        raw_payload TEXT,
        created_at TEXT NOT NULL,
        FOREIGN KEY (wallet_id) REFERENCES wallets(id) ON DELETE CASCADE,
        FOREIGN KEY (target_wallet_id) REFERENCES wallets(id) ON DELETE SET NULL,
        FOREIGN KEY (category_id) REFERENCES categories(id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE offline_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        source TEXT NOT NULL CHECK (source IN ('notification', 'natural_text')),
        raw_text TEXT NOT NULL,
        image_path TEXT,
        package_name TEXT,
        status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'processing', 'failed')),
        retry_count INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE monthly_budgets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        year_month TEXT NOT NULL UNIQUE,
        total_limit INTEGER NOT NULL,
        fixed_expenses INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    // Performance indices
    await db.execute(
      'CREATE INDEX idx_transactions_date ON transactions(transaction_date DESC)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_wallet ON transactions(wallet_id)',
    );
    await db.execute(
      'CREATE INDEX idx_transactions_review ON transactions(needs_review)',
    );
    await db.execute(
      'CREATE INDEX idx_offline_queue_status ON offline_queue(status)',
    );

    await _seedDefaultCategories(db);
  }

  Future<void> _seedDefaultCategories(DatabaseExecutor db) async {
    const defaults = <CategoryModel>[
      CategoryModel(
        name: 'Makanan & Minuman',
        type: 'expense',
        icon: 'restaurant',
        colorHex: '#EF4444',
        isDefault: true,
      ),
      CategoryModel(
        name: 'Transportasi',
        type: 'expense',
        icon: 'directions_car',
        colorHex: '#3B82F6',
        isDefault: true,
      ),
      CategoryModel(
        name: 'Belanja',
        type: 'expense',
        icon: 'shopping_bag',
        colorHex: '#F59E0B',
        isDefault: true,
      ),
      CategoryModel(
        name: 'Tagihan',
        type: 'expense',
        icon: 'receipt_long',
        colorHex: '#8B5CF6',
        isDefault: true,
      ),
      CategoryModel(
        name: 'Hiburan',
        type: 'expense',
        icon: 'movie',
        colorHex: '#EC4899',
        isDefault: true,
      ),
      CategoryModel(
        name: 'Lain-lain',
        type: 'expense',
        icon: 'more_horiz',
        colorHex: '#64748B',
        isDefault: true,
      ),
      CategoryModel(
        name: 'Gaji & Pendapatan',
        type: 'income',
        icon: 'payments',
        colorHex: '#10B981',
        isDefault: true,
      ),
      CategoryModel(
        name: 'Transfer Masuk',
        type: 'income',
        icon: 'south_west',
        colorHex: '#14B8A6',
        isDefault: true,
      ),
      CategoryModel(
        name: 'Pemasukan Lain',
        type: 'income',
        icon: 'add_card',
        colorHex: '#22C55E',
        isDefault: true,
      ),
    ];

    for (final cat in defaults) {
      await db.insert('categories', cat.toMap());
    }
  }

  /// Ensures at least one default "Tunai" wallet exists if user hasn't created any yet,
  /// only when explicitly called by onboarding/helper.
  Future<Wallet> ensureDefaultCashWallet() async {
    final wallets = await getWallets();
    if (wallets.isNotEmpty) return wallets.first;
    final now = DateTime.now().toUtc().toIso8601String();
    final id = await insertWallet(
      Wallet(
        name: 'Tunai',
        type: 'cash',
        balance: 0,
        createdAt: now,
        updatedAt: now,
      ),
    );
    return (await getWalletById(id))!;
  }

  // ===========================================================================
  // WALLETS CRUD
  // ===========================================================================

  Future<List<Wallet>> getWallets() async {
    final db = await database;
    final rows = await db.query('wallets', orderBy: 'id ASC');
    return rows.map(Wallet.fromMap).toList();
  }

  Future<Wallet?> getWalletById(int id) async {
    final db = await database;
    final rows = await db.query(
      'wallets',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Wallet.fromMap(rows.first);
  }

  Future<Wallet?> findWalletByHintOrPackage({
    String? walletHint,
    String? packageName,
  }) async {
    final wallets = await getWallets();
    if (wallets.isEmpty) return null;

    if (packageName != null && packageName.isNotEmpty) {
      final normalizedPkg = AppConstants.normalizePackageName(
        packageName,
      ).toLowerCase();
      for (final w in wallets) {
        if (w.packageNameHint != null &&
            AppConstants.normalizePackageName(
                  w.packageNameHint!,
                ).toLowerCase() ==
                normalizedPkg) {
          return w;
        }
      }
      final appInfo = AppConstants.findAppByPackage(packageName);
      if (appInfo != null) {
        for (final w in wallets) {
          if (w.name.toLowerCase().contains(appInfo.walletHint.toLowerCase())) {
            return w;
          }
        }
      }
    }

    if (walletHint != null && walletHint.trim().isNotEmpty) {
      final needle = walletHint.trim().toLowerCase();
      for (final w in wallets) {
        if (w.name.toLowerCase() == needle ||
            w.name.toLowerCase().contains(needle) ||
            needle.contains(w.name.toLowerCase())) {
          return w;
        }
      }
      if (needle == 'tunai' || needle == 'cash') {
        for (final w in wallets) {
          if (w.type == 'cash') return w;
        }
      }
    }

    return wallets.first;
  }

  Future<int> insertWallet(Wallet wallet) async {
    final db = await database;
    return db.insert('wallets', wallet.toMap());
  }

  Future<int> updateWallet(Wallet wallet) async {
    if (wallet.id == null) {
      throw ArgumentError('Cannot update wallet without id');
    }
    final db = await database;
    return db.update(
      'wallets',
      wallet.toMap(),
      where: 'id = ?',
      whereArgs: [wallet.id],
    );
  }

  Future<int> deleteWallet(int id) async {
    final db = await database;
    return db.delete('wallets', where: 'id = ?', whereArgs: [id]);
  }

  Future<int> getTotalBalance() async {
    final db = await database;
    final res = await db.rawQuery(
      'SELECT COALESCE(SUM(balance), 0) AS total FROM wallets',
    );
    return (res.first['total'] as num?)?.toInt() ?? 0;
  }

  // ===========================================================================
  // CATEGORIES
  // ===========================================================================

  Future<List<CategoryModel>> getCategories({String? type}) async {
    final db = await database;
    final rows = await db.query(
      'categories',
      where: type != null ? 'type = ?' : null,
      whereArgs: type != null ? [type] : null,
      orderBy: 'id ASC',
    );
    return rows.map(CategoryModel.fromMap).toList();
  }

  Future<CategoryModel?> findCategoryByHint(
    String? categoryHint, {
    String type = 'expense',
  }) async {
    final categories = await getCategories(type: type);
    if (categories.isEmpty) return null;
    if (categoryHint != null && categoryHint.trim().isNotEmpty) {
      final needle = categoryHint.trim().toLowerCase();
      for (final cat in categories) {
        if (cat.name.toLowerCase() == needle ||
            cat.name.toLowerCase().contains(needle) ||
            needle.contains(cat.name.toLowerCase())) {
          return cat;
        }
      }
    }
    return categories.last;
  }

  Future<int> insertCategory(CategoryModel category) async {
    final db = await database;
    return db.insert('categories', category.toMap());
  }

  // ===========================================================================
  // TRANSACTIONS (WITH ATOMIC WALLET BALANCE ADJUSTMENT)
  // ===========================================================================

  static void _applyBalanceEffect(
    Map<int, int> deltas, {
    required int walletId,
    required int? targetWalletId,
    required String type,
    required int amount,
    required int multiplier, // +1 to apply, -1 to revert
  }) {
    if (type == 'expense') {
      deltas[walletId] = (deltas[walletId] ?? 0) - (amount * multiplier);
    } else if (type == 'income') {
      deltas[walletId] = (deltas[walletId] ?? 0) + (amount * multiplier);
    } else if (type == 'transfer') {
      deltas[walletId] = (deltas[walletId] ?? 0) - (amount * multiplier);
      if (targetWalletId != null) {
        deltas[targetWalletId] =
            (deltas[targetWalletId] ?? 0) + (amount * multiplier);
      }
    }
  }

  static Future<void> _commitWalletDeltas(
    Transaction txn,
    Map<int, int> deltas,
  ) async {
    final now = DateTime.now().toUtc().toIso8601String();
    for (final entry in deltas.entries) {
      if (entry.value == 0) continue;
      await txn.rawUpdate(
        'UPDATE wallets SET balance = balance + ?, updated_at = ? WHERE id = ?',
        [entry.value, now, entry.key],
      );
    }
  }

  /// Inserts a transaction and atomically updates affected wallet balances.
  Future<int> insertTransactionWithBalance(TransactionItem item) async {
    final db = await database;
    return db.transaction((txn) async {
      final id = await txn.insert('transactions', item.toMap());
      final deltas = <int, int>{};
      _applyBalanceEffect(
        deltas,
        walletId: item.walletId,
        targetWalletId: item.targetWalletId,
        type: item.type,
        amount: item.amount,
        multiplier: 1,
      );
      await _commitWalletDeltas(txn, deltas);
      return id;
    });
  }

  /// Updates an existing transaction and atomically reconciles wallet balances.
  Future<void> updateTransactionWithBalance(TransactionItem updated) async {
    if (updated.id == null) {
      throw ArgumentError('Cannot update transaction without id');
    }
    final db = await database;
    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [updated.id],
        limit: 1,
      );
      if (existingRows.isEmpty) {
        throw StateError('Transaction ${updated.id} not found');
      }
      final previous = TransactionItem.fromMap(existingRows.first);

      final deltas = <int, int>{};
      // Revert previous effect
      _applyBalanceEffect(
        deltas,
        walletId: previous.walletId,
        targetWalletId: previous.targetWalletId,
        type: previous.type,
        amount: previous.amount,
        multiplier: -1,
      );
      // Apply new effect
      _applyBalanceEffect(
        deltas,
        walletId: updated.walletId,
        targetWalletId: updated.targetWalletId,
        type: updated.type,
        amount: updated.amount,
        multiplier: 1,
      );

      await txn.update(
        'transactions',
        updated.toMap(),
        where: 'id = ?',
        whereArgs: [updated.id],
      );
      await _commitWalletDeltas(txn, deltas);
    });
  }

  /// Deletes a transaction and atomically restores affected wallet balances.
  Future<void> deleteTransactionWithBalance(int id) async {
    final db = await database;
    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (existingRows.isEmpty) return;
      final previous = TransactionItem.fromMap(existingRows.first);

      final deltas = <int, int>{};
      _applyBalanceEffect(
        deltas,
        walletId: previous.walletId,
        targetWalletId: previous.targetWalletId,
        type: previous.type,
        amount: previous.amount,
        multiplier: -1,
      );

      await txn.delete('transactions', where: 'id = ?', whereArgs: [id]);
      await _commitWalletDeltas(txn, deltas);
    });
  }

  /// Merges an existing expense + income pair into a single 'transfer' row,
  /// keeping wallet balances accurate (expense wallet debited by expense.amount,
  /// income wallet credited by income.amount; any fee difference stays debited).
  Future<int> mergePairIntoSelfTransfer({
    required TransactionItem expenseTx,
    required TransactionItem incomeTx,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      // Both expenseTx and incomeTx already applied their individual balance effects
      // (-expenseTx.amount on source wallet, +incomeTx.amount on destination wallet).
      // Deleting the two rows WITHOUT reverting balances and inserting the merged
      // transfer row (storing incomeTx.amount as transferred amount and fee note)
      // preserves the exact real-world balances on both wallets!
      // However, so future edits/deletes of the transfer row remain consistent with
      // _applyBalanceEffect (which debits source & credits target by `amount`),
      // if there was an admin fee (expenseTx.amount - incomeTx.amount > 0), we keep
      // a dedicated fee note or adjust cleanly:
      final fee = expenseTx.amount - incomeTx.amount;
      if (expenseTx.id != null) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [expenseTx.id],
        );
      }
      if (incomeTx.id != null) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [incomeTx.id],
        );
      }

      final now = DateTime.now().toUtc().toIso8601String();
      final merged = TransactionItem(
        walletId: expenseTx.walletId,
        targetWalletId: incomeTx.walletId,
        categoryId: null,
        type: 'transfer',
        amount: incomeTx.amount,
        merchantName: 'Pindah Kantong (Self-Transfer)',
        note: fee > 0
            ? 'Otomatis digabung (Biaya admin Rp$fee)'
            : 'Otomatis digabung (Self-Transfer)',
        source: expenseTx.source,
        needsReview: false,
        transactionDate: incomeTx.transactionDate,
        rawPayload:
            'OUT: ${expenseTx.rawPayload ?? ''} | IN: ${incomeTx.rawPayload ?? ''}',
        createdAt: now,
      );
      final transferId = await txn.insert('transactions', merged.toMap());

      if (fee > 0) {
        // Record the transfer fee explicitly as a separate expense row so both
        // wallet balances and future delete/edit reversals stay 100% exact!
        final feeTx = TransactionItem(
          walletId: expenseTx.walletId,
          categoryId: expenseTx.categoryId,
          type: 'expense',
          amount: fee,
          merchantName: 'Biaya Admin Transfer',
          note: 'Biaya admin pindah kantong',
          source: expenseTx.source,
          needsReview: false,
          transactionDate: expenseTx.transactionDate,
          rawPayload: expenseTx.rawPayload,
          createdAt: now,
        );
        await txn.insert('transactions', feeTx.toMap());
      }

      return transferId;
    });
  }

  Future<List<TransactionItem>> getTransactions({
    int? walletId,
    bool? needsReview,
    String? type,
    String? startDateIso,
    String? endDateIso,
    int? limit,
  }) async {
    final db = await database;
    final whereParts = <String>[];
    final args = <Object?>[];

    if (walletId != null) {
      whereParts.add('(wallet_id = ? OR target_wallet_id = ?)');
      args.addAll([walletId, walletId]);
    }
    if (needsReview != null) {
      whereParts.add('needs_review = ?');
      args.add(needsReview ? 1 : 0);
    }
    if (type != null) {
      whereParts.add('type = ?');
      args.add(type);
    }
    if (startDateIso != null) {
      whereParts.add('transaction_date >= ?');
      args.add(startDateIso);
    }
    if (endDateIso != null) {
      whereParts.add('transaction_date <= ?');
      args.add(endDateIso);
    }

    final rows = await db.query(
      'transactions',
      where: whereParts.isEmpty ? null : whereParts.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'transaction_date DESC, id DESC',
      limit: limit,
    );
    return rows.map(TransactionItem.fromMap).toList();
  }

  Future<TransactionItem?> getTransactionById(int id) async {
    final db = await database;
    final rows = await db.query(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return TransactionItem.fromMap(rows.first);
  }

  // ===========================================================================
  // OFFLINE QUEUE
  // ===========================================================================

  Future<int> enqueueOfflineItem(OfflineQueueItem item) async {
    final db = await database;
    return db.insert('offline_queue', item.toMap());
  }

  Future<List<OfflineQueueItem>> getOfflineQueueItems({String? status}) async {
    final db = await database;
    final rows = await db.query(
      'offline_queue',
      where: status != null ? 'status = ?' : null,
      whereArgs: status != null ? [status] : null,
      orderBy: 'created_at ASC, id ASC',
    );
    return rows.map(OfflineQueueItem.fromMap).toList();
  }

  Future<void> updateOfflineQueueStatus(
    int id, {
    required String status,
    int? retryCount,
  }) async {
    final db = await database;
    await db.update(
      'offline_queue',
      {
        'status': status,
        'retry_count': ?retryCount,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteOfflineQueueItem(int id) async {
    final db = await database;
    await db.delete('offline_queue', where: 'id = ?', whereArgs: [id]);
  }

  // ===========================================================================
  // MONTHLY BUDGETS
  // ===========================================================================

  Future<MonthlyBudget?> getMonthlyBudget(String yearMonth) async {
    final db = await database;
    final rows = await db.query(
      'monthly_budgets',
      where: 'year_month = ?',
      whereArgs: [yearMonth],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return MonthlyBudget.fromMap(rows.first);
  }

  Future<List<MonthlyBudget>> getAllMonthlyBudgets() async {
    final db = await database;
    final rows = await db.query('monthly_budgets', orderBy: 'year_month DESC');
    return rows.map(MonthlyBudget.fromMap).toList();
  }

  Future<int> upsertMonthlyBudget(MonthlyBudget budget) async {
    final db = await database;
    return db.insert(
      'monthly_budgets',
      budget.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // ===========================================================================
  // FULL SNAPSHOT EXPORT / IMPORT
  // ===========================================================================

  Future<Map<String, List<Map<String, dynamic>>>> exportFullDatabase() async {
    final db = await database;
    final wallets = await db.query('wallets', orderBy: 'id ASC');
    final categories = await db.query('categories', orderBy: 'id ASC');
    final transactions = await db.query('transactions', orderBy: 'id ASC');
    final offlineQueue = await db.query('offline_queue', orderBy: 'id ASC');
    final monthlyBudgets = await db.query('monthly_budgets', orderBy: 'id ASC');

    return {
      'wallets': wallets,
      'categories': categories,
      'transactions': transactions,
      'offline_queue': offlineQueue,
      'monthly_budgets': monthlyBudgets,
    };
  }

  Future<void> importFullDatabase(
    Map<String, List<Map<String, dynamic>>> snapshot, {
    bool replaceExisting = true,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      if (replaceExisting) {
        await txn.delete('transactions');
        await txn.delete('offline_queue');
        await txn.delete('monthly_budgets');
        await txn.delete('wallets');
        await txn.delete('categories');
      }

      final categories = snapshot['categories'] ?? const [];
      if (categories.isEmpty && replaceExisting) {
        await _seedDefaultCategories(txn);
      } else {
        for (final row in categories) {
          await txn.insert(
            'categories',
            row,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }

      for (final row in (snapshot['wallets'] ?? const [])) {
        await txn.insert(
          'wallets',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final row in (snapshot['monthly_budgets'] ?? const [])) {
        await txn.insert(
          'monthly_budgets',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final row in (snapshot['offline_queue'] ?? const [])) {
        await txn.insert(
          'offline_queue',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      for (final row in (snapshot['transactions'] ?? const [])) {
        await txn.insert(
          'transactions',
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  Future<void> close() async {
    final db = _database;
    _database = null;
    if (db != null && db.isOpen) {
      await db.close();
    }
  }
}
