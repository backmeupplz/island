import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/island/model/exit.dart";
import "package:island/island/model/status.dart";
import "package:island/island/store/following.dart";
import "package:material_ui/material_ui.dart";

/// Where this device's internet goes out: its own network, or one of the
/// exits home offers it.
class Internet extends StatelessWidget {
  const Internet({super.key});

  static const _own = "";

  @override
  Widget build(BuildContext context) {
    final status = context.state(following);
    if (status is! StatusRunning ||
        (status.exits.isEmpty && status.exit == null)) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final scope = Caffeine.of(context);
    final exit = status.exit;
    final chosen = exit?.offered.address ?? _own;
    final exits = [
      ...status.exits,
      if (exit != null && !status.exits.any((each) => each.address == chosen))
        exit.offered,
    ];
    final trouble = status.exitTrouble;
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text("Internet through", style: theme.textTheme.labelMedium),
          ),
          const Divider(),
          RadioGroup<String>(
            groupValue: chosen,
            onChanged: (address) {
              final offered = exits
                  .where((each) => each.address == address)
                  .firstOrNull;
              scope.fire(
                exitChosen,
                offered == null
                    ? null
                    : exit?.copyWith(offered: offered) ??
                          ChosenExit(offered: offered),
              );
            },
            child: Column(
              children: [
                const _Choice(
                  value: _own,
                  title: "The network this device is on",
                ),
                for (final each in exits)
                  _Choice(
                    value: each.address,
                    title: each.name.isEmpty ? each.address : each.name,
                    subtitle: each.address != chosen || trouble != null
                        ? null
                        : status.exitDirect
                        ? "Direct"
                        : "Via home",
                  ),
              ],
            ),
          ),
          if (trouble != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                "No internet: $trouble It comes back on its own, or choose "
                "the network this device is on.",
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.tertiary,
                ),
              ),
            ),
          if (exit != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text("Reach the local network"),
              subtitle: const Text(
                "Printers and other devices on the network this device is on",
              ),
              value: exit.lan,
              onChanged: (lan) =>
                  scope.fire(exitChosen, exit.copyWith(lan: lan)),
            ),
        ],
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({required this.value, required this.title, this.subtitle});

  final String value;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => RadioListTile<String>(
    contentPadding: EdgeInsets.zero,
    value: value,
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle!),
  );
}
