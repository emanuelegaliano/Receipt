import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/database.dart';
import 'format.dart';
import 'l10n.dart';

/// "Non si ripete", "Ogni mese", "Ogni 2 settimane".
String repeatLabel(AppLocalizations l, Repeat? r) => r == null
    ? l.repeatNever
    : switch (r.unit) {
        RepeatUnit.day => l.repeatEveryDays(r.every),
        RepeatUnit.week => l.repeatEveryWeeks(r.every),
        RepeatUnit.month => l.repeatEveryMonths(r.every),
        RepeatUnit.year => l.repeatEveryYears(r.every),
      };

String _unitLabel(AppLocalizations l, RepeatUnit u, int n) => switch (u) {
      RepeatUnit.day => l.unitDays(n),
      RepeatUnit.week => l.unitWeeks(n),
      RepeatUnit.month => l.unitMonths(n),
      RepeatUnit.year => l.unitYears(n),
    };

/// "Prossima: lunedì 11 gennaio" (con l'anno se non è quest'anno).
String nextLabel(BuildContext context, DateTime d) {
  final locale = context.localeTag;
  final f = d.year == DateTime.now().year ? DateFormat.MMMMEEEEd(locale) : DateFormat.yMMMMEEEEd(locale);
  return context.l10n.repeatNext(f.format(d));
}

/// La scelta fatta nel foglio "Ripeti".
class RepeatPick {
  final Repeat? repeat;
  const RepeatPick(this.repeat);
}

/// Il foglio "Ripeti": le scelte pronte, quella personalizzata attuale (se
/// c'è) e "Personalizzato…". [nextFor] dice quando arriverebbe la prossima
/// copia, per la finestra personalizzata. null se si chiude senza scegliere.
Future<RepeatPick?> pickRepeat(
  BuildContext context, {
  required Repeat? current,
  required DateTime Function(Repeat) nextFor,
}) async {
  final l = context.l10n;
  final custom = await showModalBottomSheet<Object>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) {
      final scheme = Theme.of(ctx).colorScheme;
      Widget option(Repeat? r) {
        final selected = r == current;
        return ListTile(
          leading: Icon(
            selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
            color: selected ? scheme.primary : scheme.onSurfaceVariant,
          ),
          title: Text(repeatLabel(l, r)),
          selected: selected,
          onTap: () => Navigator.pop(ctx, RepeatPick(r)),
        );
      }

      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(l.repeat, style: Theme.of(ctx).textTheme.titleLarge),
              ),
              option(null),
              for (final r in Repeat.standard) option(r),
              if (current != null && !current.isStandard) option(current),
              ListTile(
                leading: Icon(Icons.tune, color: scheme.onSurfaceVariant),
                title: Text(l.repeatCustom),
                onTap: () => Navigator.pop(ctx, #custom),
              ),
            ],
          ),
        ),
      );
    },
  );
  if (custom is RepeatPick) return custom;
  if (custom != #custom || !context.mounted) return null;
  final r = await showDialog<Repeat>(
    context: context,
    builder: (_) => _CustomRepeatDialog(initial: current ?? Repeat.monthly, nextFor: nextFor),
  );
  return r == null ? null : RepeatPick(r);
}

/// "Ripeti ogni": un numero da 1 a 99 e giorni, settimane, mesi o anni.
class _CustomRepeatDialog extends StatefulWidget {
  final Repeat initial;
  final DateTime Function(Repeat) nextFor;
  const _CustomRepeatDialog({required this.initial, required this.nextFor});

  @override
  State<_CustomRepeatDialog> createState() => _CustomRepeatDialogState();
}

class _CustomRepeatDialogState extends State<_CustomRepeatDialog> {
  late int _every = widget.initial.every;
  late RepeatUnit _unit = widget.initial.unit;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final repeat = Repeat(_unit, _every);
    return AlertDialog(
      title: Text(l.repeatEveryTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton.outlined(
                tooltip: l.repeatLess,
                onPressed: _every > 1 ? () => setState(() => _every--) : null,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 80,
                child: Text('$_every', textAlign: TextAlign.center, style: text.headlineMedium),
              ),
              IconButton.outlined(
                tooltip: l.repeatMore,
                onPressed: _every < Repeat.maxEvery ? () => setState(() => _every++) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final u in RepeatUnit.values)
                ChoiceChip(
                  label: Text(_unitLabel(l, u, _every)),
                  selected: _unit == u,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _unit = u),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Text(
            nextLabel(context, widget.nextFor(repeat)),
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: () => Navigator.pop(context, repeat), child: Text(l.repeatDone)),
      ],
    );
  }
}

/// La riga "Ripeti" del modulo: colorata quando la spesa si ripete.
class RepeatRow extends StatelessWidget {
  final Repeat? repeat;
  final DateTime? next;

  /// La spesa fa parte di una ripetizione che si ferma (o si è fermata).
  final bool stopping;
  final VoidCallback onTap;
  const RepeatRow({super.key, required this.repeat, required this.next, required this.stopping, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final on = repeat != null;
    final subtitle = on && next != null ? nextLabel(context, next!) : (stopping ? l.repeatStops : null);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      tileColor: on ? scheme.secondaryContainer : null,
      iconColor: on ? scheme.onSecondaryContainer : null,
      textColor: on ? scheme.onSecondaryContainer : null,
      leading: const Icon(Icons.repeat),
      title: Text(on ? repeatLabel(l, repeat) : l.repeat),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: Icon(Icons.expand_more, color: on ? scheme.onSecondaryContainer : scheme.onSurfaceVariant),
      onTap: onTap,
    );
  }
}

enum RepeatDelete { onlyThis, alsoNext }

/// Chiede come eliminare [e]. Se si ripete ancora: "Solo questa" (la
/// ripetizione continua) o "Anche le prossime" (si ferma). Altrimenti la
/// solita domanda, o nessuna se ![askPlain]. null se si annulla.
Future<RepeatDelete?> askDeleteExpense(BuildContext context, AppDatabase db, Expense e, {bool askPlain = true}) async {
  final l = context.l10n;
  final rec = e.recurrenceId == null ? null : await db.recurrenceById(e.recurrenceId!);
  final active = rec != null && rec.nextDate != null;
  // L'unica spesa della ripetizione: senza di lei non c'è niente da ripetere.
  final alone = active && await db.recurrenceExpenseCount(rec.id) <= 1;
  if (!context.mounted) return null;
  if (active && !alone) {
    final name = e.merchant.isEmpty ? formatCents(context, e.amountCents) : e.merchant;
    final how = repeatLabel(l, Repeat(rec.unit, rec.every));
    return showDialog<RepeatDelete>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.deleteExpenseTitle),
        content: Text(l.deleteRecurringMessage(name, how[0].toLowerCase() + how.substring(1))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l.cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, RepeatDelete.alsoNext), child: Text(l.deleteAlsoNext)),
          FilledButton(onPressed: () => Navigator.pop(ctx, RepeatDelete.onlyThis), child: Text(l.deleteOnlyThis)),
        ],
      ),
    );
  }
  final choice = alone ? RepeatDelete.alsoNext : RepeatDelete.onlyThis;
  if (!askPlain) return choice;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(l.deleteExpenseTitle),
      content: Text(l.deleteExpenseMessage),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l.cancel)),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l.delete)),
      ],
    ),
  );
  return ok == true ? choice : null;
}

/// Elimina [e] come scelto. Restituisce cosa serve per rimetterla con
/// [undoDeleteExpense].
Future<DateTime?> deleteExpense(AppDatabase db, Expense e, RepeatDelete how) => db.transaction(() async {
      await db.deleteExpense(e.id);
      if (how == RepeatDelete.alsoNext && e.recurrenceId != null) return db.stopRecurrence(e.recurrenceId!);
      return null;
    });

/// Rimette [e] e, se l'eliminazione l'aveva fermata, la sua ripetizione.
Future<void> undoDeleteExpense(AppDatabase db, Expense e, DateTime? stoppedNext) => db.transaction(() async {
      await db.restoreExpense(e);
      if (stoppedNext != null && e.recurrenceId != null) await db.resumeRecurrence(e.recurrenceId!, stoppedNext);
    });
