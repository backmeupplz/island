import "package:material_ui/material_ui.dart";

class IslandCard extends StatelessWidget {
  const IslandCard({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.surfaceContainerLowest,
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: children,
          ),
        ),
      ),
    );
  }
}

class CardButtons extends StatelessWidget {
  const CardButtons({required this.primary, this.secondary, super.key});

  final (String, void Function()?)? primary;
  final (String, void Function()?)? secondary;

  @override
  Widget build(BuildContext context) {
    const size = Size(0, 44);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );
    return Row(
      spacing: 8,
      children: [
        if (primary case (final String label, final onPressed))
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: size,
                shape: shape,
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
              onPressed: onPressed,
              child: Text(label),
            ),
          ),
        if (secondary case (final String label, final onPressed))
          Expanded(
            child: OutlinedButton(onPressed: onPressed, child: Text(label)),
          ),
      ],
    );
  }
}
