import 'package:flutter/material.dart';

/// Lightweight Obsidian-Titanium gradient scrim (WO-09).
///
/// Guarantees WCAG-AA foreground legibility over illustrated stage photography
/// without ever introducing expensive `BackdropFilter` passes inside scrolling
/// views or auth forms.
class ArenaBackdropScrim extends StatelessWidget {
  final double topOpacity;
  final double midOpacity;
  final double bottomOpacity;

  const ArenaBackdropScrim({
    super.key,
    this.topOpacity = 0.55,
    this.midOpacity = 0.82,
    this.bottomOpacity = 0.95,
  });

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0.0, 0.45, 1.0],
            colors: [
              Color.fromRGBO(10, 12, 16, topOpacity),
              Color.fromRGBO(10, 12, 16, midOpacity),
              Color.fromRGBO(10, 12, 16, bottomOpacity),
            ],
          ),
        ),
      ),
    );
  }
}
