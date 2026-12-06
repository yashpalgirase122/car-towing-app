import 'dart:math' as math;
import 'package:flutter/material.dart';

import '../core/app_theme.dart';
import '../services/location_service.dart';

class OsmInteractiveMap extends StatefulWidget {
  const OsmInteractiveMap({
    super.key,
    this.pickupCoords,
    this.dropCoords,
    this.currentGpsCoords,
    this.driverCoords,
    this.routePolyline = const [],
    this.activePinMode = 'pickup',
    this.onTapLocation,
    this.height = 250,
  });

  final LatLngPoint? pickupCoords;
  final LatLngPoint? dropCoords;
  final LatLngPoint? currentGpsCoords;
  final LatLngPoint? driverCoords;
  final List<LatLngPoint> routePolyline;
  final String activePinMode; // 'pickup' | 'drop'
  final void Function(LatLngPoint coords)? onTapLocation;
  final double height;

  @override
  State<OsmInteractiveMap> createState() => _OsmInteractiveMapState();
}

class _OsmInteractiveMapState extends State<OsmInteractiveMap> {
  LatLngPoint _center = LocationService.defaultCenter;
  double _zoom = 11.0;

  @override
  void didUpdateWidget(covariant OsmInteractiveMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pickupCoords != null &&
        widget.pickupCoords != oldWidget.pickupCoords &&
        widget.dropCoords == null) {
      _center = widget.pickupCoords!;
    } else if (widget.pickupCoords != null &&
        widget.dropCoords != null &&
        (widget.pickupCoords != oldWidget.pickupCoords ||
            widget.dropCoords != oldWidget.dropCoords)) {
      _center = LatLngPoint(
        (widget.pickupCoords!.lat + widget.dropCoords!.lat) / 2,
        (widget.pickupCoords!.lng + widget.dropCoords!.lng) / 2,
      );
    }
  }

  static double _lngToTileX(double lng, double z) {
    return (lng + 180.0) / 360.0 * math.pow(2.0, z);
  }

  static double _latToTileY(double lat, double z) {
    final rad = lat.clamp(-85.0, 85.0) * math.pi / 180.0;
    final n = math.pow(2.0, z);
    return (1.0 - math.log(math.tan(rad) + 1.0 / math.cos(rad)) / math.pi) /
        2.0 *
        n;
  }

  static LatLngPoint _tileXYToLatLng(double tileX, double tileY, double z) {
    final n = math.pow(2.0, z);
    final lng = tileX / n * 360.0 - 180.0;
    final latRad =
        math.atan(0.5 * (math.exp(math.pi * (1.0 - 2.0 * tileY / n)) - math.exp(-math.pi * (1.0 - 2.0 * tileY / n))));
    return LatLngPoint(latRad * 180.0 / math.pi, lng);
  }

  Offset _latLngToOffset(LatLngPoint pt, Size size) {
    final zInt = _zoom;
    final cx = _lngToTileX(_center.lng, zInt);
    final cy = _latToTileY(_center.lat, zInt);
    final px = _lngToTileX(pt.lng, zInt);
    final py = _latToTileY(pt.lat, zInt);
    return Offset(
      size.width / 2 + (px - cx) * 256.0,
      size.height / 2 + (py - cy) * 256.0,
    );
  }

  LatLngPoint _offsetToLatLng(Offset pos, Size size) {
    final cx = _lngToTileX(_center.lng, _zoom);
    final cy = _latToTileY(_center.lat, _zoom);
    final tx = cx + (pos.dx - size.width / 2) / 256.0;
    final ty = cy + (pos.dy - size.height / 2) / 256.0;
    return _tileXYToLatLng(tx, ty, _zoom).normalized();
  }

  @override
  Widget build(BuildContext context) {
    final zTile = _zoom.round().clamp(9, 17);
    return Container(
      height: widget.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: const Color(0xFFE6EEF5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final centerTileX = _lngToTileX(_center.lng, zTile.toDouble());
          final centerTileY = _latToTileY(_center.lat, zTile.toDouble());
          final baseTileX = centerTileX.floor();
          final baseTileY = centerTileY.floor();
          final fracX = centerTileX - baseTileX;
          final fracY = centerTileY - baseTileY;
          final tileSpan = (256.0 * math.pow(2.0, _zoom - zTile));

          final tiles = <Widget>[];
          for (int dx = -2; dx <= 2; dx++) {
            for (int dy = -2; dy <= 2; dy++) {
              final tx = baseTileX + dx;
              final ty = baseTileY + dy;
              final maxT = 1 << zTile;
              if (ty < 0 || ty >= maxT) continue;
              final wrapTx = ((tx % maxT) + maxT) % maxT;
              final left = size.width / 2 + (dx - fracX) * tileSpan;
              final top = size.height / 2 + (dy - fracY) * tileSpan;
              if (left + tileSpan < 0 ||
                  left > size.width ||
                  top + tileSpan < 0 ||
                  top > size.height) {
                continue;
              }
              tiles.add(
                Positioned(
                  left: left,
                  top: top,
                  width: tileSpan + 0.5,
                  height: tileSpan + 0.5,
                  child: Image.network(
                    'https://tile.openstreetmap.org/$zTile/$wrapTx/$ty.png',
                    fit: BoxFit.fill,
                    headers: const {
                      'User-Agent': 'CAR-TOWING-APP-Mobile/1.0',
                    },
                    errorBuilder: (context, error, stackTrace) => Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF0F6),
                        border: Border.all(
                          color: const Color(0xFFD5E1EC),
                          width: 0.5,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }
          }

          return GestureDetector(
            onPanUpdate: (details) {
              setState(() {
                final nextCenter = _offsetToLatLng(
                  Offset(
                    size.width / 2 - details.delta.dx,
                    size.height / 2 - details.delta.dy,
                  ),
                  size,
                );
                _center = nextCenter;
              });
            },
            onTapUp: widget.onTapLocation == null
                ? null
                : (details) {
                    final tapped = _offsetToLatLng(details.localPosition, size);
                    widget.onTapLocation!(tapped);
                  },
            child: Stack(
              children: [
                ...tiles,
                CustomPaint(
                  size: size,
                  painter: _MapOverlayPainter(
                    toOffset: (p) => _latLngToOffset(p, size),
                    routePolyline: widget.routePolyline,
                    pickup: widget.pickupCoords,
                    drop: widget.dropCoords,
                    gps: widget.currentGpsCoords,
                    driver: widget.driverCoords,
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppColors.navy900.withValues(alpha: 0.88),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: const Text(
                      'Service Zone: Mumbai City & Navi Mumbai',
                      style: TextStyle(
                        color: AppColors.white,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Column(
                    children: [
                      _MapBtn(
                        icon: Icons.add,
                        onTap: () => setState(() {
                          _zoom = (_zoom + 1.0).clamp(10.0, 16.0);
                        }),
                      ),
                      const SizedBox(height: 6),
                      _MapBtn(
                        icon: Icons.remove,
                        onTap: () => setState(() {
                          _zoom = (_zoom - 1.0).clamp(10.0, 16.0);
                        }),
                      ),
                      const SizedBox(height: 6),
                      _MapBtn(
                        icon: Icons.center_focus_strong,
                        onTap: () => setState(() {
                          _center = widget.pickupCoords ?? LocationService.defaultCenter;
                          _zoom = 11.5;
                        }),
                      ),
                    ],
                  ),
                ),
                if (widget.onTapLocation != null)
                  Positioned(
                    bottom: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.white.withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        'Tap map to set ${widget.activePinMode == 'drop' ? 'Drop (D)' : 'Pickup (P)'} • OSM',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.navy900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _MapBtn extends StatelessWidget {
  const _MapBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.white.withValues(alpha: 0.94),
      borderRadius: BorderRadius.circular(8),
      elevation: 1,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(icon, size: 18, color: AppColors.navy900),
        ),
      ),
    );
  }
}

class _MapOverlayPainter extends CustomPainter {
  const _MapOverlayPainter({
    required this.toOffset,
    required this.routePolyline,
    this.pickup,
    this.drop,
    this.gps,
    this.driver,
  });

  final Offset Function(LatLngPoint) toOffset;
  final List<LatLngPoint> routePolyline;
  final LatLngPoint? pickup;
  final LatLngPoint? drop;
  final LatLngPoint? gps;
  final LatLngPoint? driver;

  void _drawZone(Canvas canvas, List<LatLngPoint> ring) {
    if (ring.isEmpty) return;
    final path = Path();
    final first = toOffset(ring.first);
    path.moveTo(first.dx, first.dy);
    for (int i = 1; i < ring.length; i++) {
      final p = toOffset(ring[i]);
      path.lineTo(p.dx, p.dy);
    }
    path.close();

    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF16A34A).withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF15803D).withValues(alpha: 0.72)
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke,
    );
  }

  void _drawPin(Canvas canvas, LatLngPoint pt, Color fill, String letter) {
    final pos = toOffset(pt);
    final circleCenter = Offset(pos.dx, pos.dy - 14);
    final tail = Path()
      ..moveTo(pos.dx - 7, pos.dy - 10)
      ..lineTo(pos.dx + 7, pos.dy - 10)
      ..lineTo(pos.dx, pos.dy)
      ..close();
    canvas.drawPath(tail, Paint()..color = fill);
    canvas.drawCircle(circleCenter, 12, Paint()..color = AppColors.white);
    canvas.drawCircle(circleCenter, 10, Paint()..color = fill);

    final tp = TextPainter(
      text: TextSpan(
        text: letter,
        style: const TextStyle(
          color: AppColors.white,
          fontSize: 11,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(circleCenter.dx - tp.width / 2, circleCenter.dy - tp.height / 2),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    _drawZone(canvas, LocationService.mumbaiPolygon);
    _drawZone(canvas, LocationService.naviMumbaiPolygon);

    if (routePolyline.length >= 2) {
      final routePath = Path();
      final p0 = toOffset(routePolyline.first);
      routePath.moveTo(p0.dx, p0.dy);
      for (int i = 1; i < routePolyline.length; i++) {
        final p = toOffset(routePolyline[i]);
        routePath.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(
        routePath,
        Paint()
          ..color = AppColors.navy900
          ..strokeWidth = 5.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
      canvas.drawPath(
        routePath,
        Paint()
          ..color = AppColors.orange500
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }

    if (gps != null) {
      final g = toOffset(gps!);
      canvas.drawCircle(
        g,
        14,
        Paint()..color = const Color(0xFF2563EB).withValues(alpha: 0.22),
      );
      canvas.drawCircle(g, 7, Paint()..color = AppColors.white);
      canvas.drawCircle(g, 5, Paint()..color = const Color(0xFF2563EB));
    }

    if (pickup != null) {
      _drawPin(canvas, pickup!, const Color(0xFF16A34A), 'P');
    }
    if (drop != null) {
      _drawPin(canvas, drop!, const Color(0xFFDC2626), 'D');
    }
    if (driver != null) {
      _drawPin(canvas, driver!, AppColors.orange500, 'T');
    }
  }

  @override
  bool shouldRepaint(covariant _MapOverlayPainter oldDelegate) => true;
}
