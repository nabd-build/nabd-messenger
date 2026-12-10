// Place-locked capsules: the distance arithmetic and the lock decision.
//
// The plugin is never touched here. `Fix` is a plain value, so the whole rule
// set (inside / outside / no fix / time still in the future) runs on a laptop.
import 'package:flutter_test/flutter_test.dart';
import 'package:nabd/core/l10n/strings.dart';
import 'package:nabd/core/platform/location.dart';
import 'package:nabd/core/safety/capsule_lock.dart';
import 'package:nabd/core/safety/place.dart';

void main() {
  // Tangier, the app's first user's city, and a point about 1.1 km north of it.
  const double tangierLat = 35.7595;
  const double tangierLon = -5.8340;

  group('distanceMeters', () {
    test('is zero for the same point', () {
      final d = distanceMeters(fromLat: tangierLat, fromLon: tangierLon, toLat: tangierLat, toLon: tangierLon);
      expect(d, 0);
    });

    test('matches a known long distance', () {
      // Paris (48.8566, 2.3522) to London (51.5074, -0.1278) is about 343.5 km.
      final d = distanceMeters(fromLat: 48.8566, fromLon: 2.3522, toLat: 51.5074, toLon: -0.1278);
      expect(d, closeTo(343500, 1500));
    });

    test('counts a small local step in metres', () {
      // 0.001 degrees of latitude is about 111 m anywhere.
      final d = distanceMeters(fromLat: tangierLat, fromLon: tangierLon, toLat: tangierLat + 0.001, toLon: tangierLon);
      expect(d, closeTo(111, 2));
    });

    test('is symmetric', () {
      final there = distanceMeters(fromLat: 35.0, fromLon: -5.0, toLat: 35.5, toLon: -5.4);
      final back = distanceMeters(fromLat: 35.5, fromLon: -5.4, toLat: 35.0, toLon: -5.0);
      expect(there, closeTo(back, 0.001));
    });
  });

  group('insidePlace', () {
    const place = Place(lat: tangierLat, lon: tangierLon, radiusMeters: 200, label: 'Cafe');

    test('is true at the centre', () {
      expect(insidePlace(place: place, lat: tangierLat, lon: tangierLon), isTrue);
    });

    test('is true just inside the radius', () {
      // About 100 m north.
      expect(insidePlace(place: place, lat: tangierLat + 0.0009, lon: tangierLon), isTrue);
    });

    test('is false just outside the radius', () {
      // About 300 m north.
      expect(insidePlace(place: place, lat: tangierLat + 0.0027, lon: tangierLon), isFalse);
    });
  });

  group('Place.fromCapsule', () {
    test('reads coordinates, radius and label', () {
      final place = Place.fromCapsule(<String, Object?>{
        'place_lat': 35.7595,
        'place_lon': -5.834,
        'place_radius': 350,
        'place_label': 'Home',
      });
      expect(place, isNotNull);
      expect(place!.lat, 35.7595);
      expect(place.lon, -5.834);
      expect(place.radiusMeters, 350);
      expect(place.label, 'Home');
    });

    test('is null when the capsule carries no place', () {
      expect(Place.fromCapsule(<String, Object?>{'mode': 'time'}), isNull);
      expect(Place.fromCapsule(<String, Object?>{'place_lat': 1.0}), isNull);
    });

    test('falls back to the default radius when none is stored', () {
      final place = Place.fromCapsule(<String, Object?>{'place_lat': 1.0, 'place_lon': 2.0});
      expect(place!.radiusMeters, Place.defaultRadiusMeters);
    });
  });

  group('capsuleLocked', () {
    final now = DateTime.fromMillisecondsSinceEpoch(1765000000000);
    final future = now.add(const Duration(hours: 2)).millisecondsSinceEpoch;
    final past = now.subtract(const Duration(minutes: 1)).millisecondsSinceEpoch;
    final here = <String, Object?>{
      'mode': 'place',
      'place_lat': tangierLat,
      'place_lon': tangierLon,
      'place_radius': 200,
      'place_label': 'Cafe',
    };
    const atPlace = Fix(lat: tangierLat, lon: tangierLon, accuracyMeters: 10);
    const farAway = Fix(lat: 35.8, lon: -5.834, accuracyMeters: 10);

    test('a place capsule opens inside the circle', () {
      expect(capsuleLocked(here, now: now, fix: atPlace), isFalse);
    });

    test('a place capsule stays shut outside the circle', () {
      expect(capsuleLocked(here, now: now, fix: farAway), isTrue);
    });

    test('a place capsule stays shut with no fix at all', () {
      expect(capsuleLocked(here, now: now), isTrue);
    });

    test('a both capsule needs the time and the place', () {
      final both = <String, Object?>{...here, 'mode': 'both', 'unlock_at': future};
      expect(capsuleLocked(both, now: now, fix: atPlace), isTrue, reason: 'time has not come');
      expect(capsuleLocked(<String, Object?>{...both, 'unlock_at': past}, now: now, fix: farAway), isTrue,
          reason: 'place is wrong');
      expect(capsuleLocked(<String, Object?>{...both, 'unlock_at': past}, now: now, fix: atPlace), isFalse);
    });

    test('a time capsule ignores the place entirely', () {
      final timeOnly = <String, Object?>{'mode': 'time', 'unlock_at': past, 'place_lat': tangierLat, 'place_lon': tangierLon};
      expect(capsuleLocked(timeOnly, now: now), isFalse);
    });

    test('an old row with no mode still behaves as a time capsule', () {
      expect(capsuleLocked(<String, Object?>{'unlock_at': future}, now: now), isTrue);
      expect(capsuleLocked(<String, Object?>{'unlock_at': past}, now: now), isFalse);
    });
  });

  group('capsuleLockLabel', () {
    const l10n = L10n('en');
    final now = DateTime.fromMillisecondsSinceEpoch(1765000000000);
    final future = now.add(const Duration(hours: 2)).millisecondsSinceEpoch;

    test('names the place for a place capsule', () {
      final label = capsuleLockLabel(<String, Object?>{
        'mode': 'place',
        'place_lat': tangierLat,
        'place_lon': tangierLon,
        'place_label': 'Cafe',
      }, l10n, now: now);
      expect(label, 'Locked · Cafe');
    });

    test('falls back to a plain word when the place has no name', () {
      final label = capsuleLockLabel(<String, Object?>{'mode': 'place', 'place_lat': 1.0, 'place_lon': 2.0}, l10n, now: now);
      expect(label, 'Locked');
    });

    test('counts down and names the place for a both capsule', () {
      final label = capsuleLockLabel(<String, Object?>{
        'mode': 'both',
        'unlock_at': future,
        'place_lat': tangierLat,
        'place_lon': tangierLon,
        'place_label': 'Cafe',
      }, l10n, now: now);
      expect(label, 'Unlocks in 2h 0m · Cafe');
    });
  });

  test('each capsule mode has its own icon', () {
    expect(capsuleModeIcon('time'), isNot(capsuleModeIcon('place')));
    expect(capsuleModeIcon('place'), isNot(capsuleModeIcon('both')));
  });
}
