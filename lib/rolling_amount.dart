import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

/// Roll each column independently, keeping the currency and separators still.
class RollingAmount extends StatefulWidget {
  const RollingAmount({
    required this.amount,
    required this.format,
    required this.style,
    super.key,
  });

  final double amount;
  final String Function(double) format;
  final TextStyle? style;

  @override
  State<RollingAmount> createState() => _RollingAmountState();
}

class _RollingAmountState extends State<RollingAmount>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1500),
  )..value = 1;
  // Index from the right so adding a thousands separator doesn't shift cents.
  final _columns =
      <({String char, Tween<double>? roll, Tween<double> width})>[];

  double get _progress => Curves.easeInOutCubic.transform(_controller.value);

  @override
  void didUpdateWidget(RollingAmount oldWidget) {
    super.didUpdateWidget(oldWidget);
    final before = oldWidget.format(oldWidget.amount).split(' ').last;
    final after = widget.format(widget.amount).split(' ').last;
    if (before == after) return;
    final progress = _progress;
    final increasing = widget.amount > oldWidget.amount;
    final previous = _columns.toList();
    _columns.clear();
    for (var i = 0;
        i < after.length || i < before.length || i < previous.length;
        i++) {
      final prior = i < previous.length ? previous[i] : null;
      final old = i < before.length ? before[before.length - 1 - i] : null;
      final next = i < after.length ? after[after.length - 1 - i] : null;
      final width =
          prior?.width.transform(progress) ?? (old == null ? 0.0 : 1.0);
      if (next == null && width == 0) break;
      final char = next ?? old ?? prior!.char;
      Tween<double>? roll;
      if (int.tryParse(char) != null) {
        // A second tap continues from the visible fractional position.
        final start =
            (prior?.roll?.transform(progress) ?? double.parse(old ?? '0')) % 10;
        var end = double.parse(next ?? '0');
        if (increasing && end < start) end += 10;
        if (!increasing && end > start) end -= 10;
        roll = Tween(begin: start, end: end);
      }
      _columns.add((
        char: char,
        roll: roll,
        width: Tween<double>(begin: width, end: next == null ? 0 : 1)
      ));
    }
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.format(widget.amount);
    final style = (widget.style ?? DefaultTextStyle.of(context).style)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              if (reduceMotion || _controller.isCompleted) {
                return Text(label, style: style);
              }
              final progress = _progress;
              return Row(
                mainAxisSize: MainAxisSize.min,
                textDirection: TextDirection.ltr,
                children: [
                  Text(label.substring(0, label.lastIndexOf(' ') + 1),
                      style: style),
                  for (final column in _columns.reversed)
                    _sizedColumn(
                        column.width.transform(progress),
                        column.roll == null
                            ? Text(column.char, style: style)
                            : _wheel(column.roll!.transform(progress), style)),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _sizedColumn(double width, Widget child) {
    if (width == 1) return child;
    return ClipRect(
        child: Align(
      widthFactor: width,
      child: Opacity(opacity: width, child: child),
    ));
  }

  Widget _wheel(double position, TextStyle style) {
    final digit = position.floor();
    final fraction = position - digit;
    if (fraction == 0) return Text('${digit % 10}', style: style);
    return ClipRect(
      child: Stack(children: [
        for (var step = 0; step <= 1; step++)
          FractionalTranslation(
            translation: Offset(0, step - fraction),
            child: Text('${(digit + step) % 10}', style: style),
          ),
      ]),
    );
  }
}
