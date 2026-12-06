import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/band_controller.dart';
import 'design/app_colors.dart';
import 'design/app_typography.dart';

/// Raw diagnostics. Monospace is allowed here and nowhere else.
class LogScreen extends StatelessWidget {
  final BandController controller;

  const LogScreen({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Container(
            margin: const EdgeInsets.fromLTRB(16, 6, 16, 10),
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: p.fill,
              borderRadius: BorderRadius.circular(999),
            ),
            child: TabBar(
              labelColor: p.accent,
              unselectedLabelColor: p.textSecondary,
              labelStyle: AppType.label(p.accent, size: 12.5),
              unselectedLabelStyle: AppType.label(p.textSecondary, size: 12.5),
              indicator: BoxDecoration(
                color: p.card,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: p.cardBorder),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              tabs: const [
                Tab(height: 34, text: 'Samples'),
                Tab(height: 34, text: 'Hex log'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _SamplesTab(controller: controller),
                _HexLogTab(controller: controller),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SamplesTab extends StatelessWidget {
  final BandController controller;

  const _SamplesTab({required this.controller});

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final steps = controller.stepSamples;
    final sleep = controller.sleepFrames;
    if (steps.isEmpty && sleep.isEmpty) {
      return Center(
        child: Text(
          'No samples fetched yet. Sync from the Connection tab.',
          style: AppType.body(p.textMuted, size: 13),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        _label(context, 'Activity samples · ${steps.length}'),
        for (final s in steps.take(100))
          _row(
            context,
            title: '${_ts(s.timestampSec)}  ·  ${s.steps} steps  ·  '
                '${s.heartRate} bpm',
            detail: 'cal ${s.calories}  ·  dist ${s.distance}m  ·  '
                'SpO2 ${s.spo2 < 0 ? '—' : s.spo2}',
          ),
        const SizedBox(height: 16),
        _label(context, 'Sleep frames · ${sleep.length}'),
        for (final f in sleep.take(50))
          _row(
            context,
            title: 'Type ${f.type}',
            detail: 'raw ${f.timestampBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(' ')}',
          ),
      ],
    );
  }

  Widget _label(BuildContext context, String text) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Text(text, style: AppType.label(p.textSecondary, size: 12)),
    );
  }

  Widget _row(BuildContext context, {required String title, required String detail}) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppType.numeric(p.textPrimary, size: 12, weight: 600),
          ),
          const SizedBox(height: 2),
          Text(
            detail,
            style: AppType.caption(p.textMuted, size: 11).copyWith(
              fontFamily: 'monospace',
              fontFamilyFallback: const ['Nunito'],
            ),
          ),
        ],
      ),
    );
  }

  String _ts(int epochSec) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochSec * 1000).toLocal();
    return dt.toString().substring(0, 16);
  }
}

class _HexLogTab extends StatefulWidget {
  final BandController controller;

  const _HexLogTab({required this.controller});

  @override
  State<_HexLogTab> createState() => _HexLogTabState();
}

class _HexLogTabState extends State<_HexLogTab> {
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final entries = widget.controller.logger.entries.reversed.toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 10, 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton.icon(
                onPressed: () {
                  Clipboard.setData(
                    ClipboardData(text: widget.controller.logger.dumpAll()),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Hex log copied')),
                  );
                },
                icon: const Icon(Icons.copy_rounded, size: 15),
                label: const Text('Copy'),
              ),
              TextButton.icon(
                onPressed: () {
                  widget.controller.logger.clear();
                  setState(() {});
                },
                icon: const Icon(Icons.delete_outline_rounded, size: 16),
                label: const Text('Clear'),
              ),
            ],
          ),
        ),
        if (entries.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text('No frames logged yet.',
                style: AppType.body(p.textMuted, size: 13)),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            itemCount: entries.length,
            itemBuilder: (context, idx) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: SelectableText(
                entries[idx].formatLine(),
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontFamilyFallback: const ['Nunito'],
                  fontSize: 11,
                  height: 1.35,
                  color: p.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
