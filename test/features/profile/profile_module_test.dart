import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pinjem_aja_mobile/core/services/api_exception.dart';
import 'package:pinjem_aja_mobile/core/services/token_store.dart';
import 'package:pinjem_aja_mobile/features/profile/models/profile.dart';
import 'package:pinjem_aja_mobile/features/profile/providers/profile_provider.dart';
import 'package:pinjem_aja_mobile/features/profile/services/auth_service.dart';
import 'package:pinjem_aja_mobile/features/profile/services/profile_cache.dart';
import 'package:pinjem_aja_mobile/features/profile/services/profile_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ---------- helper ----------

http.Response _json(Object body, int status) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

/// Hanya field yang juga ada di cache, supaya aman terhadap bentuk model.
Map<String, dynamic> _profileJson(
  int id, {
  String username = 'tester',
  String? avatarUrl,
}) =>
    {
      'user_id': id,
      'username': username,
      'avatar_url': avatarUrl,
      'rating': 4.5,
      'joined': '2026-12-05T07:15:32+07:00',
    };

http.Response _profileOk(Map<String, dynamic> profile) =>
    _json({'status': true, 'message': 'OK', 'profile': profile}, 200);

/// Menjalankan [body] dengan http.get/patch/post diarahkan ke MockClient.
Future<T> _with<T>(MockClientHandler handler, Future<T> Function() body) =>
    http.runWithClient(body, () => MockClient(handler));

TokenStore _store({String? token}) {
  SharedPreferences.setMockInitialValues(
      token == null ? {} : {'api_token': token});
  return TokenStore();
}

Matcher _apiError(int? status) => throwsA(
    isA<ApiException>().having((e) => e.statusCode, 'statusCode', status));

/// ProfileCache yang tidak menyentuh DefaultCacheManager (butuh plugin).
class _TestCache extends ProfileCache {
  @override
  Future<void> clearAll() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('profile_cache_v3');
  }
}

Future<void> _runProvider(
  MockClientHandler handler,
  Future<void> Function(ProfileProvider p, _TestCache cache) body,
) async {
  SharedPreferences.setMockInitialValues({'api_token': 'tok123'});
  final cache = _TestCache();
  final provider = ProfileProvider(ProfileService(TokenStore()), cache: cache);
  await http.runWithClient(
    () => body(provider, cache),
    () => MockClient(handler),
  );
  // beri kesempatan antrean cache selesai sebelum tes berikutnya
  await pumpEventQueue(times: 50);
}

Future<void> _seedCache(_TestCache cache, int id) =>
    cache.save(Profile.fromJson(_profileJson(id)));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // ---------- TokenStore ----------

  group('TokenStore', () {
    test('memuat token yang tersimpan', () async {
      final store = _store(token: 'tok123');
      await store.ensureLoaded();
      expect(store.hasToken, isTrue);
      expect(store.authHeaders, {'Authorization': 'Token tok123'});
    });

    test('save lalu clear mengosongkan header', () async {
      final store = _store();
      await store.save('abc');
      expect(store.authHeaders, {'Authorization': 'Token abc'});
      await store.clear();
      expect(store.hasToken, isFalse);
      expect(store.authHeaders, isEmpty);
    });
  });

  // ---------- ProfileService ----------

  group('ProfileService', () {
    test('getMe mengirim header Authorization ke path yang benar', () async {
      String? auth;
      String? path;
      final profile = await _with((r) async {
        auth = r.headers['Authorization'];
        path = r.url.path;
        return _profileOk(_profileJson(1));
      }, () => ProfileService(_store(token: 'tok123')).getMe());
      expect(auth, 'Token tok123');
      expect(path, '/api/profile/me/');
      expect(profile.userId, 1);
      expect(profile.username, 'tester');
    });

    test('getMe tanpa token tidak mengirim Authorization', () async {
      bool? hasAuth;
      await expectLater(
        _with((r) async {
          hasAuth = r.headers.containsKey('Authorization');
          return _json({'status': false}, 401);
        }, () => ProfileService(_store()).getMe()),
        _apiError(401),
      );
      expect(hasAuth, isFalse);
    });

    test('getPublic tidak mengirim Authorization walau ada token', () async {
      bool? hasAuth;
      await expectLater(
        _with((r) async {
          hasAuth = r.headers.containsKey('Authorization');
          return _json({'status': false}, 404);
        }, () => ProfileService(_store(token: 'tok123')).getPublic(7)),
        _apiError(404),
      );
      expect(hasAuth, isFalse);
    });

    for (final c in [
      [401, 401],
      [403, 401],
      [404, 404],
    ]) {
      test('status HTTP ${c[0]} dipetakan ke ApiException ${c[1]}', () async {
        await expectLater(
          _with((r) async => _json({'status': false}, c[0]),
              () => ProfileService(_store(token: 't')).getMe()),
          _apiError(c[1]),
        );
      });
    }

    test('respons sukses tanpa key profile menjadi 502', () async {
      await expectLater(
        _with((r) async => _json({'status': true}, 200),
            () => ProfileService(_store(token: 't')).getMe()),
        _apiError(502),
      );
    });

    test('respons HTML 502 dari server melempar ApiException 502', () async {
      await expectLater(
        _with((r) async => http.Response('<html>Bad Gateway</html>', 502),
            () => ProfileService(_store(token: 't')).getMe()),
        _apiError(502),
      );
    });

    test('error 400 mengisi fieldErrors', () async {
      try {
        await _with(
          (r) async => _json({
            'status': false,
            'message': 'Periksa data.',
            'errors': {
              'email': ['Email sudah dipakai.']
            },
          }, 400),
          () => ProfileService(_store(token: 't')).updateMe({'email': 'a@b.c'}),
        );
        fail('harus melempar ApiException');
      } on ApiException catch (e) {
        expect(e.statusCode, 400);
        expect(e.fieldErrors['email'], ['Email sudah dipakai.']);
      }
    });

    test('gagal koneksi melempar ApiException tanpa statusCode', () async {
      await expectLater(
        _with((r) async => throw http.ClientException('offline'),
            () => ProfileService(_store(token: 't')).getMe()),
        _apiError(null),
      );
    });

    test('updateMe mengirim PATCH JSON berisi field yang berubah', () async {
      String? method;
      String? type;
      Object? body;
      await expectLater(
        _with((r) async {
          method = r.method;
          type = r.headers['Content-Type'];
          body = jsonDecode(r.body);
          return _json({'status': false, 'message': 'x'}, 400);
        }, () => ProfileService(_store(token: 't')).updateMe({'bio': 'Halo'})),
        _apiError(400),
      );
      expect(method, 'PATCH');
      expect(type, startsWith('application/json'));
      expect(body, {'bio': 'Halo'});
    });

    test('deleteAccount mengirim password dan permanent, mengembalikan pesan',
        () async {
      Object? body;
      final msg = await _with((r) async {
        body = jsonDecode(r.body);
        return _json({'status': true, 'message': 'Akun dihapus.'}, 200);
      }, () => ProfileService(_store(token: 't')).deleteAccount(
            password: 'rahasia',
            permanent: true,
          ));
      expect(msg, 'Akun dihapus.');
      expect(body, {'password': 'rahasia', 'permanent': true});
    });

    test('deleteAccount dengan token mati melempar 401', () async {
      await expectLater(
        _with((r) async => _json({'status': false}, 401),
            () => ProfileService(_store(token: 't')).deleteAccount(
                  password: 'x',
                  permanent: false,
                )),
        _apiError(401),
      );
    });
  });

  // ---------- AuthService ----------

  group('AuthService', () {
    AuthService build(TokenStore s, MockClientHandler h) =>
        AuthService(s, client: MockClient(h));

    Map<String, dynamic> authBody({String? token = 'tok-baru'}) => {
          'status': true,
          'message': 'ok',
          'username': 'tester',
          'user': {'id': 1, 'username': 'tester', 'email': 't@x.com'},
          if (token != null) 'token': token,
        };

    test('login menyimpan token dan mengirim JSON', () async {
      final store = _store();
      Object? body;
      String? path;
      final res = await build(store, (r) async {
        body = jsonDecode(r.body);
        path = r.url.path;
        return _json(authBody(), 200);
      }).login('tester', 'rahasia');
      expect(res['username'], 'tester');
      expect(path, '/api/auth/login/');
      expect(body, {'username': 'tester', 'password': 'rahasia'});
      expect(store.authHeaders, {'Authorization': 'Token tok-baru'});
    });

    test('login gagal tidak menyimpan token dan membawa pesan server',
        () async {
      final store = _store();
      try {
        await build(
          store,
          (r) async => _json(
              {'status': false, 'message': 'Username atau password salah.'},
              401),
        ).login('a', 'b');
        fail('harus melempar ApiException');
      } on ApiException catch (e) {
        expect(e.message, 'Username atau password salah.');
      }
      expect(store.hasToken, isFalse);
    });

    test('login tanpa token di respons menjadi 502', () async {
      final store = _store();
      await expectLater(
        build(store, (r) async => _json(authBody(token: null), 200))
            .login('a', 'b'),
        _apiError(502),
      );
      expect(store.hasToken, isFalse);
    });

    test('register menyimpan token dan mengembalikan user', () async {
      final store = _store();
      final res = await build(store, (r) async => _json(authBody(), 201))
          .register(
        username: 'tester',
        email: 't@x.com',
        password1: 'Rahasia#123',
        password2: 'Rahasia#123',
      );
      expect(res['user']['username'], 'tester');
      expect(store.hasToken, isTrue);
    });

    test('register dengan error validasi mengisi fieldErrors', () async {
      final store = _store();
      try {
        await build(
          store,
          (r) async => _json({
            'status': false,
            'message': 'Periksa data.',
            'errors': {
              'username': ['Username sudah dipakai.']
            },
          }, 400),
        ).register(
          username: 'tester',
          email: 't@x.com',
          password1: 'Rahasia#123',
          password2: 'Rahasia#123',
        );
        fail('harus melempar ApiException');
      } on ApiException catch (e) {
        expect(e.fieldErrors['username'], ['Username sudah dipakai.']);
      }
      expect(store.hasToken, isFalse);
    });

    test('logout online mengirim token lalu menghapusnya', () async {
      final store = _store(token: 'tok123');
      String? auth;
      String? path;
      await build(store, (r) async {
        auth = r.headers['Authorization'];
        path = r.url.path;
        return _json({'status': true}, 200);
      }).logout();
      expect(auth, 'Token tok123');
      expect(path, '/api/auth/logout/');
      expect(store.hasToken, isFalse);
    });

    test('logout dengan 401 tetap menghapus token lokal', () async {
      final store = _store(token: 'tok123');
      await build(store, (r) async => _json({'status': false}, 401)).logout();
      expect(store.hasToken, isFalse);
    });

    test('logout saat server 500 mempertahankan token', () async {
      final store = _store(token: 'tok123');
      await expectLater(
        build(store, (r) async => _json({'status': false}, 500)).logout(),
        _apiError(500),
      );
      expect(store.hasToken, isTrue);
    });

    test('logout saat offline mempertahankan token', () async {
      final store = _store(token: 'tok123');
      await expectLater(
        build(store, (r) async => throw http.ClientException('offline'))
            .logout(),
        _apiError(null),
      );
      expect(store.hasToken, isTrue);
    });

    test('status tanpa token mengembalikan null tanpa request', () async {
      var calls = 0;
      final result = await build(_store(), (r) async {
        calls++;
        return _json({}, 200);
      }).status();
      expect(result, isNull);
      expect(calls, 0);
    });

    test('status 401 menghapus token', () async {
      final store = _store(token: 'tok123');
      final result =
          await build(store, (r) async => _json({'status': false}, 401))
              .status();
      expect(result, isNull);
      expect(store.hasToken, isFalse);
    });

    test('status dengan token valid mengembalikan user', () async {
      final result = await build(
        _store(token: 'tok123'),
        (r) async => _json({
          'is_authenticated': true,
          'user': {'id': 1, 'username': 'tester', 'email': 't@x.com'},
        }, 200),
      ).status();
      expect(result?['username'], 'tester');
    });

    test('status 500 melempar ApiException dan token tetap ada', () async {
      final store = _store(token: 'tok123');
      await expectLater(
        build(store, (r) async => _json({'status': false}, 500)).status(),
        _apiError(500),
      );
      expect(store.hasToken, isTrue);
    });

    test('status dengan body bukan JSON melempar 502', () async {
      await expectLater(
        build(_store(token: 'tok123'),
            (r) async => http.Response('<html>', 200)).status(),
        _apiError(502),
      );
    });
  });

  // ---------- ProfileProvider ----------

  group('ProfileProvider', () {
    test('load menampilkan data server dan menyimpannya ke cache', () async {
      await _runProvider(
        (r) async => _profileOk(_profileJson(1)),
        (p, cache) async {
          p.syncUser(1);
          await p.load();
          expect(p.profile?.userId, 1);
          expect(p.isStale, isFalse);
          expect(p.error, isNull);
          expect(p.lastSynced, isNotNull);
          await pumpEventQueue(times: 50);
          expect(await cache.read(1), isNotNull);
        },
      );
    });

    test('offline dengan cache menampilkan data tersimpan (stale)', () async {
      await _runProvider(
        (r) async => throw http.ClientException('offline'),
        (p, cache) async {
          await _seedCache(cache, 1);
          p.syncUser(1);
          await p.load();
          expect(p.profile?.userId, 1);
          expect(p.isStale, isTrue);
          expect(p.error, isNull);
          expect(p.refreshError, isNull);
          expect(p.isLoading, isFalse);
        },
      );
    });

    test('offline tanpa cache menampilkan error', () async {
      await _runProvider(
        (r) async => throw http.ClientException('offline'),
        (p, cache) async {
          p.syncUser(1);
          await p.load();
          expect(p.profile, isNull);
          expect(p.error, isNotNull);
          expect(p.sessionExpired, isFalse);
        },
      );
    });

    test('error server 5xx dengan cache mengisi refreshError', () async {
      await _runProvider(
        (r) async => _json(
            {'status': false, 'message': 'Server sedang bermasalah.'}, 500),
        (p, cache) async {
          await _seedCache(cache, 1);
          p.syncUser(1);
          await p.load();
          expect(p.profile?.userId, 1);
          expect(p.refreshError, 'Server sedang bermasalah.');
          expect(p.error, isNull);
        },
      );
    });

    test('401 menghapus profil, menandai sesi habis, dan membersihkan cache',
        () async {
      await _runProvider(
        (r) async => _json({'status': false}, 401),
        (p, cache) async {
          await _seedCache(cache, 1);
          p.syncUser(1);
          await p.load();
          expect(p.profile, isNull);
          expect(p.sessionExpired, isTrue);
          expect(p.isStale, isFalse);
          await pumpEventQueue(times: 50);
          expect(await cache.readAny(), isNull);
        },
      );
    });

    test('ganti akun mereset profil dan membersihkan cache akun lama',
        () async {
      await _runProvider(
        (r) async => _profileOk(_profileJson(1)),
        (p, cache) async {
          p.syncUser(1);
          await p.load();
          await pumpEventQueue(times: 50);
          expect(p.profile?.userId, 1);
          expect(await cache.read(1), isNotNull);

          p.syncUser(2);
          expect(p.profile, isNull);
          expect(p.isStale, isFalse);
          await pumpEventQueue(times: 50);
          expect(await cache.readAny(), isNull);
        },
      );
    });

    test('hasil request akun lama yang selesai belakangan dibuang', () async {
      final gate = Completer<void>();
      final reached = Completer<void>();
      await _runProvider(
        (r) async {
          if (!reached.isCompleted) reached.complete();
          await gate.future;
          return _profileOk(_profileJson(1));
        },
        (p, cache) async {
          p.syncUser(1);
          final loading = p.load();
          await reached.future;
          p.syncUser(2); // akun berganti saat request masih berjalan
          gate.complete();
          await loading;
          expect(p.profile, isNull);
          expect(p.isLoading, isFalse);
          expect(p.error, isNull);
        },
      );
    });

    test('data milik akun lain dari server tidak ditampilkan', () async {
      await _runProvider(
        (r) async => _profileOk(_profileJson(2, username: 'orang-lain')),
        (p, cache) async {
          p.syncUser(1);
          await p.load();
          expect(p.profile, isNull);
          expect(p.isLoading, isFalse);
        },
      );
    });

    test('update sukses mengganti profil dan mengirim PATCH JSON', () async {
      String? method;
      Object? body;
      await _runProvider(
        (r) async {
          method = r.method;
          body = jsonDecode(r.body);
          return _profileOk(_profileJson(1, username: 'baru'));
        },
        (p, cache) async {
          p.syncUser(1);
          final ok = await p.update({'bio': 'Halo'});
          expect(ok, isTrue);
          expect(p.profile?.username, 'baru');
          expect(p.isSaving, isFalse);
          expect(method, 'PATCH');
          expect(body, {'bio': 'Halo'});
        },
      );
    });

    test('update dengan error 400 mengisi fieldErrors', () async {
      await _runProvider(
        (r) async => _json({
          'status': false,
          'message': 'Periksa data.',
          'errors': {
            'email': ['Email sudah dipakai.']
          },
        }, 400),
        (p, cache) async {
          p.syncUser(1);
          final ok = await p.update({'email': 'a@b.c'});
          expect(ok, isFalse);
          expect(p.fieldErrors['email'], ['Email sudah dipakai.']);
          expect(p.error, 'Periksa data.');
          expect(p.sessionExpired, isFalse);
          expect(p.isSaving, isFalse);
        },
      );
    });

    test('update diblokir saat data stale (offline) tanpa memanggil server',
        () async {
      var patches = 0;
      await _runProvider(
        (r) async {
          if (r.method == 'PATCH') patches++;
          throw http.ClientException('offline');
        },
        (p, cache) async {
          await _seedCache(cache, 1);
          p.syncUser(1);
          await p.load();
          expect(p.isStale, isTrue);

          final ok = await p.update({'bio': 'x'});
          expect(ok, isFalse);
          expect(p.error,
              'Tidak bisa menyimpan saat offline. Muat ulang profil dulu.');
          expect(patches, 0);
        },
      );
    });

    test('deleteAvatar gagal mengembalikan avatar semula (rollback)',
        () async {
      const url = 'https://example.com/a.png';
      await _runProvider(
        (r) async {
          if (r.method == 'DELETE') {
            return _json(
                {'status': false, 'message': 'Gagal menghapus foto.'}, 500);
          }
          return _profileOk(_profileJson(1, avatarUrl: url));
        },
        (p, cache) async {
          p.syncUser(1);
          await p.load();
          expect(p.profile?.avatarUrl, url);

          final ok = await p.deleteAvatar();
          expect(ok, isFalse);
          expect(p.profile?.avatarUrl, url);
          expect(p.error, 'Gagal menghapus foto.');
        },
      );
    });

    test('deleteAvatar sukses menghapus avatar', () async {
      const url = 'https://example.com/a.png';
      await _runProvider(
        (r) async {
          if (r.method == 'DELETE') {
            return _profileOk(_profileJson(1));
          }
          return _profileOk(_profileJson(1, avatarUrl: url));
        },
        (p, cache) async {
          p.syncUser(1);
          await p.load();
          final ok = await p.deleteAvatar();
          expect(ok, isTrue);
          expect(p.profile?.avatarUrl, isNull);
        },
      );
    });

    test('deleteAccount sukses mengembalikan pesan dan mereset provider',
        () async {
      await _runProvider(
        (r) async {
          if (r.method == 'POST') {
            return _json({'status': true, 'message': 'Akun dihapus.'}, 200);
          }
          return _profileOk(_profileJson(1));
        },
        (p, cache) async {
          p.syncUser(1);
          await p.load();
          final msg =
              await p.deleteAccount(password: 'rahasia', permanent: true);
          expect(msg, 'Akun dihapus.');
          expect(p.profile, isNull);
          expect(p.isSaving, isFalse);
          await pumpEventQueue(times: 50);
          expect(await cache.readAny(), isNull);
        },
      );
    });

    test('deleteAccount gagal mengembalikan null dan mengisi error', () async {
      await _runProvider(
        (r) async =>
            _json({'status': false, 'message': 'Password salah.'}, 400),
        (p, cache) async {
          p.syncUser(1);
          final msg =
              await p.deleteAccount(password: 'salah', permanent: false);
          expect(msg, isNull);
          expect(p.error, 'Password salah.');
          expect(p.isSaving, isFalse);
        },
      );
    });

    test('deleteAccount dibatalkan karena akun berganti: null tanpa error',
        () async {
      final gate = Completer<void>();
      final reached = Completer<void>();
      await _runProvider(
        (r) async {
          if (!reached.isCompleted) reached.complete();
          await gate.future;
          return _json({'status': true, 'message': 'Akun dihapus.'}, 200);
        },
        (p, cache) async {
          p.syncUser(1);
          final deleting =
              p.deleteAccount(password: 'rahasia', permanent: false);
          await reached.future;
          p.syncUser(2);
          gate.complete();
          final msg = await deleting;
          expect(msg, isNull);
          expect(p.error, isNull);
        },
      );
    });
  });
}