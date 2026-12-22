import 'package:flutter/material.dart';

class CountUpText extends StatefulWidget {
  final num value;
  final TextStyle? style;
  final String? prefix;
  final String? suffix;
  final int decimalPlaces;
  final Duration duration;
  final String? semanticLabel;
  final String Function(num)? formatter;

  const CountUpText({
    super.key,
    required this.value,
    this.style,
    this.prefix,
    this.suffix,
    this.decimalPlaces = 0,
    this.duration = const Duration(milliseconds: 350),
    this.semanticLabel,
    this.formatter,
  });

  @override
  State<CountUpText> createState() => _CountUpTextState();
}

class _CountUpTextState extends State<CountUpText> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  num _oldValue = 0;

  @override
  void initState() {
    super.initState();
    _oldValue = widget.value;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
    );
    _animation = Tween<double>(
      begin: widget.value.toDouble(),
      end: widget.value.toDouble(),
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    ));
  }

  @override
  void didUpdateWidget(CountUpText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _oldValue = oldWidget.value;
      _controller.reset();
      _animation = Tween<double>(
        begin: _oldValue.toDouble(),
        end: widget.value.toDouble(),
      ).animate(CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
      ));
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    // Ensure display font is used as scoreboard default if none is provided
    final defaultStyle = Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontFamily: 'SpaceGrotesk',
      fontWeight: FontWeight.bold,
    );

    final textStyle = (widget.style ?? defaultStyle)?.copyWith(
      fontFamily: 'SpaceGrotesk', // Hard mandate: ALL stats use Space Grotesk
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    final String finalFormatted = widget.formatter != null
        ? widget.formatter!(widget.value)
        : widget.value.toStringAsFixed(widget.decimalPlaces);
    final String finalText =
        '${widget.prefix ?? ''}$finalFormatted${widget.suffix ?? ''}';

    if (reduced) {
      return Semantics(
        label: widget.semanticLabel ?? 'Stat value: $finalText',
        value: finalText,
        child: Text(finalText, style: textStyle),
      );
    }

    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        final animatedVal = _animation.value;
        final formattedValue = widget.formatter != null
            ? widget.formatter!(animatedVal)
            : animatedVal.toStringAsFixed(widget.decimalPlaces);
        final displayText = '${widget.prefix ?? ''}$formattedValue${widget.suffix ?? ''}';

        // Screen readers always announce the final real value immediately.
        return Semantics(
          label: widget.semanticLabel ?? 'Stat value: $finalText',
          value: finalText,
          excludeSemantics: true,
          child: Text(
            displayText,
            style: textStyle,
          ),
        );
      },
    );
  }
}
