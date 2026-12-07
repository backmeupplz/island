import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/ssh/model/termux.dart";
import "package:island/ssh/store/ssh_store.dart";
import "package:material_ui/material_ui.dart";

class SshNotice extends StatelessWidget {
  const SshNotice({super.key});

  @override
  Widget build(BuildContext context) => switch (context.state(sshAccess)) {
    final TermuxMissing missing => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        missing.line,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
    null => const SizedBox.shrink(),
  };
}
