// Place-locked capsules: the arithmetic that decides whether a capsule may open
// here, and nothing that touches the platform.
//
// A capsule carries a centre, a radius and a label. It opens when the device is
// inside that circle, or, in "both" mode, when the time has also passed. The
// distance is the haversine great-circle distance, which is accurate to about
// half a percent at the scales a capsule cares about (tens to thousands of
// metres); it is not a geodesic solve and does not need to be.
import 'dart:math' as math;

/// A point and a radius the capsule is tied to.
class Place {
  const Place({required this.lat, required this.lon, required this.radiusMeters, this.label = ''});

  final double lat;
  final double lon;
  final int radiusMeters;
  final String label;

  /// Reads a place out of a capsule row, or null when the row is not place-bound.
  static Place? fromCapsule(Map<String, Object?> capsule) {
    final lat = capsule['place_lat'];
    final lon = capsule['place_lon'];
    if (lat is! num || lon is! num) return null;
    final radius = capsule['place_radius'];
    return Place(
      lat: lat.toDouble(),
      lon: lon.toDouble(),
      radiusMeters: radius is int && radius > 0 ? radius : defaultRadiusMeters,
      label: capsule['place_label'] as String? ?? '',
    );
  }

  /// Used when a capsule names a place without a radius.
  static const int defaultRadiusMeters = 200;
}

/// Great-circle distance in metres between two points.
double distanceMeters({
  required double fromLat,
  required double fromLon,
  required double toLat,
  required double toLon,
}) {
  const earthRadius = 6371000.0;
  final dLat = _radians(toLat - fromLat);
  final dLon = _radians(toLon - fromLon);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(_radians(fromLat)) * math.cos(_radians(toLat)) * math.sin(dLon / 2) * math.sin(dLon / 2);
  return 2 * earthRadius * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// Whether a device at ([lat], [lon]) is inside [place].
bool insidePlace({
  required Place place,
  required double lat,
  required double lon,
}) {
  final d = distanceMeters(fromLat: lat, fromLon: lon, toLat: place.lat, toLon: place.lon);
  return d <= place.radiusMeters;
}

double _radians(double degrees) => degrees * math.pi / 180;
