import 'package:flutter/material.dart';

/// Constrains the navigator itself so dialogs and floating controls share the
/// same viewport as the page on a desktop browser.
Widget webPhoneFrame(BuildContext context, Widget? child) {
  return ColoredBox(
    color: const Color(0xfff1f3f6),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: LayoutBuilder(
          builder:
              (context, constraints) => SizedBox.expand(
                child: MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(size: constraints.biggest),
                  child: ClipRect(child: child ?? const SizedBox.shrink()),
                ),
              ),
        ),
      ),
    ),
  );
}
