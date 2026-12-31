import 'package:flutter/material.dart';

class TextTabs extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  final double fontSize;

  const TextTabs({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
    this.fontSize = 15,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const gap = 22.0;
    final scaler = MediaQuery.textScalerOf(context);
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w700,
      height: 1.2,
    );
    final widths = labels.map((label) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      return painter.width;
    }).toList();
    var left = 0.0;
    for (var i = 0; i < index && i < widths.length; i++) {
      left += widths[i] + gap;
    }
    final barLeft =
        left + (widths.isEmpty ? 0 : widths[index.clamp(0, widths.length - 1)]) / 2 - 9;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < labels.length; i++)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(i),
                    child: Padding(
                      padding: EdgeInsets.only(right: i == labels.length - 1 ? 0 : gap),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 180),
                        style: style.copyWith(
                          color: i == index ? scheme.onSurface : scheme.onSurfaceVariant,
                        ),
                        child: Text(labels[i]),
                      ),
                    ),
                  ),
              ],
            ),
            AnimatedPositioned(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              left: barLeft,
              bottom: -7,
              child: Container(
                width: 18,
                height: 3,
                decoration: BoxDecoration(
                  color: scheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Color softDividerColor(BuildContext context) {
  return Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08);
}
