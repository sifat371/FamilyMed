import 'package:familymed/core/theme/familymed_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The green top of Home: what matters now, in white on one calm colour.
class GreenHead extends StatelessWidget {
  const GreenHead({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 6, 16, 18),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => OnGreen(
    child: ColoredBox(
      color: FamilyMedColors.primary,
      child: SafeArea(
        bottom: false,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

/// White text and icons for everything inside.
class OnGreen extends StatelessWidget {
  const OnGreen({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Theme(
        data: theme.copyWith(
          textTheme: theme.textTheme.apply(
            bodyColor: Colors.white,
            displayColor: Colors.white,
          ),
        ),
        child: IconTheme.merge(
          data: const IconThemeData(color: Colors.white),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Colors.white),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// The answer that matters now.
ButtonStyle actionButtonStyle() => FilledButton.styleFrom(
  backgroundColor: FamilyMedColors.action,
  foregroundColor: FamilyMedColors.onAction,
);

/// A choice on the green that is as good as its neighbour.
ButtonStyle whiteButtonStyle() => FilledButton.styleFrom(
  backgroundColor: Colors.white,
  foregroundColor: FamilyMedColors.textPrimary,
);

/// Something else one can do, on the green.
ButtonStyle quietButtonStyle() => FilledButton.styleFrom(
  backgroundColor: FamilyMedColors.primaryDeep,
  foregroundColor: Colors.white,
);
