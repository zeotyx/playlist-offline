import 'dart:convert';

import 'package:http/http.dart' as http;

typedef SyncData = Map<String, dynamic>;
typedef CloudSnapshot = ({int revision, SyncData data});

class AccountSync {
  static const host = 'dfwgwmksqvxhpbdxzteg.supabase.co';
  static const _key = 'sb_publishable_eqInA-7PBmCVBZjLtmlkQw_Lg1nJ96R';
  final _http = http.Client();
  String? userId;
  String? email;
  SyncData userMetadata = {};
  String? _token;
  String? _refresh;
  DateTime? _expires;
  Future<void>? _refreshing;

  Future<void> _refreshSession() async {
    final response = await _request(
      'POST',
      '/auth/v1/token',
      query: {'grant_type': 'refresh_token'},
      data: {'refresh_token': _refresh},
    );
    _readSession(_decode(response) as SyncData);
  }

  Future<http.Response> _request(
    String method,
    String path, {
    Map<String, String>? query,
    SyncData? data,
    bool authenticated = false,
    bool upsert = false,
  }) async {
    if (authenticated && _token == null) throw StateError('Sign in again.');
    if (authenticated && !_expires!.isAfter(DateTime.now())) {
      await (_refreshing ??= _refreshSession().whenComplete(
        () => _refreshing = null,
      ));
    }
    final request = http.Request(method, Uri.https(host, path, query))
      ..headers.addAll({
        'apikey': _key,
        'Content-Type': 'application/json',
        if (authenticated) 'Authorization': 'Bearer $_token',
        if (path.startsWith('/rest/'))
          'Prefer': upsert
              ? 'resolution=merge-duplicates,return=representation'
              : 'return=representation',
      });
    if (data != null) request.body = jsonEncode(data);
    return _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 15));
  }

  dynamic _decode(http.Response response) {
    final body = response.body.isEmpty ? null : jsonDecode(response.body);
    if (response.statusCode >= 200 && response.statusCode < 300) return body;
    if (body is Map && response.statusCode < 500) {
      throw StateError(
        (body['msg'] ?? body['message'] ?? 'Request failed').toString(),
      );
    }
    throw StateError('The account service is temporarily unavailable.');
  }

  void _readSession(SyncData data) {
    final user = data['user'] as SyncData;
    userId = user['id'] as String;
    email = user['email'] as String?;
    userMetadata = Map<String, dynamic>.from(
      user['user_metadata'] as Map? ?? {},
    );
    _token = data['access_token'] as String;
    _refresh = data['refresh_token'] as String;
    _expires = DateTime.now().add(
      Duration(seconds: (data['expires_in'] as int) - 60),
    );
  }

  Future<bool> authenticate(
    String email,
    String password, {
    required bool create,
    String? displayName,
  }) async {
    final response = await _request(
      'POST',
      create ? '/auth/v1/signup' : '/auth/v1/token',
      query: create ? null : {'grant_type': 'password'},
      data: {
        'email': email,
        'password': password,
        if (create) 'data': {'display_name': displayName?.trim() ?? ''},
      },
    );
    final data = _decode(response) as SyncData;
    if (data['access_token'] == null && create) return false;
    _readSession(data);
    return true;
  }

  Future<SyncData?> readProfile() async {
    final response = await _request(
      'GET',
      '/rest/v1/account_profiles',
      query: {
        'user_id': 'eq.$userId',
        'select': 'display_name,bio,location,website,avatar,discoverable',
      },
      authenticated: true,
    );
    final rows = _decode(response) as List;
    return rows.isEmpty ? null : rows.single as SyncData;
  }

  Future<void> saveProfile(SyncData settings) async {
    _decode(
      await _request(
        'POST',
        '/rest/v1/account_profiles',
        data: {'user_id': userId, ...settings},
        authenticated: true,
        upsert: true,
      ),
    );
  }

  Future<List<SyncData>> friends(
    String action, {
    String? target,
    String? query,
  }) async {
    final response = await _request(
      'POST',
      '/rest/v1/rpc/manage_friends',
      data: {
        'action': action,
        if (target != null) 'target': target,
        if (query != null) 'query': query,
      },
      authenticated: true,
    );
    return (_decode(response) as List).cast<SyncData>();
  }

  Future<CloudSnapshot?> read() async {
    final response = await _request(
      'GET',
      '/rest/v1/account_sync',
      query: {'user_id': 'eq.$userId', 'select': 'revision,data'},
      authenticated: true,
    );
    final rows = _decode(response) as List;
    if (rows.isEmpty) return null;
    final row = rows.single as SyncData;
    return (revision: row['revision'] as int, data: row['data'] as SyncData);
  }

  Future<bool> write(CloudSnapshot? previous, SyncData data) async {
    final response = await _request(
      previous == null ? 'POST' : 'PATCH',
      '/rest/v1/account_sync',
      query: previous == null
          ? null
          : {'user_id': 'eq.$userId', 'revision': 'eq.${previous.revision}'},
      data: {
        if (previous == null) 'user_id': userId,
        'revision': (previous?.revision ?? 0) + 1,
        'data': data,
      },
      authenticated: true,
    );
    if (previous == null && response.statusCode == 409) return false;
    return (_decode(response) as List).isNotEmpty;
  }

  void close() {
    _http.close();
    userId = email = _token = _refresh = null;
    userMetadata = {};
  }
}

bool sameSyncValue(dynamic a, dynamic b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every(
          (key) => b.containsKey(key) && sameSyncValue(a[key], b[key]),
        );
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        Iterable<int>.generate(a.length)
            .every((index) => sameSyncValue(a[index], b[index]));
  }
  return a == b;
}

/// Keep remote changes to untouched fields and merge independent map entries.
/// A locally edited value wins a conflict in that same field.
SyncData mergeAccountData(SyncData base, SyncData local, SyncData remote) {
  final merged = <String, dynamic>{};
  for (final key in {...base.keys, ...local.keys, ...remote.keys}) {
    final before = base[key];
    final here = local[key];
    final there = remote[key];
    if (sameSyncValue(here, before)) {
      if (remote.containsKey(key)) merged[key] = there;
    } else if (here is Map<String, dynamic> && there is Map<String, dynamic>) {
      merged[key] = mergeAccountData(
        before is Map<String, dynamic> ? before : {},
        here,
        there,
      );
    } else if (local.containsKey(key)) {
      merged[key] = here;
    }
  }
  return merged;
}
