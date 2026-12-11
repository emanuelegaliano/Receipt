import 'package:flutter/material.dart';

import '../app_services.dart';
import '../art/art_ui.dart';
import '../data/recurring.dart';
import '../security/app_lock.dart';
import '../update/update_ui.dart';
import 'categories_screen.dart';
import 'dashboard_screen.dart';
import 'expense_form_screen.dart';
import 'format.dart';
import 'l10n.dart';
import 'scan_flow.dart';
import 'trends_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      recoverLostScan(context);
      // Le scelte della prima apertura, una dopo l'altra: aggiornamenti, poi
      // il quadro del giorno.
      await askUpdateConsentOnStart(context);
      if (!mounted) return;
      checkForUpdatesOnStart(context);
      askDailyArtOnStart(context);
    });
  }

  RecurringService? _recurring;
  AppLock? _lock;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_lock != null) return;
    final services = AppServices.of(context);
    _lock = services.lock..addListener(_scheduleAdded);
    _recurring = services.recurring?..added.addListener(_scheduleAdded);
    _scheduleAdded();
  }

  @override
  void dispose() {
    _lock?.removeListener(_scheduleAdded);
    _recurring?.added.removeListener(_scheduleAdded);
    super.dispose();
  }

  /// Le spese ricorrenti aggiunte dall'app si dicono appena l'app è sbloccata.
  void _scheduleAdded() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _showAdded());
    WidgetsBinding.instance.scheduleFrame();
  }

  void _showAdded() {
    final added = _recurring?.added;
    if (!mounted || added == null || added.value.isEmpty || _lock?.state != AppLockState.unlocked) return;
    final items = added.value;
    added.value = const [];
    final l = context.l10n;
    final first = items.first;
    final name = first.expense.merchant.isEmpty ? categoryLabel(first.category, l) : first.expense.merchant;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(items.length == 1
          ? l.recurringAddedOne(name, formatCents(context, first.expense.amountCents))
          : l.recurringAddedMany(items.length)),
      duration: const Duration(seconds: 6),
    ));
  }

  void _openAddSheet() {
    final l = context.l10n;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _AddOption(
                icon: Icons.photo_camera_outlined,
                title: l.addScanTitle,
                subtitle: l.addScanSubtitle,
                onTap: () {
                  Navigator.pop(ctx);
                  startScan(context, fromCamera: true);
                },
              ),
              _AddOption(
                icon: Icons.photo_library_outlined,
                title: l.addGalleryTitle,
                subtitle: l.addGallerySubtitle,
                onTap: () {
                  Navigator.pop(ctx);
                  startScan(context, fromCamera: false);
                },
              ),
              _AddOption(
                icon: Icons.edit_outlined,
                title: l.addManualTitle,
                subtitle: l.addManualSubtitle,
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const ExpenseFormScreen()));
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // Il quadro del giorno sta dietro le schermate principali (le tre schede
    // e i movimenti); le altre (impostazioni, moduli) restano su fondo pieno.
    return ArtBackground(
      child: Scaffold(
        body: IndexedStack(
          index: _tab,
          children: const [
            // I movimenti non hanno una scheda: si aprono da "Vedi tutti" o
            // toccando una categoria nel Riepilogo.
            DashboardScreen(),
            // Previsione, limiti e giorni della settimana: fuori dal Riepilogo,
            // che resta breve.
            TrendsScreen(),
            CategoriesScreen(),
          ],
        ),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: _openAddSheet,
          icon: const Icon(Icons.add),
          label: Text(l.add),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.pie_chart_outline),
              selectedIcon: const Icon(Icons.pie_chart),
              label: l.navSummary,
            ),
            NavigationDestination(
              icon: const Icon(Icons.insights_outlined),
              selectedIcon: const Icon(Icons.insights),
              label: l.navTrends,
            ),
            NavigationDestination(
              icon: const Icon(Icons.category_outlined),
              selectedIcon: const Icon(Icons.category),
              label: l.navCategories,
            ),
          ],
        ),
      ),
    );
  }
}

class _AddOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _AddOption({required this.icon, required this.title, required this.subtitle, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      leading: CircleAvatar(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        child: Icon(icon),
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: onTap,
    );
  }
}
