import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/details.dart";
import "package:island/app/screen_body.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/members/model/recovery.dart";
import "package:island/members/store/recovering.dart";
import "package:material_ui/material_ui.dart";

class RecoverScreen extends StatelessWidget {
  const RecoverScreen({required this.proposal, super.key});

  final SignedRoster proposal;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text("Recovery phrase")),
    body: switch (context.state(recovering)) {
      RecoveringDone() => const _Done(),
      final state => _Entry(proposal: proposal, state: state),
    },
  );
}

class _Entry extends StatelessWidget {
  const _Entry({required this.proposal, required this.state});

  final SignedRoster proposal;
  final Recovering state;

  @override
  Widget build(BuildContext context) {
    final scope = Caffeine.of(context);
    final field = context.state(phraseField, listen: false);
    final working = state is RecoveringWorking;
    final text = Theme.of(context).textTheme;
    void confirm() =>
        phraseTyped(scope, (proposal: proposal, typed: field.text));
    return ScreenBody(
      spacing: 20,
      children: [
        Text(
          "Type your 24 words to confirm this change in place of a second "
          "device.",
          style: text.bodyLarge?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        TextField(
          controller: field,
          enabled: !working,
          minLines: 4,
          maxLines: 6,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.visiblePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => confirm(),
        ),
        if (state case RecoveringWrong(:final problem, :final detail))
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                problem,
                style: text.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.tertiary,
                ),
              ),
              if (detail case final String shown) Details(shown),
            ],
          ),
        const Spacer(),
        FilledButton(
          onPressed: working ? null : confirm,
          child: const Text("Confirm"),
        ),
      ],
    );
  }
}

class _Done extends StatelessWidget {
  const _Done();

  @override
  Widget build(BuildContext context) => ScreenBody(
    spacing: 12,
    children: [
      Text("Confirmed", style: Theme.of(context).textTheme.headlineLarge),
      Text(
        "The change takes effect as soon as home has it.",
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      const Spacer(),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text("Done"),
      ),
    ],
  );
}
