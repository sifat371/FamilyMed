import 'package:familymed/core/formatters/quantity_format.dart';
import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/sheet.dart';
import 'package:familymed/features/medications/data/medication_repository.dart';
import 'package:familymed/features/medications/domain/member_medication.dart';
import 'package:familymed/features/today/presentation/dose_text.dart';
import 'package:familymed/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

/// "About 4 tablets left".
String stockLeftText(BuildContext context, MedicineStock stock) {
  final l10n = AppLocalizations.of(context);
  final left = stock.left;
  if (left == null) return l10n.stockRecount;
  if (left <= 0) return l10n.stockNone;
  return l10n.stockLeft(doseAmount('$left', stock.unit, l10n.localeName));
}

/// For a line in a list. Null while there is nothing to do.
String? buySoonLine(BuildContext context, MedicineStock? stock) =>
    stock == null || !stock.buySoon
    ? null
    : '${AppLocalizations.of(context).buySoon}: '
          '${stockLeftText(context, stock)}';

class StockText extends StatelessWidget {
  const StockText(this.stock, {super.key});

  final MedicineStock stock;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final day = stock.runsOutOn;
    return Column(
      key: const Key('stockText'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Text(stockLeftText(context, stock), style: text.bodyLarge),
        if (day != null)
          Text(
            [
              if (stock.buySoon) '${l10n.buySoon}: ',
              l10n.stockRunsOut(DateFormat.MMMEd(l10n.localeName).format(day)),
            ].join(),
            style: text.bodyMedium?.copyWith(
              color: stock.buySoon ? FamilyMedColors.warning : null,
              fontWeight: stock.buySoon ? FontWeight.w600 : null,
            ),
          ),
        if (stock.left != null) Text(l10n.stockHow, style: text.bodySmall),
      ],
    );
  }
}

/// What is left of one medicine, and changing it. Saved at the tap, apart from
/// the routine above it.
class StockPart extends ConsumerStatefulWidget {
  const StockPart({
    super.key,
    required this.medicine,
    required this.unit,
    required this.onSaved,
  });

  final MemberMedication medicine;
  final String unit;
  final ValueChanged<MemberMedication> onSaved;

  @override
  ConsumerState<StockPart> createState() => _StockPartState();
}

class _StockPartState extends ConsumerState<StockPart> {
  bool _working = false;
  bool _failed = false;

  Future<void> _save(
    Future<MemberMedication> Function(MedicationRepository medicines) change,
  ) async {
    // The sheet may be closed before the answer comes.
    final container = ProviderScope.containerOf(context);
    setState(() {
      _working = true;
      _failed = false;
    });
    try {
      final saved = await change(ref.read(medicationRepositoryProvider));
      container
        ..invalidate(memberMedicationsProvider(saved.familyMemberId))
        ..invalidate(runningLowProvider);
      if (mounted) widget.onSaved(saved);
    } on Object {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _count({double? addTo}) async {
    final typed = await showDialog<double>(
      context: context,
      builder: (_) => _CountDialog(
        unit: widget.unit,
        bought: addTo != null,
        mayStop: addTo == null && widget.medicine.stock != null,
      ),
    );
    if (typed == null || !mounted) return;
    final id = widget.medicine.id;
    await _save(
      (medicines) => typed < 0
          ? medicines.stopCountingStock(id)
          : medicines.countStock(id, typed + (addTo ?? 0), widget.unit),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final stock = widget.medicine.stock;
    final left = stock?.left;
    final quiet = FilledButton.styleFrom(
      backgroundColor: FamilyMedColors.primarySoft,
      foregroundColor: FamilyMedColors.textPrimary,
    );
    final count = FilledButton(
      key: const Key('countStock'),
      style: quiet,
      onPressed: _working ? null : _count,
      child: Text(
        stock == null ? l10n.countStock : l10n.countAgain,
        textAlign: TextAlign.center,
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l10n.stockTitle, style: text.titleMedium),
          if (stock == null)
            Text(l10n.stockAsk, style: text.bodyMedium)
          else
            StockText(stock),
          const SizedBox(height: 8),
          if (left == null)
            count
          else
            ButtonPair(
              FilledButton(
                key: const Key('boughtMore'),
                style: quiet,
                onPressed: _working ? null : () => _count(addTo: left),
                child: Text(l10n.boughtMore, textAlign: TextAlign.center),
              ),
              count,
            ),
          if (_failed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                l10n.networkError,
                key: const Key('stockError'),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}

/// Gives the number typed, or -1 to stop counting.
class _CountDialog extends StatefulWidget {
  const _CountDialog({
    required this.unit,
    required this.bought,
    required this.mayStop,
  });

  final String unit;
  final bool bought;
  final bool mayStop;

  @override
  State<_CountDialog> createState() => _CountDialogState();
}

class _CountDialogState extends State<_CountDialog> {
  final _number = TextEditingController();
  bool _wrong = false;

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  void _save() {
    // A Bangla keyboard writes Bangla digits, and often a comma.
    final value = double.tryParse(
      latinDigits(_number.text).trim().replaceAll(',', '.'),
    );
    if (value == null || !(value >= 0 && value <= 5000)) {
      setState(() => _wrong = true);
      return;
    }
    Navigator.of(context).pop(double.parse(value.toStringAsFixed(2)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(widget.bought ? l10n.stockHowManyBought : l10n.stockHowMany),
      content: TextField(
        key: const Key('stockNumber'),
        controller: _number,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: l10n.quantity,
          suffixText: unitName(widget.unit, l10n.localeName),
          errorText: _wrong ? l10n.requiredFieldError : null,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        if (widget.mayStop)
          TextButton(
            key: const Key('stopCounting'),
            onPressed: () => Navigator.of(context).pop(-1.0),
            child: Text(l10n.stopCounting),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('stockSave'),
          style: FilledButton.styleFrom(minimumSize: const Size(88, 48)),
          onPressed: _save,
          child: Text(l10n.saveLabel),
        ),
      ],
    );
  }
}

/// On Home: what somebody has to buy in the coming days.
class BuySoonCard extends StatelessWidget {
  const BuySoonCard(this.items, {super.key, required this.nameOf});

  final List<RunningLow> items;
  final String? Function(String memberId) nameOf;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      key: const Key('buySoon'),
      padding: const EdgeInsets.only(top: 14),
      child: Material(
        color: FamilyMedColors.warningSoft,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              child: Text(l10n.buySoon, style: text.titleMedium),
            ),
            for (final item in items)
              InkWell(
                key: Key('low-${item.medicationId}'),
                onTap: () => context.push(
                  '/family/${item.memberId}?medicine=${item.medicationId}',
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                [
                                  ?nameOf(item.memberId),
                                  nameWithStrength(item.name, item.strength),
                                ].join(': '),
                                style: text.bodyLarge,
                              ),
                              Text(
                                stockLeftText(context, item.stock),
                                style: text.bodySmall,
                              ),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
