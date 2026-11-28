import "package:material_ui/material_ui.dart";

typedef DeviceAction = ({String label, void Function() run});

class DeviceRow extends StatelessWidget {
  const DeviceRow({
    required this.name,
    this.note,
    this.trust,
    this.actions = const [],
    this.onTap,
    super.key,
  });

  final String name;
  final String? note;
  final void Function()? trust;
  final List<DeviceAction> actions;
  final void Function()? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: const TextStyle(fontSize: 16)),
                      if (note case final String shown)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            shown,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (trust case final void Function() trusted)
                TextButton(onPressed: trusted, child: const Text("Trust")),
              if (onTap != null && trust == null && actions.isEmpty)
                Icon(Icons.chevron_right, color: colors.onSurfaceVariant),
              if (actions.isNotEmpty)
                PopupMenuButton<void Function()>(
                  tooltip: "More for $name",
                  icon: Icon(Icons.more_horiz, color: colors.onSurfaceVariant),
                  onSelected: (run) => run(),
                  itemBuilder: (_) => [
                    for (final action in actions)
                      PopupMenuItem(
                        value: action.run,
                        child: Text(action.label),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
