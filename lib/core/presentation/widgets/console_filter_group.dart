import 'package:flutter/material.dart';

/// One filter of a list: its label, and a chip for each value.
class ConsoleFilterGroup extends StatelessWidget {
  const ConsoleFilterGroup({
    required this.label,
    required this.chips,
    super.key,
  });

  final String label;
  final List<Widget> chips;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      ...chips,
    ],
  );
}
