import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' hide Path;

import '../../data/health_api.dart';
import '../design/app_colors.dart';
import '../design/app_typography.dart';

/// Filter first/last 200m for privacy when `hideEndpoints` is enabled.
List<RunGpsPoint> trimRouteEndpoints(
  List<RunGpsPoint> pts, {
  required bool hideEndpoints,
  int trimM = 200,
}) {
  if (!hideEndpoints || pts.length < 6) return pts;
  final total = pts.last.distM;
  if (total < trimM * 3) return pts;
  final out = [
    for (final p in pts)
      if (p.distM >= trimM && p.distM <= total - trimM) p,
  ];
  return out.length >= 4 ? out : pts;
}

/// Interactive GPS route map with animated `t_s`-interpolated Moving Run Replay,
/// Carto/OSM tiles (`userAgentPackageName: 'com.huaband.app'`), clean offline
/// vector canvas toggle, and 200m start/end privacy trim.
class ZenRouteMapReplay extends StatefulWidget {
  final List<RunGpsPoint> trackPoints;
  final double height;

  const ZenRouteMapReplay({
    super.key,
    required this.trackPoints,
    this.height = 220,
  });

  @override
  State<ZenRouteMapReplay> createState() => _ZenRouteMapReplayState();
}

class _ZenRouteMapReplayState extends State<ZenRouteMapReplay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  bool _useMapTiles = true;
  bool _hideEndpoints = false;
  int _speedMult = 20; // 1x / 5x / 20x replay speed
  double _progress = 0.0; // 0..1 across elapsed t_s

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: const Duration(seconds: 15))
      ..addListener(() {
        setState(() => _progress = _anim.value);
      });
  }

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  List<RunGpsPoint> get _pts =>
      trimRouteEndpoints(widget.trackPoints, hideEndpoints: _hideEndpoints);

  int get _totalSec {
    final pts = _pts;
    if (pts.length < 2) return 1;
    return math.max(1, pts.last.tSec - pts.first.tSec);
  }

  void _togglePlay() {
    if (_anim.isAnimating) {
      _anim.stop();
      setState(() {});
      return;
    }
    if (_progress >= 0.999) _progress = 0.0;
    final durMs = math.max(
      2500,
      ((_totalSec * 1000) / (_speedMult * 4)).round(),
    );
    _anim.duration = Duration(milliseconds: durMs);
    _anim.forward(from: _progress);
    setState(() {});
  }

  /// Linear interpolation strictly by elapsed `t_s` (not array index).
  ({
    double lat,
    double lon,
    int distM,
    double? gapSecPerKm,
    int? hrBpm,
    int elapsedSec,
  }) _sampleAt(List<RunGpsPoint> pts, double frac) {
    final t0 = pts.first.tSec;
    final tEnd = pts.last.tSec;
    final targetT = t0 + (tEnd - t0) * frac.clamp(0.0, 1.0);

    var hi = 1;
    while (hi < pts.length - 1 && pts[hi].tSec < targetT) {
      hi++;
    }
    final lo = hi - 1;
    final a = pts[lo];
    final b = pts[hi];
    final dt = math.max(1, b.tSec - a.tSec);
    final u = ((targetT - a.tSec) / dt).clamp(0.0, 1.0);
    return (
      lat: a.lat + (b.lat - a.lat) * u,
      lon: a.lon + (b.lon - a.lon) * u,
      distM: (a.distM + (b.distM - a.distM) * u).round(),
      gapSecPerKm: a.gapSecPerKm != null && b.gapSecPerKm != null
          ? a.gapSecPerKm! + (b.gapSecPerKm! - a.gapSecPerKm!) * u
          : (a.gapSecPerKm ?? b.gapSecPerKm),
      hrBpm: a.hrBpm != null && b.hrBpm != null
          ? (a.hrBpm! + (b.hrBpm! - a.hrBpm!) * u).round()
          : (a.hrBpm ?? b.hrBpm),
      elapsedSec: (targetT - t0).round(),
    );
  }

  String _fmtPace(double? secPerKm) {
    if (secPerKm == null || secPerKm <= 0 || secPerKm > 1200) return '—';
    final s = secPerKm.round();
    return "${s ~/ 60}'${(s % 60).toString().padLeft(2, '0')}\"";
  }

  String _fmtClock(int s) {
    final m = s ~/ 60;
    final r = s % 60;
    return '${m.toString().padLeft(2, '0')}:${r.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final pts = _pts;
    if (pts.length < 2) return const SizedBox.shrink();

    final cur = _sampleAt(pts, _progress);
    final latLngs = [for (final pt in pts) LatLng(pt.lat, pt.lon)];
    final bounds = LatLngBounds.fromPoints(latLngs);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Top controls
        Row(
          children: [
            _pill(
              label: _useMapTiles ? 'Map' : 'Canvas',
              icon: _useMapTiles ? Icons.map_outlined : Icons.route_rounded,
              active: true,
              onTap: () => setState(() => _useMapTiles = !_useMapTiles),
            ),
            const SizedBox(width: 6),
            _pill(
              label: _hideEndpoints ? '200m hidden' : 'Privacy 200m',
              icon: _hideEndpoints
                  ? Icons.visibility_off_outlined
                  : Icons.shield_outlined,
              active: _hideEndpoints,
              onTap: () => setState(() => _hideEndpoints = !_hideEndpoints),
            ),
            const Spacer(),
            Text(
              '${(cur.distM / 1000).toStringAsFixed(2)}km · '
              '${_fmtPace(cur.gapSecPerKm)} · '
              '${cur.hrBpm != null ? '${cur.hrBpm}bpm' : '—'}',
              style: AppType.numeric(p.textPrimary, size: 11, weight: 650),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Map or clean vector canvas
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: widget.height,
            width: double.infinity,
            child: _useMapTiles
                ? FlutterMap(
                    options: MapOptions(
                      initialCameraFit: CameraFit.bounds(
                        bounds: bounds,
                        padding: const EdgeInsets.all(24),
                      ),
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag,
                      ),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.huaband.app',
                        maxZoom: 19,
                        tileBuilder: p.isDark
                            ? (ctx, widget, tile) => ColorFiltered(
                                  // Inverted + ~35% desaturated dark OSM tint so street
                                  // blues/purples recede behind the route polyline.
                                  colorFilter: const ColorFilter.matrix([
                                    -0.61, -0.21, -0.02, 0, 224,
                                    -0.06, -0.77, -0.02, 0, 228,
                                    -0.06, -0.21, -0.58, 0, 234,
                                    0, 0, 0, 1, 0,
                                  ]),
                                  child: widget,
                                )
                            : null,
                      ),
                      // Full route polyline rendered once (no 60fps slice rebuild)
                      PolylineLayer(
                        polylines: [
                          Polyline(
                            points: latLngs,
                            strokeWidth: 4.0,
                            color: p.accent,
                          ),
                        ],
                      ),
                      // Only the single glowing runner dot moves at 60fps
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: latLngs.first,
                            width: 12,
                            height: 12,
                            child: Container(
                              decoration: BoxDecoration(
                                color: p.good,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 1.5),
                              ),
                            ),
                          ),
                          Marker(
                            point: LatLng(cur.lat, cur.lon),
                            width: 22,
                            height: 22,
                            child: Container(
                              decoration: BoxDecoration(
                                color: p.highlight,
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 2.5),
                                boxShadow: [
                                  BoxShadow(
                                    color: p.highlight.withValues(alpha: 0.7),
                                    blurRadius: 10,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : Container(
                    color: p.isDark
                        ? const Color(0xFF0E131E)
                        : const Color(0xFFF1F4FA),
                    padding: const EdgeInsets.all(16),
                    child: CustomPaint(
                      painter: RouteSilhouettePainter(
                        points: pts,
                        progressFrac: _progress,
                        lineColor: p.accent,
                        dotColor: p.highlight,
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 6),

        // Replay transport controls
        Row(
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: _togglePlay,
              icon: Icon(
                _anim.isAnimating
                    ? Icons.pause_circle_filled_rounded
                    : Icons.play_circle_filled_rounded,
                color: p.accent,
                size: 28,
              ),
            ),
            Expanded(
              child: Slider(
                value: _progress,
                onChanged: (v) {
                  if (_anim.isAnimating) _anim.stop();
                  setState(() => _progress = v);
                },
              ),
            ),
            Text(
              _fmtClock(cur.elapsedSec),
              style: AppType.numeric(p.textMuted, size: 11, weight: 600),
            ),
            const SizedBox(width: 6),
            _pill(
              label: '${_speedMult}x',
              icon: Icons.speed_rounded,
              active: false,
              onTap: () => setState(() {
                _speedMult = _speedMult == 1
                    ? 5
                    : _speedMult == 5
                        ? 20
                        : 1;
              }),
            ),
          ],
        ),
      ],
    );
  }

  Widget _pill({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    final p = context.palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          color: active
              ? p.accent.withValues(alpha: 0.18)
              : p.textMuted.withValues(alpha: 0.12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: active ? p.accent : p.textSecondary),
            const SizedBox(width: 4),
            Text(label,
                style: AppType.label(
                    active ? p.accent : p.textSecondary, size: 11)),
          ],
        ),
      ),
    );
  }
}

/// Pure vector GPS route silhouette painter (used by offline canvas + 3x social stickers).
class RouteSilhouettePainter extends CustomPainter {
  final List<RunGpsPoint> points;
  final double? progressFrac;
  final Color lineColor;
  final Color dotColor;
  final double strokeWidth;

  RouteSilhouettePainter({
    required this.points,
    this.progressFrac,
    required this.lineColor,
    required this.dotColor,
    this.strokeWidth = 3.2,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    var minLat = points.first.lat, maxLat = points.first.lat;
    var minLon = points.first.lon, maxLon = points.first.lon;
    for (final p in points) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lon < minLon) minLon = p.lon;
      if (p.lon > maxLon) maxLon = p.lon;
    }
    final latSpan = math.max(1e-5, maxLat - minLat);
    final lonSpan = math.max(1e-5, maxLon - minLon);
    // Preserve geographic aspect ratio centered inside box
    final cosLat = math.cos(((minLat + maxLat) / 2) * math.pi / 180);
    final geoW = lonSpan * cosLat;
    final geoH = latSpan;
    final scale = math.min((size.width - 16) / geoW, (size.height - 16) / geoH);
    final padX = (size.width - geoW * scale) / 2;
    final padY = (size.height - geoH * scale) / 2;

    Offset project(RunGpsPoint p) => Offset(
          padX + (p.lon - minLon) * cosLat * scale,
          size.height - padY - (p.lat - minLat) * scale,
        );

    final fullPath = Path();
    for (var i = 0; i < points.length; i++) {
      final pt = project(points[i]);
      if (i == 0) fullPath.moveTo(pt.dx, pt.dy);
      else fullPath.lineTo(pt.dx, pt.dy);
    }

    canvas.drawPath(
      fullPath,
      Paint()
        ..color = progressFrac != null
            ? lineColor.withValues(alpha: 0.35)
            : lineColor
        ..strokeWidth = strokeWidth
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    if (progressFrac != null) {
      final idx = ((points.length - 1) * progressFrac!.clamp(0.0, 1.0)).round();
      final sub = Path();
      for (var i = 0; i <= idx; i++) {
        final pt = project(points[i]);
        if (i == 0) sub.moveTo(pt.dx, pt.dy);
        else sub.lineTo(pt.dx, pt.dy);
      }
      canvas.drawPath(
        sub,
        Paint()
          ..color = lineColor
          ..strokeWidth = strokeWidth
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      final dot = project(points[idx]);
      canvas.drawCircle(dot, 6.5, Paint()..color = Colors.white);
      canvas.drawCircle(dot, 4.5, Paint()..color = dotColor);
    }
  }

  @override
  bool shouldRepaint(covariant RouteSilhouettePainter old) =>
      old.points != points || old.progressFrac != progressFrac;
}
