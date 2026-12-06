import 'package:flutter/material.dart';
import 'package:huawei_protocol/huawei_protocol.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'design/app_colors.dart';
import 'design/app_typography.dart';

class QrScannerScreen extends StatefulWidget {
  const QrScannerScreen({super.key});

  @override
  State<QrScannerScreen> createState() => _QrScannerScreenState();
}

class _QrScannerScreenState extends State<QrScannerScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null) continue;
      final target = HuaweiQrParser.parse(raw);
      if (target != null && target.hasTarget) {
        _handled = true;
        Navigator.of(context).pop(target);
        return;
      } else {
        setState(() {
          _error = 'Not a Huawei Band QR: $raw';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(title: const Text('Scan band QR')),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 28,
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: p.cardBorder),
              ),
              child: Text(
                _error ??
                    'Point the camera at the QR code shown on your band. '
                        'This pairs without a Bluetooth scan.',
                style: AppType.body(
                  _error == null ? p.textSecondary : p.highlight,
                  size: 12.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
