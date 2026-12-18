import 'package:flutter/material.dart';

/// Search box of a console list. Filters as the user types.
///
/// The owner keeps the text: this field only follows it, so it survives every
/// reload of the list and can be cleared from elsewhere (LIMPIAR FILTROS).
class ConsoleSearchField extends StatefulWidget {
  const ConsoleSearchField({
    required this.text,
    required this.hintText,
    required this.onChanged,
    this.fieldKey,
    this.clearKey,
    super.key,
  });

  final String text;
  final String hintText;
  final ValueChanged<String> onChanged;

  final Key? fieldKey;
  final Key? clearKey;

  @override
  State<ConsoleSearchField> createState() => _ConsoleSearchFieldState();
}

class _ConsoleSearchFieldState extends State<ConsoleSearchField> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.text,
  );

  @override
  void didUpdateWidget(covariant ConsoleSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != _controller.text) {
      _controller.value = TextEditingValue(
        text: widget.text,
        selection: TextSelection.collapsed(offset: widget.text.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: widget.fieldKey,
    controller: _controller,
    onChanged: widget.onChanged,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      isDense: true,
      prefixIcon: const Icon(Icons.search),
      hintText: widget.hintText,
      border: const OutlineInputBorder(),
      suffixIcon: widget.text.isEmpty
          ? null
          : IconButton(
              key: widget.clearKey,
              tooltip: 'Borrar búsqueda',
              icon: const Icon(Icons.close),
              onPressed: () => widget.onChanged(''),
            ),
    ),
  );
}
