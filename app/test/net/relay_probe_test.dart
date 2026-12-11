// The one-tap relay check: every way it can fail has its own answer, so the
// settings screen can say what happened instead of one grey "could not reach it".
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nabd/core/net/relay_client.dart';

RelayClient _client(MockClient mock, {String url = 'https://relay.example.org'}) =>
    RelayClient(baseUrl: url, httpClient: mock);

void main() {
  test('a healthy relay reports its protocol and version', () async {
    final probe = await _client(MockClient((request) async {
      expect(request.url.path, '/v1/healthz');
      return http.Response('{"status":"ok","db":"ok","version":"0.1.0","protocol":1}', 200);
    })).probe();
    expect(probe.ok, isTrue);
    expect(probe.failure, RelayProbeFailure.none);
    expect(probe.protocol, 1);
    expect(probe.version, '0.1.0');
    expect(probe.dbOk, isTrue);
  });

  test('a relay that speaks another protocol is refused with the version it speaks', () async {
    final probe = await _client(MockClient((request) async {
      return http.Response('{"status":"ok","db":"ok","version":"9.0.0","protocol":2}', 200);
    })).probe();
    expect(probe.ok, isFalse);
    expect(probe.failure, RelayProbeFailure.protocol);
    expect(probe.protocol, 2);
  });

  test('something that is not a relay is reported with its HTTP status', () async {
    final probe = await _client(MockClient((request) async {
      return http.Response('<html>nope</html>', 503);
    })).probe();
    expect(probe.failure, RelayProbeFailure.http);
    expect(probe.httpStatus, 503);
  });

  test('a relay that says it is unwell is not accepted', () async {
    final probe = await _client(MockClient((request) async {
      return http.Response('{"status":"ok","db":"down","version":"0.1.0","protocol":1}', 200);
    })).probe();
    expect(probe.failure, RelayProbeFailure.unhealthy);
  });

  test('a name that does not resolve is reported as dns, with the host', () async {
    final probe = await _client(MockClient((request) async {
      throw const SocketException("Failed host lookup: 'relay.example.org'");
    })).probe();
    expect(probe.failure, RelayProbeFailure.dns);
    expect(probe.host, 'relay.example.org');
  });

  test('an address with no server in it is refused before any request', () async {
    var called = false;
    final probe = await _client(
      MockClient((request) async {
        called = true;
        return http.Response('{"status":"ok","db":"ok","protocol":1}', 200);
      }),
      url: 'relay.example.org',
    ).probe();
    expect(probe.failure, RelayProbeFailure.badAddress);
    expect(called, isFalse);
  });
}
