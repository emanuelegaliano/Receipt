import 'package:flutter/material.dart';

import '../app_services.dart';
import '../art/art_ui.dart';
import '../data/database.dart';
import 'floating_bar.dart';
import 'floating_top_bar.dart';
import 'format.dart';
import 'l10n.dart';
import 'repeat_ui.dart';
import 'widgets.dart';

/// Apre i movimenti del mese scelto: tutti ("Vedi tutti" nel Riepilogo) o
/// già filtrati su [category] (toccando una categoria). Sopra il quadro del
/// giorno, come le schede.
Future<void> openExpenses(BuildContext context, {Category? category}) => Navigator.push(
  context,
  MaterialPageRoute<void>(builder: (_) => ArtBackground(child: ExpensesScreen(category: category))),
);

/// Movimenti del mese raggruppati per giorno, con ricerca e filtri.
class ExpensesScreen extends StatefulWidget {
  /// La categoria da cui si parte, già filtrata; null per tutti i movimenti.
  final Category? category;
  const ExpensesScreen({super.key, this.category});

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends State<ExpensesScreen> {
  String _query = '';
  int? _accountFilter;
  late int? _categoryFilter = widget.category?.id;

  bool _matches(ExpenseView e) {
    if (_accountFilter != null && e.account.id != _accountFilter) return false;
    if (_categoryFilter != null && e.category.id != _categoryFilter) return false;
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return e.expense.merchant.toLowerCase().contains(q) ||
        e.expense.note.toLowerCase().contains(q) ||
        e.category.name.toLowerCase().contains(q) ||
        categoryLabel(e.category, context.l10n).toLowerCase().contains(q);
  }

  /// Come eliminare le spese trascinate via, scelto in [_confirmDelete].
  final _deleting = <int, RepeatDelete>{};

  /// Una spesa che si ripete chiede se fermare anche le prossime; le altre
  /// vanno via subito (c'è "Annulla").
  Future<bool> _confirmDelete(ExpenseView item) async {
    final how = await askDeleteExpense(context, AppServices.of(context).db, item.expense, askPlain: false);
    if (how == null) return false;
    _deleting[item.expense.id] = how;
    return true;
  }

  Future<void> _deleteWithUndo(ExpenseView item) async {
    final db = AppServices.of(context).db;
    final e = item.expense;
    final stopped = await deleteExpense(db, e, _deleting.remove(e.id) ?? RepeatDelete.onlyThis);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(context.l10n.expenseDeleted(formatCents(context, e.amountCents))),
        action: SnackBarAction(
          label: context.l10n.undo,
          onPressed: () => undoDeleteExpense(db, e, stopped),
        ),
      ));
  }

  Widget _categoryChip(Category c, AppLocalizations l) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: FilterChip(
      avatar: Icon(iconOf(c), size: 18, color: Color(c.color)),
      label: Text(categoryLabel(c, l)),
      selected: _categoryFilter == c.id,
      onSelected: (s) => setState(() => _categoryFilter = s ? c.id : null),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final services = AppServices.of(context);
    final scheme = Theme.of(context).colorScheme;
    final l = context.l10n;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: FloatingAppBar(
        // Il nome della categoria finché il filtro è quello da cui si è partiti.
        title: widget.category != null && _categoryFilter == widget.category!.id
            ? categoryLabel(widget.category!, l)
            : l.navTransactions,
        actions: const [PaintingInfoButton()],
      ),
      body: EdgeFade(
        child: ValueListenableBuilder<DateTime>(
          valueListenable: services.month,
          builder: (context, month, _) => StreamBuilder<List<ExpenseView>>(
            stream: services.db.watchExpenses(month, nextMonth(month)),
            builder: (context, snap) {
              final all = snap.data ?? const <ExpenseView>[];
              final items = all.where(_matches).toList();
              final accounts = {for (final e in all) e.account.id: e.account}.values.toList();
              // La categoria di partenza c'è sempre, per prima, anche senza spese
              // nel mese: così si vede che il filtro è attivo e lo si può togliere.
              final start = widget.category;
              final categories = {
                for (final c in [?start, ...all.map((e) => e.category)]) c.id: c,
              }.values.toList();

              // Raggruppa per giorno (la lista arriva già ordinata per data).
              final groups = <DateTime, List<ExpenseView>>{};
              for (final e in items) {
                final d = e.expense.date;
                groups.putIfAbsent(DateTime(d.year, d.month, d.day), () => []).add(e);
              }

              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: SizedBox(height: topClearance(context))),
                  const SliverToBoxAdapter(child: MonthSwitcher()),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: TextField(
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: l.searchHint,
                          isDense: true,
                          // Senza etichetta: il campo pieno lascerebbe in alto il suo posto e
                          // la scritta finirebbe più su della lente.
                          contentPadding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        onChanged: (v) => setState(() => _query = v.trim()),
                      ),
                    ),
                  ),
                  if (accounts.length > 1 || categories.length > 1 || _categoryFilter != null || _accountFilter != null)
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: 48,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          children: [
                            if (start != null) _categoryChip(start, l),
                            for (final a in accounts)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: FilterChip(
                                  avatar: Icon(accountIcon(a.kind), size: 18),
                                  label: Text(accountLabel(a, l)),
                                  selected: _accountFilter == a.id,
                                  onSelected: (s) => setState(() => _accountFilter = s ? a.id : null),
                                ),
                              ),
                            for (final c in categories)
                              if (c.id != start?.id) _categoryChip(c, l),
                          ],
                        ),
                      ),
                    ),
                  if (snap.hasData && items.isEmpty)
                    SliverToBoxAdapter(
                      child: all.isEmpty
                          ? EmptyState(
                              icon: Icons.receipt_long_outlined,
                              title: l.noTransactionsTitle,
                              message: l.noTransactionsMessage,
                            )
                          : EmptyState(
                              icon: Icons.search_off,
                              title: l.noResultsTitle,
                              message: l.noResultsMessage,
                            ),
                    ),
                  for (final entry in groups.entries) ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(formatDay(context, entry.key),
                                  style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
                            ),
                            Text(formatCents(context, entry.value.fold(0, (s, e) => s + e.expense.amountCents)),
                                style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
                          ],
                        ),
                      ),
                    ),
                    // Le spese del giorno in una card, con una riga sottile tra l'una e l'altra.
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      sliver: SliverToBoxAdapter(
                        child: Card(
                          child: Column(
                            children: [
                              for (final (i, e) in entry.value.indexed) ...[
                                if (i > 0) const Divider(height: 1, indent: 72, endIndent: 16),
                                Dismissible(
                                  key: ValueKey(e.expense.id),
                                  direction: DismissDirection.endToStart,
                                  background: Container(
                                    color: scheme.errorContainer,
                                    alignment: Alignment.centerRight,
                                    padding: const EdgeInsets.only(right: 24),
                                    child: Icon(Icons.delete_outline, color: scheme.onErrorContainer),
                                  ),
                                  confirmDismiss: (_) => _confirmDelete(e),
                                  onDismissed: (_) => _deleteWithUndo(e),
                                  child: ExpenseTile(e),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                  SliverToBoxAdapter(child: SizedBox(height: bottomClearance(context))),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
