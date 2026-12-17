// Dart imports:
import 'dart:convert';
import 'dart:typed_data';

// Package imports:
import 'package:booru_clients/danbooru.dart' show DanbooruClient;
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:test/test.dart';

// Project imports:
import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/data/upload_media_fetcher.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/providers/post_upload_notifier.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/providers/server_presence_provider.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/providers/upload_target_providers.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/types/post_upload_status.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/types/upload_tag_string.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/rating/types.dart';
import 'package:boorusama/core/tags/categories/types.dart';
import 'package:boorusama/core/tags/tag/types.dart';

import '../../bulk_downloads/common.dart';
import '../../riverpod_test_utils.dart';

void main() {
  group('Upload tag string', () {
    final cases = [
      (
        description: 'prefixes artist, copyright, character and meta tags',
        tags: [
          _tag('foo', TagCategory.artist()),
          _tag('bar', TagCategory.copyright()),
          _tag('baz', TagCategory.character()),
          _tag('highres', TagCategory.meta()),
          _tag('1girl', TagCategory.general()),
        ],
        expected: 'artist:foo copyright:bar character:baz meta:highres 1girl',
      ),
      (
        description: 'replaces spaces in tag names with underscores',
        tags: [_tag(' hatsune  miku ', TagCategory.character())],
        expected: 'character:hatsune_miku',
      ),
      (
        description: 'leaves site-specific and unknown categories unprefixed',
        tags: [
          _tag('canine', const TagCategory(id: 105, name: 'species')),
          _tag('smile', TagCategory.unknown()),
        ],
        expected: 'canine smile',
      ),
      (
        description: 'drops duplicate tags',
        tags: [
          _tag('foo', TagCategory.artist()),
          _tag('Foo', TagCategory.general()),
        ],
        expected: 'artist:foo',
      ),
    ];

    for (final c in cases) {
      test(c.description, () {
        expect(buildDanbooruUploadTagString(c.tags), c.expected);
      });
    }
  });

  test('offers only other Danbooru profiles that have credentials', () {
    final local = _danbooruConfig('http://192.168.1.2:3000/');
    final configs = [
      local,
      _danbooruConfig('https://no-key.example/', login: ''),
      _danbooruConfig('https://danbooru.donmai.us'),
      BooruConfig.defaultConfig(
        booruType: BooruType.gelbooru,
        url: 'https://gelbooru.com/',
        customDownloadFileNameFormat: null,
      ).copyWith(login: 'user', apiKey: 'key'),
    ];

    final targets = selectDanbooruUploadTargets(
      configs,
      current: _danbooruConfig('https://danbooru.donmai.us/').auth,
    );

    expect(targets, [local]);
  });

  group('Uploading a post to a Danbooru server', () {
    test('creates a post from the uploaded file with the given tags, rating '
        'and source', () async {
      final server = _FakeDanbooru(
        (request) => switch (request) {
          ('POST', '/uploads.json') => _json(_upload(status: 'completed')),
          ('POST', '/posts.json') => _json({'id': 42}),
          _ => _json({}, status: 404),
        },
      );

      final status = await _runUpload(server);

      expect(status, const PostUploadSuccess(postId: 42));
      expect(server.formFor('/posts.json'), {
        'media_asset_id': 11,
        'upload_media_asset_id': 7,
        'post[rating]': 's',
        'post[tag_string]': 'artist:foo bar',
        'post[source]': 'https://example.com/1',
      });
    });

    test('waits for the server to finish processing the file', () async {
      var polls = 0;
      final server = _FakeDanbooru(
        (request) => switch (request) {
          ('POST', '/uploads.json') => _json(_upload(status: 'processing')),
          ('GET', '/uploads/5.json') => _json(
            _upload(status: ++polls < 2 ? 'processing' : 'completed'),
          ),
          ('POST', '/posts.json') => _json({'id': 42}),
          _ => _json({}, status: 404),
        },
      );

      final status = await _runUpload(server);

      expect(status, const PostUploadSuccess(postId: 42));
      expect(polls, 2);
    });

    test('reports the existing post instead of creating a duplicate', () async {
      final server = _FakeDanbooru(
        (request) => switch (request) {
          ('POST', '/uploads.json') => _json(
            _upload(status: 'completed', existingPostId: 99),
          ),
          _ => _json({'id': 1}),
        },
      );

      final status = await _runUpload(server);

      expect(status, const PostUploadDuplicate(postId: 99));
      expect(server.formFor('/posts.json'), isNull);
    });

    final failures = [
      (
        description: 'the API key is rejected',
        respond: (_Request request) => _json({
          'success': false,
          'message': 'Invalid API key',
        }, status: 401),
        message: 'Invalid API key',
      ),
      (
        description: 'the server rejects the file',
        respond: (_Request request) => _json(
          _upload(status: 'error', error: 'File is too large'),
        ),
        message: 'File is too large',
      ),
      (
        description: 'the server cannot process the file',
        respond: (_Request request) => _json(
          _upload(
            status: 'completed',
            assetStatus: 'failed',
            error: 'Unsupported file type',
          ),
        ),
        message: 'Unsupported file type',
      ),
      (
        description: 'the post fails validation',
        respond: (_Request request) => switch (request) {
          ('POST', '/uploads.json') => _json(_upload(status: 'completed')),
          _ => _json({
            'errors': {
              'rating': ["can't be blank"],
            },
          }, status: 422),
        },
        message: "rating can't be blank",
      ),
      (
        description: 'the server answers with a non-JSON error page',
        respond: (_Request request) =>
            ResponseBody.fromString('<html>Forbidden</html>', 403),
        message: 'Server responded with HTTP 403',
      ),
    ];

    for (final c in failures) {
      test('shows the reason when ${c.description}', () async {
        final status = await _runUpload(_FakeDanbooru(c.respond));

        expect(status, PostUploadFailure(message: c.message));
      });
    }

    test('remembers the uploaded file as on the server', () async {
      final server = _FakeDanbooru(
        (request) => switch (request) {
          ('POST', '/uploads.json') => _json(_upload(status: 'completed')),
          ('POST', '/posts.json') => _json({'id': 42}),
          _ => _json({}, status: 404),
        },
      );
      final container = _container(server);

      await _runUpload(server, container: container, md5: _md5a);

      expect(
        container.read(danbooruServerPresenceProvider(_localServer)),
        {_md5a: 42},
      );
    });
  });

  group('Checking whether the server already has a file', () {
    final hashes = [
      (
        description: 'lower-cases an uppercase md5',
        hash: 'ABCDEF0123456789ABCDEF0123456789',
        md5: 'abcdef0123456789abcdef0123456789',
      ),
      (description: 'ignores a sha256 hash', hash: 'a' * 64, md5: null),
      (description: 'ignores a missing hash', hash: '', md5: null),
    ];

    for (final c in hashes) {
      test(c.description, () {
        expect(normalizeUploadMd5(c.hash), c.md5);
      });
    }

    test('checks files requested together with one lookup and remembers '
        'the answer', () async {
      final server = _FakeDanbooru(
        (request) => switch (request) {
          ('GET', '/posts.json') => _json([
            {'id': 1, 'md5': _md5a},
          ]),
          _ => _json({}, status: 404),
        },
      );
      final container = _container(server);
      final presence = danbooruServerPresenceProvider(_localServer);

      container.read(presence.notifier)
        ..request(_md5a)
        ..request(_md5b);
      await _waitFor(() => container.read(presence).length == 2);
      container.read(presence.notifier).request(_md5a);
      await _waitFor(() => true);

      expect(container.read(presence), {_md5a: 1, _md5b: null});
      expect(server.count('GET', '/posts.json'), 1);
    });

    test('tries again when the server could not be reached', () async {
      var attempts = 0;
      final server = _FakeDanbooru(
        (request) => ++attempts == 1
            ? ResponseBody.fromString('', 503)
            : _json([
                {'id': 1, 'md5': _md5a},
              ]),
      );
      final container = _container(server);
      final presence = danbooruServerPresenceProvider(_localServer);

      container.read(presence.notifier).request(_md5a);
      await _waitFor(() => container.read(presence).isNotEmpty);

      expect(container.read(presence), {_md5a: 1});
      expect(attempts, 2);
    });
  });
}

const _md5a = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _md5b = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
final _localServer = _danbooruConfig('http://localhost:3000/').auth;

ProviderContainer _container(_FakeDanbooru server) => createContainer(
  overrides: [
    danbooruClientProvider.overrideWith((ref, config) => server.client),
    uploadMediaFetcherProvider.overrideWith(
      (ref, config) => const _FakeMediaFetcher(),
    ),
    danbooruUploadPollIntervalProvider.overrideWithValue(Duration.zero),
    danbooruPresenceTimingProvider.overrideWithValue(
      (batchDelay: Duration.zero, retryDelay: Duration.zero),
    ),
  ],
);

Future<void> _waitFor(bool Function() condition) async {
  for (var i = 0; i < 100 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  await Future<void>.delayed(const Duration(milliseconds: 5));
}

Tag _tag(String name, TagCategory category) =>
    Tag.noCount(name: name, category: category);

BooruConfig _danbooruConfig(String url, {String login = 'user'}) =>
    BooruConfig.defaultConfig(
      booruType: BooruType.danbooru,
      url: url,
      customDownloadFileNameFormat: null,
    ).copyWith(login: login, apiKey: 'key');

Future<PostUploadStatus> _runUpload(
  _FakeDanbooru server, {
  ProviderContainer? container,
  String md5 = '',
}) async {
  final scope = container ?? _container(server);
  scope.listen(danbooruPostUploadProvider, (_, _) {});

  await scope
      .read(danbooruPostUploadProvider.notifier)
      .upload(
        PostUploadRequest(
          post: DummyPost(id: 1, md5: md5),
          source: _danbooruConfig('https://danbooru.donmai.us/').auth,
          target: _localServer,
          tags: const ['artist:foo', 'bar'],
          rating: Rating.sensitive,
          sourceUrl: 'https://example.com/1',
        ),
      );

  return scope.read(danbooruPostUploadProvider);
}

Map<String, dynamic> _upload({
  required String status,
  String assetStatus = 'active',
  String? error,
  int? existingPostId,
}) => {
  'id': 5,
  'status': status,
  'error': ?error,
  'upload_media_assets': [
    {
      'id': 7,
      'status': status == 'processing' ? 'processing' : assetStatus,
      'media_asset_id': 11,
      'error': ?error,
      'media_asset': {
        'id': 11,
        if (existingPostId != null) 'post': {'id': existingPostId},
      },
    },
  ],
};

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

typedef _Request = (String method, String path);

class _FakeMediaFetcher implements UploadMediaFetcher {
  const _FakeMediaFetcher();

  @override
  Future<UploadMediaFile> fetch(
    Post post, {
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async => UploadMediaFile(
    bytes: Uint8List.fromList([1, 2, 3]),
    filename: 'image.png',
  );
}

class _FakeDanbooru implements HttpClientAdapter {
  _FakeDanbooru(this.respond);

  final ResponseBody Function(_Request request) respond;
  final _requests = <RequestOptions>[];

  DanbooruClient get client => DanbooruClient(
    baseUrl: 'http://localhost:3000',
    dio: Dio(BaseOptions(baseUrl: 'http://localhost:3000'))
      ..httpClientAdapter = this,
  );

  int count(String method, String path) =>
      _requests.where((r) => r.method == method && r.uri.path == path).length;

  Object? formFor(String path) =>
      _requests.where((r) => r.uri.path == path).firstOrNull?.data;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    _requests.add(options);
    await requestStream?.drain<void>();

    return respond((options.method, options.uri.path));
  }

  @override
  void close({bool force = false}) {}
}
