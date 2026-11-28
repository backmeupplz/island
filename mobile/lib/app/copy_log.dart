import "package:flutter/services.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:island/follow/follower.dart";
import "package:material_ui/material_ui.dart";

class CopyLog extends StatelessWidget {
  const CopyLog({super.key});

  Future<void> _copy(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final text = await Caffeine.of(context).read(tunnel).readLog();
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          text.isEmpty ? "The log is empty" : "The log is on the clipboard",
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton(
      style: TextButton.styleFrom(
        padding: EdgeInsets.zero,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      ),
      onPressed: () => _copy(context),
      child: const Text("Copy log"),
    ),
  );
}
