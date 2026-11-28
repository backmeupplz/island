import "package:island/app/theme.dart";
import "package:material_ui/material_ui.dart";

class IslandRow extends StatelessWidget {
  const IslandRow({
    required this.name,
    required this.address,
    required this.state,
    this.codes = const {},
    super.key,
  });

  final String name;
  final String address;
  final List<String> state;
  final Set<String> codes;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final muted = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: colors.onSurfaceVariant,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(name, style: const TextStyle(fontSize: 16)),
                  SelectableText.rich(
                    TextSpan(
                      children: [
                        for (final (at, part) in state.indexed) ...[
                          if (at > 0) const TextSpan(text: " · "),
                          TextSpan(
                            text: part,
                            style: codes.contains(part) ? monospace : null,
                          ),
                        ],
                      ],
                    ),
                    style: muted,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: SelectableText(
                address,
                style: monospace.copyWith(
                  fontSize: 14,
                  color: colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
