import "package:material_ui/material_ui.dart";
import "package:mobile_scanner/mobile_scanner.dart";

class ScanScreen extends StatelessWidget {
  const ScanScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text("Scan code")),
    body: MobileScanner(
      onDetect: (capture) {
        final value = capture.barcodes
            .map((barcode) => barcode.rawValue)
            .nonNulls
            .firstOrNull;
        if (value != null && (ModalRoute.of(context)?.isCurrent ?? false)) {
          Navigator.of(context).pop(value);
        }
      },
    ),
  );
}
