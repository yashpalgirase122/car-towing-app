import 'dart:convert';
import 'dart:io';

class LatLngPoint {
  const LatLngPoint(this.lat, this.lng);

  final double lat;
  final double lng;

  LatLngPoint normalized() => LatLngPoint(
        double.parse(lat.toStringAsFixed(6)),
        double.parse(lng.toStringAsFixed(6)),
      );

  bool get isValid =>
      lat.isFinite &&
      lng.isFinite &&
      lat >= -90 &&
      lat <= 90 &&
      lng >= -180 &&
      lng <= 180;
}

class ServiceAreaMatch {
  const ServiceAreaMatch({
    required this.allowed,
    this.zoneId,
    this.zoneLabel,
  });

  final bool allowed;
  final String? zoneId;
  final String? zoneLabel;
}

class GeocodeResult {
  const GeocodeResult({required this.coords, required this.label});

  final LatLngPoint coords;
  final String label;
}

class RouteSummary {
  const RouteSummary({
    required this.distanceMeters,
    required this.durationSeconds,
    required this.distanceText,
    required this.durationText,
    required this.combinedText,
    required this.polyline,
  });

  final int distanceMeters;
  final int durationSeconds;
  final String distanceText;
  final String durationText;
  final String combinedText;
  final List<LatLngPoint> polyline;
}

class LocationService {
  LocationService._();

  static final LocationService instance = LocationService._();
  final HttpClient _http = HttpClient();

  static const String serviceAreaError =
      'Sorry! CAR TOWING APP currently provides pickup services only in Mumbai City and Navi Mumbai.';

  static const LatLngPoint defaultCenter = LatLngPoint(19.065, 72.92);

  // Geographic boundaries ported directly from services/booking-map.js
  static const List<LatLngPoint> mumbaiPolygon = [
    LatLngPoint(19.22447, 72.77601),
    LatLngPoint(19.21527, 72.78164),
    LatLngPoint(19.2064, 72.7794),
    LatLngPoint(19.20308, 72.78591),
    LatLngPoint(19.20056, 72.78239),
    LatLngPoint(19.19366, 72.78235),
    LatLngPoint(19.19653, 72.79676),
    LatLngPoint(19.17219, 72.79406),
    LatLngPoint(19.16651, 72.78613),
    LatLngPoint(19.16797, 72.78177),
    LatLngPoint(19.16464, 72.78073),
    LatLngPoint(19.16124, 72.78382),
    LatLngPoint(19.15792, 72.78156),
    LatLngPoint(19.1491, 72.78899),
    LatLngPoint(19.12949, 72.78706),
    LatLngPoint(19.13088, 72.7946),
    LatLngPoint(19.13564, 72.79667),
    LatLngPoint(19.14094, 72.79411),
    LatLngPoint(19.13972, 72.79848),
    LatLngPoint(19.14545, 72.80426),
    LatLngPoint(19.14052, 72.802),
    LatLngPoint(19.12083, 72.81918),
    LatLngPoint(19.09648, 72.82624),
    LatLngPoint(19.08731, 72.82602),
    LatLngPoint(19.08391, 72.82385),
    LatLngPoint(19.08567, 72.82252),
    LatLngPoint(19.08117, 72.82363),
    LatLngPoint(19.08223, 72.82163),
    LatLngPoint(19.07928, 72.82353),
    LatLngPoint(19.07864, 72.81979),
    LatLngPoint(19.06481, 72.82284),
    LatLngPoint(19.0644, 72.81778),
    LatLngPoint(19.06357, 72.82229),
    LatLngPoint(19.05892, 72.8205),
    LatLngPoint(19.05497, 72.8239),
    LatLngPoint(19.04288, 72.81757),
    LatLngPoint(19.04039, 72.82253),
    LatLngPoint(19.04915, 72.83302),
    LatLngPoint(19.04843, 72.83813),
    LatLngPoint(19.0339, 72.83782),
    LatLngPoint(19.02251, 72.83134),
    LatLngPoint(19.018, 72.82052),
    LatLngPoint(19.0267, 72.8149),
    LatLngPoint(19.0165, 72.81782),
    LatLngPoint(19.00989, 72.81221),
    LatLngPoint(19.0008, 72.81023),
    LatLngPoint(18.99275, 72.81279),
    LatLngPoint(18.98807, 72.80958),
    LatLngPoint(18.98702, 72.81332),
    LatLngPoint(18.98221, 72.81265),
    LatLngPoint(18.98025, 72.8098),
    LatLngPoint(18.98307, 72.80862),
    LatLngPoint(18.98019, 72.80945),
    LatLngPoint(18.97733, 72.80421),
    LatLngPoint(18.95905, 72.79947),
    LatLngPoint(18.9489, 72.79168),
    LatLngPoint(18.93933, 72.79408),
    LatLngPoint(18.94724, 72.79797),
    LatLngPoint(18.95515, 72.80842),
    LatLngPoint(18.95048, 72.81767),
    LatLngPoint(18.94146, 72.82344),
    LatLngPoint(18.93296, 72.82313),
    LatLngPoint(18.92536, 72.81796),
    LatLngPoint(18.91958, 72.82551),
    LatLngPoint(18.9196, 72.82094),
    LatLngPoint(18.91631, 72.82197),
    LatLngPoint(18.91782, 72.8189),
    LatLngPoint(18.91982, 72.82072),
    LatLngPoint(18.91836, 72.81674),
    LatLngPoint(18.91314, 72.8155),
    LatLngPoint(18.91166, 72.81198),
    LatLngPoint(18.91469, 72.80855),
    LatLngPoint(18.92134, 72.81436),
    LatLngPoint(18.90817, 72.804),
    LatLngPoint(18.89216, 72.80811),
    LatLngPoint(18.90226, 72.81882),
    LatLngPoint(18.90751, 72.818),
    LatLngPoint(18.91081, 72.82233),
    LatLngPoint(18.90761, 72.82528),
    LatLngPoint(18.92313, 72.8342),
    LatLngPoint(18.92032, 72.83934),
    LatLngPoint(18.9253, 72.84445),
    LatLngPoint(18.92131, 72.84006),
    LatLngPoint(18.92604, 72.84055),
    LatLngPoint(18.92625, 72.83798),
    LatLngPoint(18.92767, 72.84038),
    LatLngPoint(18.92812, 72.83627),
    LatLngPoint(18.9333, 72.84096),
    LatLngPoint(18.92906, 72.8442),
    LatLngPoint(18.95407, 72.84687),
    LatLngPoint(18.95767, 72.8507),
    LatLngPoint(18.95797, 72.84797),
    LatLngPoint(18.96588, 72.85003),
    LatLngPoint(18.9665, 72.85362),
    LatLngPoint(18.97293, 72.84895),
    LatLngPoint(18.97234, 72.85364),
    LatLngPoint(18.97533, 72.85587),
    LatLngPoint(18.97997, 72.85028),
    LatLngPoint(18.97835, 72.85769),
    LatLngPoint(18.9816, 72.8612),
    LatLngPoint(18.99278, 72.85645),
    LatLngPoint(18.99532, 72.862),
    LatLngPoint(19.00211, 72.86109),
    LatLngPoint(19.00866, 72.88374),
    LatLngPoint(18.99927, 72.8857),
    LatLngPoint(19.00143, 72.89552),
    LatLngPoint(18.99921, 72.89159),
    LatLngPoint(18.99557, 72.89178),
    LatLngPoint(18.99771, 72.90285),
    LatLngPoint(18.99249, 72.90446),
    LatLngPoint(18.99804, 72.90487),
    LatLngPoint(18.99784, 72.91947),
    LatLngPoint(19.02795, 72.95874),
    LatLngPoint(19.04341, 72.96386),
    LatLngPoint(19.09645, 72.96102),
    LatLngPoint(19.12243, 72.97006),
    LatLngPoint(19.13114, 72.96635),
    LatLngPoint(19.13453, 72.96131),
    LatLngPoint(19.15266, 72.97566),
    LatLngPoint(19.17036, 72.98175),
    LatLngPoint(19.1742, 72.97425),
    LatLngPoint(19.17276, 72.96902),
    LatLngPoint(19.17791, 72.96803),
    LatLngPoint(19.17893, 72.9598),
    LatLngPoint(19.1887, 72.94977),
    LatLngPoint(19.18897, 72.93985),
    LatLngPoint(19.20186, 72.94116),
    LatLngPoint(19.21601, 72.92506),
    LatLngPoint(19.21617, 72.91721),
    LatLngPoint(19.20826, 72.91346),
    LatLngPoint(19.2076, 72.91017),
    LatLngPoint(19.21047, 72.90745),
    LatLngPoint(19.21687, 72.90824),
    LatLngPoint(19.23072, 72.91507),
    LatLngPoint(19.23967, 72.90553),
    LatLngPoint(19.24732, 72.9058),
    LatLngPoint(19.24981, 72.88854),
    LatLngPoint(19.26044, 72.87611),
    LatLngPoint(19.26114, 72.86885),
    LatLngPoint(19.26851, 72.86261),
    LatLngPoint(19.26948, 72.85005),
    LatLngPoint(19.26651, 72.83944),
    LatLngPoint(19.2619, 72.83644),
    LatLngPoint(19.25376, 72.83966),
    LatLngPoint(19.24497, 72.8272),
    LatLngPoint(19.24737, 72.81625),
    LatLngPoint(19.26227, 72.79972),
    LatLngPoint(19.26144, 72.78993),
    LatLngPoint(19.26485, 72.78372),
    LatLngPoint(19.2374, 72.77867),
    LatLngPoint(19.23083, 72.78059),
    LatLngPoint(19.22447, 72.77601),
  ];

  static const List<LatLngPoint> naviMumbaiPolygon = [
    LatLngPoint(19.06394, 72.97789),
    LatLngPoint(19.05947, 72.99159),
    LatLngPoint(19.0476, 72.99817),
    LatLngPoint(19.02859, 73.00385),
    LatLngPoint(19.01695, 73.00046),
    LatLngPoint(19.00083, 73.00265),
    LatLngPoint(18.99845, 73.01619),
    LatLngPoint(19.00205, 73.01989),
    LatLngPoint(19.00254, 73.03189),
    LatLngPoint(19.00848, 73.04399),
    LatLngPoint(19.01817, 73.0479),
    LatLngPoint(19.04353, 73.0493),
    LatLngPoint(19.0539, 73.04378),
    LatLngPoint(19.05891, 73.04631),
    LatLngPoint(19.06795, 73.04367),
    LatLngPoint(19.08678, 73.04616),
    LatLngPoint(19.08767, 73.0487),
    LatLngPoint(19.1015, 73.04753),
    LatLngPoint(19.10377, 73.04565),
    LatLngPoint(19.10117, 73.0414),
    LatLngPoint(19.10701, 73.03913),
    LatLngPoint(19.10705, 73.03638),
    LatLngPoint(19.13386, 73.03602),
    LatLngPoint(19.15293, 73.01634),
    LatLngPoint(19.17545, 73.01398),
    LatLngPoint(19.18436, 73.01027),
    LatLngPoint(19.18753, 73.00507),
    LatLngPoint(19.1868, 72.99939),
    LatLngPoint(19.18947, 72.99795),
    LatLngPoint(19.18273, 72.99513),
    LatLngPoint(19.17677, 72.98502),
    LatLngPoint(19.16351, 72.98199),
    LatLngPoint(19.10563, 72.97854),
    LatLngPoint(19.09702, 72.98342),
    LatLngPoint(19.07938, 72.98687),
    LatLngPoint(19.06394, 72.97789),
  ];

  static bool pointInPolygon(double lat, double lng, List<LatLngPoint> ring) {
    var inside = false;
    for (int i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final yi = ring[i].lat;
      final xi = ring[i].lng;
      final yj = ring[j].lat;
      final xj = ring[j].lng;
      final denom = (yj - yi) == 0 ? 1e-12 : (yj - yi);
      final intersect = ((yi > lat) != (yj > lat)) &&
          (lng < ((xj - xi) * (lat - yi)) / denom + xi);
      if (intersect) inside = !inside;
    }
    return inside;
  }

  static ServiceAreaMatch matchServiceArea(LatLngPoint? coords) {
    if (coords == null || !coords.isValid) {
      return const ServiceAreaMatch(allowed: false);
    }
    if (pointInPolygon(coords.lat, coords.lng, mumbaiPolygon)) {
      return const ServiceAreaMatch(
        allowed: true,
        zoneId: 'mumbai',
        zoneLabel: 'Mumbai City',
      );
    }
    if (pointInPolygon(coords.lat, coords.lng, naviMumbaiPolygon)) {
      return const ServiceAreaMatch(
        allowed: true,
        zoneId: 'navi-mumbai',
        zoneLabel: 'Navi Mumbai',
      );
    }
    return const ServiceAreaMatch(allowed: false);
  }

  static String stripCoordsSuffix(String text) {
    return text
        .trim()
        .replaceAll(RegExp(r'\s*\((-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)\)\s*$'), '')
        .trim();
  }

  static String formatLocationWithCoords(String address, LatLngPoint? coords) {
    final clean = stripCoordsSuffix(address);
    if (coords == null || !coords.isValid) return clean;
    final norm = coords.normalized();
    if (clean.isEmpty) {
      return '${norm.lat.toStringAsFixed(5)}, ${norm.lng.toStringAsFixed(5)}';
    }
    return '$clean (${norm.lat.toStringAsFixed(5)}, ${norm.lng.toStringAsFixed(5)})';
  }

  Future<dynamic> _getJson(Uri uri) async {
    final req = await _http.getUrl(uri);
    req.headers.set('Accept', 'application/json');
    req.headers.set('User-Agent', 'CAR-TOWING-APP-Mobile/1.0');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Location lookup service returned HTTP ${res.statusCode}.');
    }
    return jsonDecode(body);
  }

  String _formatNominatimDisplayName(Map<String, dynamic> result) {
    final addr = result['address'] is Map<String, dynamic>
        ? result['address'] as Map<String, dynamic>
        : <String, dynamic>{};
    final road = [addr['house_number'], addr['road']]
        .where((e) => e != null && e.toString().trim().isNotEmpty)
        .join(' ');
    final primary = result['name'] != null && result['name'] != addr['road']
        ? result['name'].toString()
        : null;
    final candidates = <String?>[
      primary,
      road.isNotEmpty
          ? road
          : (addr['pedestrian'] ?? addr['highway'])?.toString(),
      (addr['suburb'] ?? addr['neighbourhood'])?.toString(),
      (addr['city'] ?? addr['town'] ?? addr['village'] ?? addr['county'])
          ?.toString(),
      addr['state']?.toString(),
    ];
    final unique = <String>[];
    for (final c in candidates) {
      final t = (c ?? '').trim();
      if (t.isNotEmpty && !unique.contains(t)) {
        unique.add(t);
      }
    }
    if (unique.isNotEmpty) {
      return unique.take(3).join(', ');
    }
    final raw = (result['display_name'] ?? '')
        .toString()
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .take(3)
        .toList();
    return raw.join(', ');
  }

  Future<GeocodeResult> geocodeAddress(String query) async {
    final clean = stripCoordsSuffix(query);
    if (clean.length < 3) {
      throw Exception('Enter at least 3 characters to search for a location.');
    }
    final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
      'format': 'jsonv2',
      'limit': '1',
      'addressdetails': '1',
      'q': clean,
    });
    final data = await _getJson(uri);
    if (data is! List || data.isEmpty) {
      throw Exception(
        'Address not found. Add a landmark/city or tap the map to drop your pin.',
      );
    }
    final first = Map<String, dynamic>.from(data.first as Map);
    final lat = double.tryParse((first['lat'] ?? '').toString());
    final lng = double.tryParse((first['lon'] ?? '').toString());
    if (lat == null || lng == null) {
      throw Exception('Geocoder returned invalid coordinates.');
    }
    final coords = LatLngPoint(lat, lng).normalized();
    final label = _formatNominatimDisplayName(first);
    return GeocodeResult(
      coords: coords,
      label: label.isEmpty ? clean : label,
    );
  }

  Future<String?> reverseGeocodeCoords(LatLngPoint coords) async {
    final norm = coords.normalized();
    if (!norm.isValid) return null;
    final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
      'format': 'jsonv2',
      'lat': norm.lat.toString(),
      'lon': norm.lng.toString(),
    });
    try {
      final data = await _getJson(uri);
      if (data is Map<String, dynamic>) {
        final label = _formatNominatimDisplayName(data);
        return label.isEmpty ? null : label;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<RouteSummary> fetchOsrmRoute(LatLngPoint pickup, LatLngPoint drop) async {
    final p = pickup.normalized();
    final d = drop.normalized();
    final path =
        '/route/v1/driving/${p.lng},${p.lat};${d.lng},${d.lat}';
    final uri = Uri.https('router.project-osrm.org', path, {
      'overview': 'full',
      'geometries': 'geojson',
    });
    final data = await _getJson(uri);
    if (data is! Map<String, dynamic> || data['code'] != 'Ok') {
      throw Exception('No drivable route was found between these two locations.');
    }
    final routes = data['routes'] is List ? data['routes'] as List : const [];
    if (routes.isEmpty) {
      throw Exception('No drivable route returned.');
    }
    final route = Map<String, dynamic>.from(routes.first as Map);
    final distNum = (route['distance'] as num?)?.round() ?? 0;
    final durNum = (route['duration'] as num?)?.round() ?? 0;
    if (distNum <= 0) {
      throw Exception('Routing service returned incomplete distance metrics.');
    }
    final geom = route['geometry'] is Map<String, dynamic>
        ? route['geometry'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final rawCoords = geom['coordinates'] is List
        ? geom['coordinates'] as List
        : const [];
    final poly = <LatLngPoint>[];
    for (final pt in rawCoords) {
      if (pt is List && pt.length >= 2) {
        final lon = (pt[0] as num?)?.toDouble();
        final lat = (pt[1] as num?)?.toDouble();
        if (lon != null && lat != null) {
          poly.add(LatLngPoint(lat, lon));
        }
      }
    }
    if (poly.length < 2) {
      poly.addAll([p, d]);
    }
    final kmText = (distNum / 1000.0).toStringAsFixed(1);
    final mins = (durNum / 60).round().clamp(1, 9999);
    return RouteSummary(
      distanceMeters: distNum,
      durationSeconds: durNum,
      distanceText: '$kmText km',
      durationText: '~$mins min',
      combinedText: '$kmText km (~$mins min)',
      polyline: poly,
    );
  }
}
