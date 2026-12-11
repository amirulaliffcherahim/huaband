import 'package:flutter/material.dart';

import '../data/band_controller.dart';
import 'log_screen.dart';
import 'theme.dart';

/// Deliberately tucked away: raw samples and hex frames stay one tap deep.
class DiagnosticsScreen extends StatelessWidget {
  final BandController controller;

  const DiagnosticsScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        title: const Text('Diagnostics & logs'),
        systemOverlayStyle: AppTheme.overlayStyle(p),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: Column(
            children: [
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.radar_rounded, size: 18),
                    label: const Text('Dump workout protocol data'),
                    onPressed: () => controller.dumpWorkoutData(),
                  ),
                ),
              ),
              Expanded(child: LogScreen(controller: controller)),
            ],
          ),
        ),
      ),
    );
  }
}
