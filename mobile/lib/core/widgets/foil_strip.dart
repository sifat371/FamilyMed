import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:familymed/core/widgets/medicine_mark.dart';
import 'package:flutter/material.dart';

/// A pocket that still holds its tablet is still to be taken.
enum PocketState { taken, skipped, now, notMarked, later }

class Pocket {
  const Pocket({
    required this.medicine,
    required this.state,
    required this.label,
    required this.note,
  });

  /// Gives the tablet its colour.
  final String medicine;
  final PocketState state;

  /// When: "8 AM".
  final String label;

  /// How it stands, in words: "Taken". Colour and shape are never the only sign.
  final String note;

  bool get isOpen => switch (state) {
    PocketState.taken || PocketState.skipped => false,
    _ => true,
  };

  IconData? get icon => switch (state) {
    PocketState.taken => Icons.check_rounded,
    PocketState.skipped => Icons.remove_rounded,
    _ => null,
  };
}

const _foil = LinearGradient(
  begin: Alignment(-1, -.6),
  end: Alignment(1, .6),
  colors: [
    Color(0xFFE4E9EA),
    Color(0xFFFBFCFC),
    Color(0xFFC9D1D3),
    Color(0xFFEEF1F1),
    Color(0xFFCFD6D8),
  ],
  stops: [0, .28, .55, .78, 1],
);
const _ink = Color(0xFF23312F);
const _emptied = Color(0xFF6F7D7E);
const _now = Color(0xFFFF7A4F);

/// The day as a foil tablet strip. Purely a picture: nothing on it is pressed.
class FoilStrip extends StatelessWidget {
  const FoilStrip(this.pockets, {super.key});

  final List<Pocket> pockets;

  @override
  Widget build(BuildContext context) {
    if (pockets.isEmpty) return const SizedBox.shrink();
    final large = MediaQuery.textScalerOf(context).scale(10) > 13;
    final most = large ? 3 : 4;
    final count = pockets.length;
    // Five are better as three and two than as four and one.
    final perRow = count <= most ? count : ((count + 1) ~/ 2).clamp(2, most);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: _foil,
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x33000000),
            blurRadius: 14,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        spacing: 12,
        children: [
          for (var from = 0; from < count; from += perRow)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 10,
              children: [
                for (var i = from; i < from + perRow; i++)
                  Expanded(
                    child: i < count
                        ? _PocketView(pockets[i])
                        : const SizedBox.shrink(),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _PocketView extends StatelessWidget {
  const _PocketView(this.pocket);

  final Pocket pocket;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.bodySmall;
    final strong =
        pocket.state == PocketState.now ||
        pocket.state == PocketState.notMarked;
    return MergeSemantics(
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(34),
              border: Border.all(
                width: 3.5,
                color: strong ? _now : Colors.transparent,
              ),
            ),
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(28),
                gradient: pocket.isOpen
                    ? const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFFF3F6F6), Color(0xFFB9C4C6)],
                      )
                    : const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF5B696A), _emptied],
                      ),
              ),
              child: pocket.icon == null
                  ? _Tablet(MedicineMark.colorOf(pocket.medicine))
                  : Icon(pocket.icon, color: Colors.white, size: 34),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            pocket.label,
            textAlign: TextAlign.center,
            style: text?.copyWith(color: _ink, fontWeight: FontWeight.w600),
          ),
          Text(
            pocket.note,
            textAlign: TextAlign.center,
            style: text?.copyWith(
              color: _ink,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _Tablet extends StatelessWidget {
  const _Tablet(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: .66,
    child: Center(
      child: Container(
        height: 26,
        constraints: const BoxConstraints(maxWidth: 62),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(13),
          gradient: LinearGradient(
            stops: const [.5, .5],
            colors: [color, const Color(0xFFFFF4EC)],
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 4,
              offset: Offset(0, 2),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The same day, small enough to stand in a row. [label] is what a screen
/// reader says.
class MiniStrip extends StatelessWidget {
  const MiniStrip(this.pockets, {super.key, required this.label});

  final List<Pocket> pockets;
  final String label;

  /// More would push the name off the row.
  static const _most = 6;

  @override
  Widget build(BuildContext context) {
    if (pockets.isEmpty) return const SizedBox.shrink();
    // The newest matter most; earlier ones are on the person's page.
    final shown = pockets.length <= _most
        ? pockets
        : pockets.sublist(pockets.length - _most);
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            gradient: _foil,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 3,
            children: [for (final pocket in shown) _MiniPocket(pocket)],
          ),
        ),
      ),
    );
  }
}

class _MiniPocket extends StatelessWidget {
  const _MiniPocket(this.pocket);

  final Pocket pocket;

  @override
  Widget build(BuildContext context) {
    final strong =
        pocket.state == PocketState.now ||
        pocket.state == PocketState.notMarked;
    return Container(
      width: 19,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: pocket.isOpen ? MedicineMark.colorOf(pocket.medicine) : _emptied,
        borderRadius: BorderRadius.circular(9.5),
        border: Border.all(
          width: strong ? 2.5 : 1,
          color: strong ? FamilyMedColors.warning : const Color(0x33000000),
        ),
      ),
      child: pocket.icon == null
          ? null
          : Icon(pocket.icon, size: 15, color: Colors.white),
    );
  }
}
