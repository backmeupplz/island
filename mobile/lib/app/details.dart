import "package:material_ui/material_ui.dart";

class Details extends StatefulWidget {
  const Details(this.text, {super.key});

  final String text;

  @override
  State<Details> createState() => _DetailsState();
}

class _DetailsState extends State<Details> {
  var _open = false;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextButton(
        style: TextButton.styleFrom(
          padding: EdgeInsets.zero,
          alignment: Alignment.centerLeft,
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        onPressed: () => setState(() => _open = !_open),
        child: const Text("Details"),
      ),
      if (_open)
        SelectableText(
          widget.text,
          style: TextStyle(
            fontFamily: "Menlo",
            fontFamilyFallback: const ["monospace", "Courier"],
            fontSize: 12,
            height: 1.6,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
    ],
  );
}
