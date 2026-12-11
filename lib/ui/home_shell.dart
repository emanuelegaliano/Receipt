import 'package:flutter/material.dart';

import '../app_services.dart';
import '../art/art_ui.dart';
import '../data/recurring.dart';
import '../security/app_lock.dart';
import '../update/update_ui.dart';
import 'add_menu.dart';
import 'categories_screen.dart';
import 'dashboard_screen.dart';
import 'expense_form_screen.dart';
import 'floating_bar.dart';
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
        // Le schede scorrono sotto la barra sospesa.
        extendBody: true,
        bottomNavigationBar: FloatingNavBar(
          selectedIndex: _tab,
          onSelected: (i) => setState(() => _tab = i),
          addLabel: l.add,
          addItems: [
            AddMenuItem(
              icon: Icons.photo_camera_outlined,
              label: l.addScanTitle,
              hint: l.addScanSubtitle,
              onSelected: () => startScan(context, fromCamera: true),
            ),
            AddMenuItem(
              icon: Icons.photo_library_outlined,
              label: l.addGalleryTitle,
              hint: l.addGallerySubtitle,
              onSelected: () => startScan(context, fromCamera: false),
            ),
            AddMenuItem(
              icon: Icons.edit_outlined,
              label: l.addManualTitle,
              hint: l.addManualSubtitle,
              onSelected: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ExpenseFormScreen())),
            ),
          ],
          items: [
            FloatingNavItem(icon: Icons.pie_chart_outline, selectedIcon: Icons.pie_chart, label: l.navSummary),
            FloatingNavItem(icon: Icons.insights_outlined, selectedIcon: Icons.insights, label: l.navTrends),
            FloatingNavItem(icon: Icons.category_outlined, selectedIcon: Icons.category, label: l.navCategories),
          ],
        ),
      ),
    );
  }
}
