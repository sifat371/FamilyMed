import 'dart:math';

import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:flutter/material.dart';

/// A small capsule in a colour that stays with the medicine everywhere. It
/// helps the eye follow a row; it is not a picture of the real medicine.
class MedicineMark extends StatelessWidget {
  const MedicineMark(this.name, {super.key});

  final String name;

  static const _colors = [
    Color(0xFFFF8A66),
    Color(0xFF5FB8A5),
    Color(0xFFF2B84B),
    Color(0xFF7EA6E8),
    Color(0xFFB79AE0),
    Color(0xFFE27D9B),
  ];

  static Color colorOf(String name) {
    final seed = name.trim().toLowerCase().codeUnits.fold(
      5,
      (hash, unit) => (hash * 33 + unit) & 0xffffff,
    );
    return _colors[seed % _colors.length];
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5),
        child: Transform.rotate(
          angle: 28 * pi / 180,
          child: Container(
            width: 12,
            height: 26,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: Border.all(
                color: FamilyMedColors.textPrimary.withValues(alpha: .13),
              ),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [.5, .5],
                colors: [colorOf(name), const Color(0xFFF3E4DC)],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A medicine in a list: its mark, its name, and how it is taken.
class MedicineLine extends StatelessWidget {
  const MedicineLine({
    super.key,
    required this.name,
    this.detail,
    this.warning,
    this.trailing,
    this.onTap,
  });

  final String name;
  final String? detail;

  /// Something about it that needs somebody soon.
  final String? warning;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final detail = this.detail;
    final warning = this.warning;
    return Semantics(
      container: true,
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              children: [
                MedicineMark(name),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        style: text.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (detail != null && detail.isNotEmpty)
                        Text(detail, style: text.bodySmall),
                      if (warning != null)
                        Text(
                          warning,
                          style: text.bodySmall?.copyWith(
                            color: FamilyMedColors.warning,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
                if (onTap != null)
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: FamilyMedColors.textSecondary,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
