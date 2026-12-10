// Where the device is, behind one seam.
//
// The location plugin is touched only when a place-locked capsule actually needs
// a fix, never at startup, and every call is wrapped: no permission, no service
// or no plugin all come back as null, which reads as "not here" rather than as
// an error.
import 'package:geolocator/geolocator.dart';

/// One position fix.
class Fix {
  const Fix({required this.lat, required this.lon, required this.accuracyMeters});

  final double lat;
  final double lon;
  final double accuracyMeters;
}

/// Asks the platform where it is.
class LocationService {
  /// The last fix this process was given, if any.
  Fix? lastFix;

  /// One fix, or null when the device cannot or will not say where it is.
  Future<Fix?> current() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        return null;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 8)),
      );
      final fix = Fix(lat: position.latitude, lon: position.longitude, accuracyMeters: position.accuracy);
      lastFix = fix;
      return fix;
    } on Object {
      return null;
    }
  }
}
