import 'package:flutter/foundation.dart';

import 'database.dart';

/// Aggiunge le copie delle spese ricorrenti quando arriva il loro giorno:
/// all'apertura (dopo lo sblocco) e tornando all'app. [added] tiene le
/// ultime aggiunte, finché qualcuno non le mostra e lo svuota.
class RecurringService {
  final AppDatabase db;
  RecurringService(this.db);

  final added = ValueNotifier<List<ExpenseView>>(const []);

  Future<void> _running = Future.value();

  /// Una alla volta: l'apertura e il ritorno all'app possono arrivare
  /// insieme, e due giri in parallelo aggiungerebbero due copie.
  Future<void> catchUp() {
    final next = _running.catchError((_) {}).then((_) async {
      final ids = await db.addDueRecurring();
      if (ids.isNotEmpty) added.value = [...added.value, ...await db.expenseViews(ids)];
    });
    _running = next;
    return next;
  }
}
