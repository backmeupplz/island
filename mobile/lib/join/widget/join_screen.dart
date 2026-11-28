import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/details.dart";
import "package:island/app/island_mark.dart";
import "package:island/app/screen_body.dart";
import "package:island/join/model/invitation.dart";
import "package:island/join/model/joining.dart";
import "package:island/join/store/fields.dart";
import "package:island/join/store/joining.dart";
import "package:island/join/widget/scan_screen.dart";
import "package:material_ui/material_ui.dart";

class JoinScreen extends StatelessWidget {
  const JoinScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Scaffold(
      body: ScreenBody(
        children: [
          SizedBox(
            height: 44,
            child: Row(
              children: [
                const IslandMark(),
                const SizedBox(width: 10),
                Text("island", style: text.titleMedium),
              ],
            ),
          ),
          const Spacer(),
          Text("Join your island", style: text.headlineLarge),
          const SizedBox(height: 10),
          Text(
            "On a device that's already in, tap Add a device. Then scan the "
            "code it shows.",
            style: text.bodyLarge?.copyWith(color: muted),
          ),
          const SizedBox(height: 28),
          const _Fields(),
          const Spacer(),
          const SizedBox(height: 24),
          const _Actions(),
        ],
      ),
    );
  }
}

class _Fields extends StatelessWidget {
  const _Fields();

  @override
  Widget build(BuildContext context) {
    final state = context.state(joining);
    final working = state is JoiningWorking;
    final label = Theme.of(context).textTheme.labelMedium;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Text("Name this device", style: label),
        TextField(
          controller: context.state(nameField, listen: false),
          enabled: !working,
        ),
        if (context.state(digitsShown)) ...[
          const SizedBox(height: 10),
          Text("The 4 digits under the code", style: label),
          TextField(
            controller: context.state(pinField, listen: false),
            enabled: !working,
            keyboardType: TextInputType.number,
            maxLength: 4,
            onSubmitted: (value) => _join(context, Invitation.typed(value)),
          ),
        ],
        switch (state) {
          JoiningWorking() => const Padding(
            padding: EdgeInsets.only(top: 12),
            child: LinearProgressIndicator(),
          ),
          JoiningFailed(:final problem, :final detail) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              Text(
                problem,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: Theme.of(context).colorScheme.tertiary),
              ),
              if (detail case final String shown) Details(shown),
            ],
          ),
          JoiningIdle() => const SizedBox.shrink(),
        },
      ],
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions();

  @override
  Widget build(BuildContext context) {
    final working = context.state(joining) is JoiningWorking;
    final digits = context.state(digitsShown);
    final pin = context.state(pinField, listen: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        FilledButton(
          onPressed: working
              ? null
              : digits
              ? () => _join(context, Invitation.typed(pin.text))
              : () async {
                  final scanned = await Navigator.of(context).push<String>(
                    MaterialPageRoute(builder: (_) => const ScanScreen()),
                  );
                  if (context.mounted && scanned != null) {
                    _join(context, Invitation.scanned(scanned));
                  }
                },
          child: Text(digits ? "Join" : "Scan code"),
        ),
        TextButton(
          onPressed: working ? null : () => digitsToggled(Caffeine.of(context)),
          child: Text(
            digits ? "Scan a code instead" : "Enter 4 digits instead",
          ),
        ),
      ],
    );
  }
}

void _join(BuildContext context, Invitation? invitation) {
  final name = context.state(nameField, listen: false).text.trim();
  if (invitation != null && name.isNotEmpty) {
    joinAsked(
      Caffeine.of(context),
      JoinForm(invitation: invitation, name: name),
    );
  }
}
