import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/category_icon_badge.dart';
import '../../../../core/widgets/doodle_empty_state.dart';
import '../../../../core/widgets/hero_doodle_painter.dart';
import '../../../../core/widgets/sakita_pagination_bar.dart';
import '../../../analytics/presentation/analytics_formatters.dart';
import '../../../wallets/presentation/providers/wallet_providers.dart';
import '../providers/transaction_providers.dart';
import '../widgets/manual_transaction_sheet.dart';
import 'review_inbox_screen.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  static const int _pageSize = 12;

  static const _typeFilters = <(String?, String)>[
    (null, 'Semua'),
    ('expense', 'Keluar'),
    ('income', 'Masuk'),
    ('transfer', 'Transfer'),
  ];

  late DateTime _selectedMonth;
  String? _filterType;
  int? _filterWalletId;
  String _searchQuery = '';
  int _currentPage = 1;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _selectedMonth = DateTime(now.year, now.month);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  bool get _isCurrentMonth {
    final now = DateTime.now();
    return _selectedMonth.year == now.year && _selectedMonth.month == now.month;
  }

  bool get _hasActiveFilters =>
      _filterType != null ||
      _filterWalletId != null ||
      _searchQuery.trim().isNotEmpty;

  void _previousMonth() {
    setState(() {
      _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month - 1);
      _currentPage = 1;
    });
  }

  void _nextMonth() {
    if (_isCurrentMonth) return;
    setState(() {
      _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month + 1);
      _currentPage = 1;
    });
  }

  void _resetFilters() {
    _searchController.clear();
    setState(() {
      _filterType = null;
      _filterWalletId = null;
      _searchQuery = '';
      _currentPage = 1;
    });
  }

  Future<bool> _confirmDeleteDialog(TransactionItem tx) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Transaksi?'),
        content: Text(
          'Transaksi ${CurrencyFormatter.formatRupiah(tx.amount)} akan '
          'dihapus dan saldo dompet dikembalikan otomatis.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.expenseRed,
              foregroundColor: Colors.white,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _deleteTransaction(TransactionItem tx) async {
    if (tx.id == null) return;
    await ref.read(transactionRepositoryProvider).deleteTransaction(tx.id!);
    ref.read(dbRevisionProvider.notifier).bump();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Transaksi dihapus & saldo disesuaikan.')),
    );
  }

  Future<void> _confirmAndDelete(TransactionItem tx) async {
    final confirmed = await _confirmDeleteDialog(tx);
    if (!confirmed) return;
    await _deleteTransaction(tx);
  }

  String _dateGroupLabel(DateTime? localDate) {
    if (localDate == null) return 'Lainnya';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(localDate.year, localDate.month, localDate.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Hari ini';
    if (diff == 1) return 'Kemarin';
    return '${localDate.day} ${AnalyticsFormatters.shortMonthName(localDate.month)} ${localDate.year}';
  }

  List<({String label, int dailyExpense, List<TransactionItem> items})>
  _groupByDate(List<TransactionItem> items) {
    final map = <String, List<TransactionItem>>{};
    for (final tx in items) {
      final date = DateTime.tryParse(tx.transactionDate)?.toLocal();
      final key = _dateGroupLabel(date);
      map.putIfAbsent(key, () => <TransactionItem>[]).add(tx);
    }
    return [
      for (final entry in map.entries)
        (
          label: entry.key,
          dailyExpense: entry.value
              .where((t) => t.type == 'expense')
              .fold<int>(0, (sum, t) => sum + t.amount),
          items: entry.value,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final monthKey = DateTime(_selectedMonth.year, _selectedMonth.month);
    final txAsync = ref.watch(transactionsByMonthProvider(monthKey));
    final reviewCount =
        ref.watch(needsReviewTransactionsProvider).asData?.value.length ?? 0;
    final wallets = ref.watch(walletsListProvider).asData?.value ?? const [];
    final categories = ref.watch(categoriesProvider).asData?.value ?? const [];
    final isBalanceVisible = ref.watch(balanceVisibilityProvider);

    final categoryById = <int, CategoryModel>{
      for (final c in categories)
        if (c.id != null) c.id!: c,
    };
    final walletById = <int, Wallet>{
      for (final w in wallets)
        if (w.id != null) w.id!: w,
    };

    // Reset wallet filter if the selected wallet was deleted.
    final activeWalletFilter =
        _filterWalletId != null && walletById.containsKey(_filterWalletId)
        ? _filterWalletId
        : null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Transaksi'),
        actions: [
          if (reviewCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 14),
              child: TextButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ReviewInboxScreen(),
                    ),
                  );
                },
                style: TextButton.styleFrom(
                  backgroundColor: AppTheme.warningTint,
                  foregroundColor: AppTheme.warningAmber,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: const SolarIcon(
                  SolarIcons.inbox,
                  style: SolarIconStyle.boldDuotone,
                  size: 16,
                  color: AppTheme.warningAmber,
                ),
                label: Text(
                  '$reviewCount Perlu Cek',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: txAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppTheme.primaryTeal),
        ),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Gagal memuat transaksi: $e'),
          ),
        ),
        data: (monthTransactions) {
          var monthIncome = 0;
          var monthExpense = 0;
          for (final tx in monthTransactions) {
            if (tx.type == 'income') {
              monthIncome += tx.amount;
            } else if (tx.type == 'expense') {
              monthExpense += tx.amount;
            }
          }
          final monthNet = monthIncome - monthExpense;

          final query = _searchQuery.trim().toLowerCase();
          final filtered = monthTransactions.where((tx) {
            if (_filterType != null && tx.type != _filterType) return false;
            if (activeWalletFilter != null &&
                tx.walletId != activeWalletFilter &&
                tx.targetWalletId != activeWalletFilter) {
              return false;
            }
            if (query.isNotEmpty) {
              final merchant = tx.merchantName?.toLowerCase() ?? '';
              final note = tx.note?.toLowerCase() ?? '';
              final catName =
                  categoryById[tx.categoryId]?.name.toLowerCase() ?? '';
              final wName = walletById[tx.walletId]?.name.toLowerCase() ?? '';
              if (!merchant.contains(query) &&
                  !note.contains(query) &&
                  !catName.contains(query) &&
                  !wName.contains(query)) {
                return false;
              }
            }
            return true;
          }).toList();

          final totalPages = filtered.isEmpty
              ? 1
              : (filtered.length + _pageSize - 1) ~/ _pageSize;
          final safePage = _currentPage.clamp(1, totalPages);
          final startIndex = (safePage - 1) * _pageSize;
          final endIndex = (startIndex + _pageSize).clamp(0, filtered.length);
          final pageSlice = filtered.isEmpty
              ? const <TransactionItem>[]
              : filtered.sublist(startIndex, endIndex);
          final groups = _groupByDate(pageSlice);

          return RefreshIndicator(
            color: AppTheme.primaryTeal,
            onRefresh: () async {
              ref.invalidate(transactionsByMonthProvider(monthKey));
              await ref.read(transactionsByMonthProvider(monthKey).future);
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 92),
              children: [
                // 1. Month Switcher
                _MonthSwitcherPill(
                  month: _selectedMonth,
                  canGoNext: !_isCurrentMonth,
                  onPrevious: _previousMonth,
                  onNext: _nextMonth,
                ),
                const SizedBox(height: 12),

                // 2. Nusantara Teal Cashflow Summary Card
                _MonthlyCashflowHeroCard(
                  income: monthIncome,
                  expense: monthExpense,
                  net: monthNet,
                  isVisible: isBalanceVisible,
                  onToggleVisibility: () =>
                      ref.read(balanceVisibilityProvider.notifier).toggle(),
                ),
                const SizedBox(height: 14),

                // 3. Search Bar
                TextField(
                  controller: _searchController,
                  onChanged: (value) {
                    setState(() {
                      _searchQuery = value;
                      _currentPage = 1;
                    });
                  },
                  decoration: InputDecoration(
                    hintText: 'Cari merchant, catatan, kategori...',
                    fillColor: AppTheme.cardSurface,
                    prefixIcon: const Padding(
                      padding: EdgeInsets.all(12),
                      child: SolarIcon(
                        SolarIcons.magnifier,
                        style: SolarIconStyle.linear,
                        size: 19,
                        color: AppTheme.inkSecondary,
                      ),
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                                _currentPage = 1;
                              });
                            },
                            icon: const SolarIcon(
                              SolarIcons.closeCircle,
                              style: SolarIconStyle.linear,
                              size: 18,
                              color: AppTheme.inkSecondary,
                            ),
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 12),

                // 4. Type filter chips
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppTheme.mutedSurface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: AppTheme.coolBorder),
                  ),
                  child: Row(
                    children: [
                      for (final f in _typeFilters)
                        Expanded(
                          child: GestureDetector(
                            onTap: () => setState(() {
                              _filterType = f.$1;
                              _currentPage = 1;
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 160),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: _filterType == f.$1
                                    ? AppTheme.cardSurface
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                                border: _filterType == f.$1
                                    ? Border.all(color: AppTheme.coolBorder)
                                    : null,
                              ),
                              child: Text(
                                f.$2,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: _filterType == f.$1
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: _filterType == f.$1
                                      ? AppTheme.primaryTeal
                                      : AppTheme.inkSecondary,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

                // 5. Wallet filter chips
                if (wallets.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _WalletChip(
                          label: 'Semua Dompet',
                          selected: activeWalletFilter == null,
                          onTap: () => setState(() {
                            _filterWalletId = null;
                            _currentPage = 1;
                          }),
                        ),
                        for (final w in wallets)
                          Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: _WalletChip(
                              label: w.name,
                              selected: activeWalletFilter == w.id,
                              onTap: () => setState(() {
                                _filterWalletId = w.id;
                                _currentPage = 1;
                              }),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // 6. Transaction List or Empty State
                if (filtered.isEmpty)
                  Container(
                    decoration: AppTheme.cardDecoration(radius: 20),
                    child: DoodleEmptyState(
                      assetName: 'empty_transactions.svg',
                      title: _hasActiveFilters
                          ? 'Nggak nemu transaksi yang cocok'
                          : 'Belum ada transaksi nih',
                      subtitle: _hasActiveFilters
                          ? 'Coba ganti kata kunci atau reset filter buat lihat semua catatan bulan ini.'
                          : 'Catat jajan atau pemasukan pertamamu di ${AnalyticsFormatters.monthName(_selectedMonth.month)} pakai tombol + di bawah.',
                      ctaLabel: _hasActiveFilters ? 'Reset Filter' : null,
                      onCtaTap: _hasActiveFilters ? _resetFilters : null,
                    ),
                  )
                else ...[
                  for (final group in groups) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              group.label,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.inkSecondary,
                              ),
                            ),
                          ),
                          if (group.dailyExpense > 0)
                            Text(
                              isBalanceVisible
                                  ? '-${CurrencyFormatter.formatRupiah(group.dailyExpense)}'
                                  : BalanceVisibilityNotifier.maskedBalanceText,
                              style: AppTheme.numericStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.inkSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    Container(
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: AppTheme.cardDecoration(radius: 18),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < group.items.length; i++) ...[
                            _DismissibleTransactionRow(
                              tx: group.items[i],
                              wallets: wallets,
                              categories: categories,
                              isBalanceVisible: isBalanceVisible,
                              onTap: () => showManualTransactionSheet(
                                context,
                                existing: group.items[i],
                              ),
                              onConfirmDelete: () =>
                                  _confirmDeleteDialog(group.items[i]),
                              onDelete: () =>
                                  _deleteTransaction(group.items[i]),
                              onLongPress: () =>
                                  _confirmAndDelete(group.items[i]),
                            ),
                            if (i < group.items.length - 1)
                              const Divider(
                                height: 1,
                                indent: 68,
                                endIndent: 16,
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (totalPages > 1)
                    Container(
                      decoration: AppTheme.cardDecoration(radius: 16),
                      child: SakitaPaginationBar(
                        currentPage: safePage,
                        totalPages: totalPages,
                        onPageChanged: (page) {
                          setState(() => _currentPage = page);
                        },
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MonthSwitcherPill extends StatelessWidget {
  final DateTime month;
  final bool canGoNext;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  const _MonthSwitcherPill({
    required this.month,
    required this.canGoNext,
    required this.onPrevious,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final label =
        '${AnalyticsFormatters.monthName(month.month)} ${month.year}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: AppTheme.cardDecoration(radius: 14),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: onPrevious,
            visualDensity: VisualDensity.compact,
            tooltip: 'Bulan sebelumnya',
            icon: const SolarIcon(
              SolarIcons.altArrowLeft,
              style: SolarIconStyle.linear,
              size: 18,
              color: AppTheme.primaryTeal,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SolarIcon(
                SolarIcons.calendar,
                style: SolarIconStyle.boldDuotone,
                size: 16,
                color: AppTheme.primaryTeal,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.inkPrimary,
                  letterSpacing: -0.2,
                ),
              ),
            ],
          ),
          IconButton(
            onPressed: canGoNext ? onNext : null,
            visualDensity: VisualDensity.compact,
            tooltip: 'Bulan berikutnya',
            icon: SolarIcon(
              SolarIcons.altArrowRight,
              style: SolarIconStyle.linear,
              size: 18,
              color: canGoNext ? AppTheme.primaryTeal : AppTheme.inkTertiary,
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthlyCashflowHeroCard extends StatelessWidget {
  final int income;
  final int expense;
  final int net;
  final bool isVisible;
  final VoidCallback onToggleVisibility;

  const _MonthlyCashflowHeroCard({
    required this.income,
    required this.expense,
    required this.net,
    required this.isVisible,
    required this.onToggleVisibility,
  });

  String _fmt(int amount, {bool showPlus = false}) {
    if (!isVisible) return BalanceVisibilityNotifier.maskedBalanceText;
    final formatted = CurrencyFormatter.formatRupiah(amount);
    if (showPlus && amount > 0) return '+$formatted';
    return formatted;
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppTheme.heroDecoration(radius: 20),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: HeroDoodlePainter()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      'Arus Kas Bulan Ini',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: onToggleVisibility,
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: SolarIcon(
                          isVisible ? SolarIcons.eye : SolarIcons.eyeClosed,
                          style: SolarIconStyle.linear,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _fmt(net, showPlus: true),
                    style: AppTheme.numericStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.7,
                    ),
                  ),
                ),
                Text(
                  'Selisih bersih',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.white.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Masuk',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.78),
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                _fmt(income),
                                style: AppTheme.numericStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 28,
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Keluar',
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.78),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(height: 2),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  _fmt(expense),
                                  style: AppTheme.numericStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WalletChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _WalletChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppTheme.tealTint : AppTheme.cardSurface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AppTheme.primaryTeal : AppTheme.coolBorder,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? AppTheme.primaryTeal : AppTheme.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _DismissibleTransactionRow extends StatelessWidget {
  final TransactionItem tx;
  final List<Wallet> wallets;
  final List<CategoryModel> categories;
  final bool isBalanceVisible;
  final VoidCallback onTap;
  final Future<bool> Function() onConfirmDelete;
  final Future<void> Function() onDelete;
  final VoidCallback onLongPress;

  const _DismissibleTransactionRow({
    required this.tx,
    required this.wallets,
    required this.categories,
    required this.isBalanceVisible,
    required this.onTap,
    required this.onConfirmDelete,
    required this.onDelete,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final tile = _TransactionTile(
      tx: tx,
      wallets: wallets,
      categories: categories,
      isBalanceVisible: isBalanceVisible,
      onTap: onTap,
      onLongPress: onLongPress,
    );

    if (tx.id == null) return tile;

    return Dismissible(
      key: ValueKey('tx-${tx.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => onConfirmDelete(),
      onDismissed: (_) => onDelete(),
      background: Container(
        color: AppTheme.expenseRed,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: const SolarIcon(
          SolarIcons.trashBinTrash,
          style: SolarIconStyle.boldDuotone,
          size: 22,
          color: Colors.white,
        ),
      ),
      child: tile,
    );
  }
}

class _TransactionTile extends StatelessWidget {
  final TransactionItem tx;
  final List<Wallet> wallets;
  final List<CategoryModel> categories;
  final bool isBalanceVisible;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _TransactionTile({
    required this.tx,
    required this.wallets,
    required this.categories,
    required this.isBalanceVisible,
    required this.onTap,
    required this.onLongPress,
  });

  String _walletName(int? id) {
    for (final w in wallets) {
      if (w.id == id) return w.name;
    }
    return 'Dompet';
  }

  CategoryModel? get _category {
    for (final c in categories) {
      if (c.id == tx.categoryId) return c;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isExpense = tx.type == 'expense';
    final isIncome = tx.type == 'income';
    final isTransfer = tx.type == 'transfer';
    final cat = _category;

    final title = (tx.merchantName != null && tx.merchantName!.isNotEmpty)
        ? tx.merchantName!
        : (tx.note != null && tx.note!.isNotEmpty)
        ? tx.note!
        : (isTransfer ? 'Pindah Saldo' : cat?.name ?? 'Transaksi');

    final walletSummary = isTransfer
        ? '${_walletName(tx.walletId)} → ${_walletName(tx.targetWalletId)}'
        : _walletName(tx.walletId);

    final parsedDate = DateTime.tryParse(tx.transactionDate)?.toLocal();
    final timeLabel = parsedDate == null
        ? ''
        : DateFormat('HH:mm').format(parsedDate);

    final prefix = isExpense
        ? '-'
        : isIncome
        ? '+'
        : '';
    final amountColor = isIncome
        ? AppTheme.incomeGreen
        : isTransfer
        ? AppTheme.primaryTeal
        : AppTheme.inkPrimary;

    final amountText = isBalanceVisible
        ? '$prefix${CurrencyFormatter.formatRupiah(tx.amount)}'
        : BalanceVisibilityNotifier.maskedBalanceText;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            CategoryIconBadge(
              iconKey: isTransfer ? 'transfer' : (cat?.icon ?? 'more_horiz'),
              colorHex: isTransfer ? null : cat?.colorHex,
              accentColor: isTransfer ? AppTheme.primaryTeal : null,
              size: 40,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                      ),
                      if (tx.needsReview) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.warningTint,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: const Text(
                            'Cek',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.warningAmber,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${cat?.name ?? (isTransfer ? 'Transfer' : 'Lain-lain')}${timeLabel.isNotEmpty ? ' · $timeLabel' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  amountText,
                  maxLines: 1,
                  softWrap: false,
                  style: AppTheme.numericStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: amountColor,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  walletSummary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.inkTertiary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
