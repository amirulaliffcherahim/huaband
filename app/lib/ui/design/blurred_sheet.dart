import 'dart:ui';

import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_typography.dart';

/// Frosted overlay sheets. Every popup in the app goes through here — no flat
/// semi-opaque grey panels anywhere.
Future<T?> showBlurredSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  bool showHandle = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 260),
    pageBuilder: (dialogContext, animation, secondary) {
      return _BlurredOverlay(
        animation: animation,
        alignment: Alignment.bottomCenter,
        child: _GlassPanel(
          title: title,
          showHandle: showHandle,
          builder: builder,
        ),
      );
    },
  );
}

Future<T?> showBlurredDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, animation, secondary) {
      return _BlurredOverlay(
        animation: animation,
        alignment: Alignment.center,
        child: _GlassPanel(
          title: title,
          showHandle: false,
          circular: true,
          builder: builder,
        ),
      );
    },
  );
}

class _BlurredOverlay extends StatelessWidget {
  final Animation<double> animation;
  final Alignment alignment;
  final Widget child;

  const _BlurredOverlay({
    required this.animation,
    required this.alignment,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    final isSheet = alignment == Alignment.bottomCenter;

    return Stack(
      children: [
        Positioned.fill(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: FadeTransition(
              opacity: animation,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => Navigator.of(context).maybePop(),
                child: ColoredBox(
                  color: p.isDark
                      ? const Color(0x66070A10)
                      : const Color(0x33222C42),
                ),
              ),
            ),
          ),
        ),
        Align(
          alignment: alignment,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: Offset(0, isSheet ? 0.06 : 0.02),
              end: Offset.zero,
            ).animate(curved),
            child: FadeTransition(opacity: animation, child: child),
          ),
        ),
      ],
    );
  }
}

class _GlassPanel extends StatelessWidget {
  final WidgetBuilder builder;
  final String? title;
  final bool showHandle;
  final bool circular;

  const _GlassPanel({
    required this.builder,
    this.title,
    this.showHandle = true,
    this.circular = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final media = MediaQuery.of(context);
    final bottomInset = media.viewInsets.bottom;
    final radius = BorderRadius.vertical(
      top: Radius.circular(circular ? 30 : 30),
      bottom: Radius.circular(circular ? 30 : 0),
    );

    return Padding(
      padding: EdgeInsets.only(
        left: circular ? 22 : 0,
        right: circular ? 22 : 0,
        bottom: circular ? 22 : 0,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: circular ? 420 : 620),
        child: RepaintBoundary(
          child: ClipRRect(
            borderRadius: radius,
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                decoration: BoxDecoration(
                  color: p.card.withValues(alpha: p.isDark ? 0.96 : 0.97),
                  borderRadius: radius,
                  border: Border.all(color: p.cardBorder),
                ),
                child: Padding(
                  padding: EdgeInsets.only(bottom: circular ? 0 : bottomInset),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showHandle)
                        Padding(
                          padding: const EdgeInsets.only(top: 10, bottom: 2),
                          child: Container(
                            width: 38,
                            height: 5,
                            decoration: BoxDecoration(
                              color: p.textMuted.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                        ),
                      if (title != null)
                        Padding(
                          padding:
                              EdgeInsets.fromLTRB(22, showHandle ? 8 : 20, 12, 0),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  title!,
                                  style: AppType.cardTitle(p.textPrimary)
                                      .copyWith(fontSize: 18),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: () =>
                                    Navigator.of(context).maybePop(),
                                icon: Icon(Icons.close_rounded,
                                    size: 20, color: p.textMuted),
                              ),
                            ],
                          ),
                        ),
                      if (circular)
                        Flexible(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(22, 20, 22, 6),
                            child: builder(context),
                          ),
                        )
                      else
                        Flexible(
                          child: SafeArea(
                            top: false,
                            child: SingleChildScrollView(
                              padding: EdgeInsets.fromLTRB(
                                20,
                                title == null ? (showHandle ? 14 : 20) : 8,
                                20,
                                22,
                              ),
                              child: builder(context),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Soft-filled rounded input for use inside overlays.
class ZenField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final String? hint;
  final TextInputType? keyboardType;
  final bool obscure;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  const ZenField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.keyboardType,
    this.obscure = false,
    this.onSubmitted,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscure,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
  }
}

/// Pill-shaped time row that opens the platform picker.
class ZenTimePill extends StatelessWidget {
  final String label;
  final TimeOfDay time;
  final ValueChanged<TimeOfDay> onPicked;

  const ZenTimePill({
    super.key,
    required this.label,
    required this.time,
    required this.onPicked,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.fill,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () async {
          final picked = await showTimePicker(context: context, initialTime: time);
          if (picked != null) onPicked(picked);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule_rounded, size: 17, color: p.accent),
              const SizedBox(width: 8),
              Text(
                time.format(context),
                style: AppType.numeric(p.textPrimary, size: 15, weight: 700),
              ),
              const SizedBox(width: 8),
              Text(label, style: AppType.caption(p.textMuted, size: 12)),
            ],
          ),
        ),
      ),
    );
  }
}
