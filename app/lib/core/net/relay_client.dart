// The HTTP/WebSocket client for the Nabd relay protocol.
//
// The contract lives in docs/PROTOCOL.md and is implemented by /server. The app
// can talk to any relay that speaks it: the URL is a setting, several relays can
// be configured, and nothing here assumes a particular host.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/io.dart';

import '../crypto/bytes.dart';
import '../crypto/keys.dart';

/// A relay-side failure with its protocol error code.
class RelayException implements Exception {
  RelayException(this.statusCode, this.code, this.message);

  final int statusCode;
  final String code;
  final String message;

  bool get isAuthFailure => statusCode == 401;
  bool get isRetryable => statusCode >= 500 || statusCode == 429;

  @override
  String toString() => 'RelayException($statusCode $code: $message)';
}

/// One envelope as the relay hands it over.
class RelayEnvelope {
  const RelayEnvelope({
    required this.id,
    required this.from,
    required this.ciphertext,
    required this.createdAt,
    required this.expiresAt,
  });

  final String id;
  final String from;
  final Uint8List ciphertext;
  final DateTime createdAt;
  final DateTime expiresAt;

  static RelayEnvelope fromJson(Map<String, dynamic> json) => RelayEnvelope(
        id: json['id'] as String,
        from: json['from'] as String,
        ciphertext: b64uDecode(json['ciphertext'] as String),
        createdAt: DateTime.fromMillisecondsSinceEpoch((json['created_at'] as num).toInt() * 1000),
        expiresAt: DateTime.fromMillisecondsSinceEpoch((json['expires_at'] as num).toInt() * 1000),
      );
}

/// What a relay says about its own limits. The app displays these instead of
/// hard-coding numbers, which is how the "no artificial limits" rule is kept.
class RelayLimits {
  const RelayLimits({
    required this.protocol,
    required this.version,
    required this.envelopeTtl,
    required this.blobTtl,
    required this.maxEnvelopeBytes,
    required this.maxBlobBytes,
    required this.maxEnvelopes,
    required this.ratePerMinute,
  });

  final int protocol;
  final String version;
  final Duration envelopeTtl;
  final Duration blobTtl;
  final int maxEnvelopeBytes;
  final int maxBlobBytes;
  final int maxEnvelopes;
  final int ratePerMinute;

  static RelayLimits fromJson(Map<String, dynamic> json) => RelayLimits(
        protocol: (json['protocol'] as num?)?.toInt() ?? 0,
        version: json['version'] as String? ?? '',
        envelopeTtl: Duration(seconds: (json['envelope_ttl_seconds'] as num?)?.toInt() ?? 0),
        blobTtl: Duration(seconds: (json['blob_ttl_seconds'] as num?)?.toInt() ?? 0),
        maxEnvelopeBytes: (json['max_envelope_bytes'] as num?)?.toInt() ?? 0,
        maxBlobBytes: (json['max_blob_bytes'] as num?)?.toInt() ?? 0,
        maxEnvelopes: (json['max_envelopes'] as num?)?.toInt() ?? 0,
        ratePerMinute: (json['rate_per_minute'] as num?)?.toInt() ?? 0,
      );
}

/// A content-free wake-up from the relay.
class RelayWake {
  const RelayWake({required this.pending});
  final int pending;
}

/// The relay protocol version this app speaks.
const int supportedRelayProtocol = 1;

/// Why a probe of a relay address did not succeed.
enum RelayProbeFailure {
  /// The relay answered and speaks this app's protocol.
  none,

  /// The address is not a web address at all.
  badAddress,

  /// The name in the address does not resolve.
  dns,

  /// Nothing answered within the probe's window.
  timeout,

  /// The secure connection could not be established.
  tls,

  /// Something answered, but not with a relay's health reply.
  http,

  /// A relay answered, but it speaks another protocol version.
  protocol,

  /// A relay answered and says it is not well.
  unhealthy,

  /// Any other network failure.
  network,
}

/// The outcome of probing one relay address.
class RelayProbe {
  const RelayProbe({
    required this.failure,
    this.host,
    this.httpStatus,
    this.protocol,
    this.version,
    this.dbOk,
    this.detail,
  });

  final RelayProbeFailure failure;
  final String? host;
  final int? httpStatus;
  final int? protocol;
  final String? version;
  final bool? dbOk;
  final String? detail;

  bool get ok => failure == RelayProbeFailure.none;
}

/// Talks to one relay.
/// The prefix the login signature covers. The relay accepts this, and the bare
/// nonce only for clients from before it was added.
const String loginSigningPrefix = 'nabd-auth-v1';

class RelayClient {
  RelayClient({
    required this.baseUrl,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 20),
  }) : _http = httpClient ?? http.Client();

  /// Base URL, for example `https://relay.example.org` or `http://192.168.1.9:8080`.
  final String baseUrl;
  final Duration timeout;
  final http.Client _http;

  String? _token;
  DateTime? _tokenExpires;
  String? _identity;
  SigningKeyPair? _keys;

  String? get identity => _identity;
  bool get isAuthenticated => _token != null && _tokenExpires != null && _tokenExpires!.isAfter(DateTime.now());

  Uri _uri(String path, [Map<String, String>? query]) {
    final trimmed = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final uri = Uri.parse('$trimmed$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: <String, String>{...uri.queryParameters, ...query});
  }

  Map<String, String> _headers({bool json = true}) => <String, String>{
        if (json) 'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  void _fail(http.Response response) {
    String code = 'http_${response.statusCode}';
    String message = response.body;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] is Map) {
        final err = decoded['error'] as Map;
        code = err['code'] as String? ?? code;
        message = err['message'] as String? ?? message;
      }
    } on FormatException {
      // Non-JSON error body: keep the status-based code.
    }
    throw RelayException(response.statusCode, code, message);
  }

  /// Runs the challenge/response login and stores the session token.
  Future<void> authenticate(SigningKeyPair keys) async {
    _keys = keys;
    _identity = b64u(keys.publicKey);
    final challengeResp = await _http
        .post(
          _uri('/v1/auth/challenge'),
          headers: _headers(),
          body: jsonEncode(<String, String>{'identity': _identity!}),
        )
        .timeout(timeout);
    if (challengeResp.statusCode != 200) _fail(challengeResp);
    final challenge = jsonDecode(challengeResp.body) as Map<String, dynamic>;
    final nonce = challenge['nonce'] as String;
    // Prefixed, so a login signature can never be mistaken for a prekey
    // signature: both are a signature by this key over 32 bytes, and without a
    // domain prefix a captured login could be replayed as somebody's prekey.
    final signature = await signBytes(keys, utf8.encode('$loginSigningPrefix\n$nonce'));
    final sessionResp = await _http
        .post(
          _uri('/v1/auth/session'),
          headers: _headers(),
          body: jsonEncode(<String, String>{
            'identity': _identity!,
            'nonce': nonce,
            'signature': b64u(signature),
          }),
        )
        .timeout(timeout);
    if (sessionResp.statusCode != 200) _fail(sessionResp);
    final session = jsonDecode(sessionResp.body) as Map<String, dynamic>;
    _token = session['token'] as String;
    _tokenExpires = DateTime.fromMillisecondsSinceEpoch((session['expires_at'] as num).toInt() * 1000);
  }

  /// Logs in again even if the token still looks valid here. The relay is the
  /// one that decides a session is over, so a 401 is the only trustworthy sign
  /// and this is how a caller acts on it.
  Future<void> renewSession() async {
    final keys = _keys;
    if (keys == null) throw StateError('RelayClient needs authenticate() before use');
    _token = null;
    _tokenExpires = null;
    await authenticate(keys);
  }

  /// Re-authenticates when the stored token is missing or expired.
  Future<void> ensureSession() async {
    if (isAuthenticated) return;
    final keys = _keys;
    if (keys == null) {
      throw StateError('RelayClient needs authenticate() before use');
    }
    await authenticate(keys);
  }

  /// Reads the relay's advertised limits.
  Future<RelayLimits> limits() async {
    final response = await _http.get(_uri('/v1/config')).timeout(timeout);
    if (response.statusCode != 200) _fail(response);
    return RelayLimits.fromJson(jsonDecode(response.body) as Map<String, dynamic>);
  }

  /// Probes this relay once and says plainly what happened, so the settings
  /// screen can tell a person in one tap whether the address they typed is a
  /// relay they can actually use. Nothing here throws.
  Future<RelayProbe> probe({Duration within = const Duration(seconds: 8)}) async {
    final parsed = Uri.tryParse(baseUrl);
    if (parsed == null || !parsed.hasScheme || parsed.host.isEmpty) {
      return RelayProbe(failure: RelayProbeFailure.badAddress, detail: baseUrl);
    }
    final host = parsed.host;
    try {
      final response = await _http.get(_uri('/v1/healthz')).timeout(within);
      if (response.statusCode != 200) {
        return RelayProbe(failure: RelayProbeFailure.http, host: host, httpStatus: response.statusCode);
      }
      final body = jsonDecode(response.body);
      if (body is! Map<String, dynamic>) {
        return RelayProbe(failure: RelayProbeFailure.unhealthy, host: host, detail: 'healthz is not a JSON object');
      }
      final protocol = (body['protocol'] as num?)?.toInt();
      final status = body['status'] as String?;
      final db = body['db'] as String?;
      final version = body['version'] as String?;
      if (protocol != null && protocol != supportedRelayProtocol) {
        return RelayProbe(
          failure: RelayProbeFailure.protocol,
          host: host,
          protocol: protocol,
          version: version,
        );
      }
      if (status != 'ok' || (db != null && db != 'ok')) {
        return RelayProbe(
          failure: RelayProbeFailure.unhealthy,
          host: host,
          protocol: protocol,
          version: version,
          dbOk: db == 'ok',
        );
      }
      return RelayProbe(
        failure: RelayProbeFailure.none,
        host: host,
        protocol: protocol,
        version: version,
        dbOk: db == 'ok',
      );
    } on TimeoutException {
      return RelayProbe(failure: RelayProbeFailure.timeout, host: host);
    } on SocketException catch (e) {
      final message = e.message.toLowerCase();
      final noSuchName = message.contains('failed host lookup') ||
          message.contains('nodename') ||
          message.contains('name or service not known');
      return RelayProbe(
        failure: noSuchName ? RelayProbeFailure.dns : RelayProbeFailure.network,
        host: host,
        detail: e.message,
      );
    } on HandshakeException catch (e) {
      return RelayProbe(failure: RelayProbeFailure.tls, host: host, detail: e.message);
    } on Object catch (e) {
      return RelayProbe(failure: RelayProbeFailure.network, host: host, detail: e.toString());
    }
  }

  /// Health probe used by the settings screen.
  Future<bool> healthy() async {
    try {
      final response = await _http.get(_uri('/v1/healthz')).timeout(timeout);
      return response.statusCode == 200;
    } on Object {
      return false;
    }
  }

  /// Publishes this persona's prekey bundle so others can start a session.
  Future<void> publishBundle(Map<String, dynamic> bundle) async {
    await ensureSession();
    final response = await _http
        .put(_uri('/v1/keys'), headers: _headers(), body: jsonEncode(bundle))
        .timeout(timeout);
    if (response.statusCode != 204) _fail(response);
  }

  /// Fetches someone's prekey bundle. Needs no session: it is public key material.
  Future<Map<String, dynamic>?> fetchBundle(String identity) async {
    final response = await _http.get(_uri('/v1/keys/$identity')).timeout(timeout);
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) _fail(response);
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  /// Stores one sealed envelope for a recipient.
  Future<void> sendEnvelope({
    required String to,
    required String id,
    required Uint8List ciphertext,
    Duration? ttl,
  }) async {
    await ensureSession();
    final response = await _http
        .post(
          _uri('/v1/envelopes'),
          headers: _headers(),
          body: jsonEncode(<String, dynamic>{
            'to': to,
            'id': id,
            'ciphertext': b64u(ciphertext),
            if (ttl != null) 'ttl_seconds': ttl.inSeconds,
          }),
        )
        .timeout(timeout);
    if (response.statusCode != 201) _fail(response);
  }

  /// Lists the envelopes waiting for this persona.
  Future<List<RelayEnvelope>> fetchEnvelopes({int limit = 100}) async {
    await ensureSession();
    final response = await _http
        .get(_uri('/v1/envelopes', <String, String>{'limit': '$limit'}), headers: _headers())
        .timeout(timeout);
    if (response.statusCode != 200) _fail(response);
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final list = decoded['envelopes'] as List<dynamic>? ?? <dynamic>[];
    return list.map((e) => RelayEnvelope.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Confirms delivery so the relay can delete the envelopes.
  Future<void> ackEnvelopes(List<String> ids) async {
    if (ids.isEmpty) return;
    await ensureSession();
    final response = await _http
        .post(_uri('/v1/envelopes/ack'), headers: _headers(), body: jsonEncode(<String, dynamic>{'ids': ids}))
        .timeout(timeout);
    if (response.statusCode != 200) _fail(response);
  }

  /// Uploads an encrypted blob (already sealed on the device).
  Future<String> uploadBlob(Uint8List data, {String? id}) async {
    await ensureSession();
    final response = await _http
        .post(
          _uri('/v1/blobs', id == null ? null : <String, String>{'id': id}),
          headers: <String, String>{
            'Authorization': 'Bearer $_token',
            'Content-Type': 'application/octet-stream',
          },
          body: data,
        )
        .timeout(const Duration(seconds: 120));
    if (response.statusCode != 201) _fail(response);
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    return decoded['id'] as String;
  }

  /// Downloads an encrypted blob by its id.
  Future<Uint8List> downloadBlob(String id) async {
    await ensureSession();
    final response = await _http
        .get(_uri('/v1/blobs/$id'), headers: <String, String>{'Authorization': 'Bearer $_token'})
        .timeout(const Duration(seconds: 120));
    if (response.statusCode != 200) _fail(response);
    return response.bodyBytes;
  }

  /// Opens the wake-up socket. The relay only ever says "something is waiting".
  Stream<RelayWake> wakeStream() {
    final trimmed = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final wsBase = trimmed.replaceFirst('http', 'ws');
    // The token travels in a header, not in the query string, because query
    // strings end up in logs and in every proxy in between.
    final uri = Uri.parse('$wsBase/v1/ws');
    final channel = IOWebSocketChannel.connect(
      uri,
      headers: <String, String>{'authorization': 'Bearer ${_token ?? ''}'},
    );
    return channel.stream.map((event) {
      if (event is String) {
        try {
          final decoded = jsonDecode(event) as Map<String, dynamic>;
          return RelayWake(pending: (decoded['pending'] as num?)?.toInt() ?? 0);
        } on FormatException {
          return const RelayWake(pending: 0);
        }
      }
      return const RelayWake(pending: 0);
    });
  }

  /// Revokes the current session on the relay.
  Future<void> logout() async {
    if (_token == null) return;
    try {
      await _http.delete(_uri('/v1/auth/session'), headers: _headers()).timeout(timeout);
    } on Object {
      // Best effort: a local logout must work offline too.
    }
    _token = null;
    _tokenExpires = null;
  }

  void close() => _http.close();
}

/// Converts a user-typed relay address into a base URL, adding a scheme when the
/// user typed a bare host. Everything stays on-device.
String normalizeRelayUrl(String input) {
  var value = input.trim();
  if (value.isEmpty) return value;
  if (!value.startsWith('http://') && !value.startsWith('https://')) {
    value = value.startsWith('localhost') || value.startsWith('127.0.0.1') || value.contains('192.168.')
        ? 'http://$value'
        : 'https://$value';
  }
  while (value.endsWith('/')) {
    value = value.substring(0, value.length - 1);
  }
  return value;
}

/// True when the URL is a loopback or private-network address, which is what a
/// self-hosted relay on a home network looks like. Used only for a UI hint.
bool isLocalRelay(String url) {
  final host = Uri.tryParse(url)?.host ?? '';
  if (host == 'localhost' || host == '127.0.0.1') return true;
  if (host.startsWith('192.168.') || host.startsWith('10.')) return true;
  return host.startsWith('172.') && host.length > 4;
}

/// Re-exported so callers do not need dart:io directly.
typedef RelaySocketException = SocketException;
