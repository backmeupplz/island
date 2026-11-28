import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/app/details.dart";
import "package:island/app/screen_body.dart";
import "package:island/members/model/recovery.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/recovery.dart";
import "package:island/members/widget/phrase_words.dart";
import "package:material_ui/material_ui.dart";

class RecoveryScreen extends StatelessWidget {
  const RecoveryScreen({super.key});

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (_, _) => recoveryClosed(Caffeine.of(context)),
    child: Scaffold(
      appBar: AppBar(title: const Text("Recovery phrase")),
      body: switch (context.state(recovery)) {
        RecoveryIdle() => const _Intro(),
        RecoveryShown(:final words) => _Words(words: words),
        RecoverySaving(:final words) => _Words(words: words, saving: true),
        RecoveryFailed(:final words, :final detail) => _Words(
          words: words,
          detail: detail,
        ),
        RecoveryDone(:final trusting, :final check) => _Done(
          trusting: trusting,
          check: check,
        ),
      },
    ),
  );
}

class _Muted extends StatelessWidget {
  const _Muted(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Theme.of(context).textTheme.bodyLarge
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    final saved = context.state(recoveryKey) != null;
    return ScreenBody(
      spacing: 20,
      children: [
        _Muted(
          saved
              ? "Your recovery phrase is set up. If you've lost it, make a new "
                    "one. The old words stop working once two devices agree."
              : "If you lose your devices, 24 words let you take your island "
                    "back. Set them up now and keep them somewhere safe.",
        ),
        const Spacer(),
        FilledButton(
          onPressed: () => recoveryStarted(Caffeine.of(context)),
          child: Text(saved ? "Make a new phrase" : "Set up"),
        ),
      ],
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({required this.words, this.saving = false, this.detail});

  final IList<String> words;
  final bool saving;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final scope = Caffeine.of(context);
    final warning = Theme.of(context).colorScheme.tertiary;
    return ScreenBody(
      spacing: 20,
      children: [
        const _Muted(
          "If you lose your devices, these 24 words let you take your island "
          "back. Save them in your password manager or write them down.",
        ),
        PhraseWords(words: words),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () {
              recoveryCopied(scope);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text("Copied. The clipboard clears in a minute."),
                ),
              );
            },
            icon: const Icon(Icons.copy_outlined, size: 18),
            label: const Text("Copy words"),
          ),
        ),
        Text(
          "Anyone with these words can change who's on your island. Never "
          "type them into a website or share them.",
          style: TextStyle(fontSize: 14, height: 1.5, color: warning),
        ),
        if (detail case final String shown) ...[
          Text(
            "They couldn't be saved. Try again.",
            style: TextStyle(fontSize: 14, color: warning),
          ),
          Details(shown),
        ],
        const Spacer(),
        FilledButton(
          onPressed: saving ? null : () => recoverySaved(scope),
          child: const Text("I've saved them"),
        ),
      ],
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.trusting, required this.check});

  final bool trusting;
  final String check;

  @override
  Widget build(BuildContext context) => ScreenBody(
    spacing: 12,
    children: [
      Text("Almost done", style: Theme.of(context).textTheme.headlineLarge),
      _Muted(
        trusting
            ? "Confirm it on another device that can approve. It works "
                  "once two agree. It shows there as $check."
            : "On a device that can approve, open Your devices and tap Trust "
                  "next to Recovery phrase if it shows $check.",
      ),
      const Spacer(),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text("Done"),
      ),
    ],
  );
}
