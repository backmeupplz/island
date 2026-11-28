import "dart:io";

import "package:island_tunnel/island_tunnel.dart";
import "package:material_ui/material_ui.dart";
import "package:mobile_scanner/mobile_scanner.dart";

class ScanScreen extends StatelessWidget {
  const ScanScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void found(String? value) {
      if (value != null && (ModalRoute.of(context)?.isCurrent ?? false)) {
        Navigator.of(context).pop(value);
      }
    }

    return Scaffold(
      appBar: AppBar(title: const Text("Scan code")),
      body: Platform.isLinux
          ? IslandScanner(onDetect: found)
          : MobileScanner(
              onDetect: (capture) => found(
                capture.barcodes
                    .map((barcode) => barcode.rawValue)
                    .nonNulls
                    .firstOrNull,
              ),
            ),
    );
  }
}
