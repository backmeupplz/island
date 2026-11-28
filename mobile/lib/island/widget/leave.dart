import "package:caffeine/caffeine.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/island/store/following.dart";
import "package:material_ui/material_ui.dart";

class LeaveButton extends StatelessWidget {
  const LeaveButton({super.key});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      style: TextButton.styleFrom(padding: EdgeInsets.zero),
      onPressed: () => askToLeave(context),
      child: const Text("Leave island"),
    ),
  );
}

Future<void> askToLeave(BuildContext context) async {
  final scope = Caffeine.of(context);
  final sure = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text("Leave your island?"),
      content: const Text(
        "This device forgets its keys. To come back it needs a new code "
        "and approval.",
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(false),
          child: const Text("Stay"),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(true),
          child: const Text("Leave"),
        ),
      ],
    ),
  );
  if (sure ?? false) {
    leaveAsked(scope);
  }
}
