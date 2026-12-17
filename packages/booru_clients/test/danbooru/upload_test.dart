// Dart imports:
import 'dart:convert';
import 'dart:typed_data';

// Package imports:
import 'package:booru_clients/danbooru.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

void main() {
  group('Danbooru uploads', () {
    test('sends the file as the first upload file and reads an existing '
        'post of its media asset', () async {
      final server = _FakeServer(
        (_) => _json({
          'id': 5,
          'status': 'completed',
          'upload_media_assets': [
            {
              'id': 7,
              'status': 'active',
              'media_asset_id': 11,
              'media_asset': {
                'id': 11,
                'post': {'id': 99},
              },
            },
          ],
        }),
      );

      final upload = await server.client.createUploadFromFile(
        file: MultipartFile.fromBytes([1, 2, 3], filename: 'image.png'),
      );

      final form = server.requests.single.data as FormData;
      expect(form.files.single.key, 'upload[files][0]');
      expect(form.files.single.value.filename, 'image.png');
      expect(upload.uploadMediaAssets?.single.mediaAssetPostId, 99);
    });

    test('reports a duplicate when post creation redirects to an existing '
        'post', () async {
      final server = _FakeServer(
        (_) => ResponseBody.fromString(
          '',
          302,
          headers: {
            'location': ['http://localhost:3000/posts/1234'],
          },
        ),
      );

      expect(
        () => server.client.createPost(
          mediaAssetId: 11,
          uploadMediaAssetId: 7,
          rating: 's',
          source: 'https://example.com',
        ),
        throwsA(
          isA<DanbooruDuplicatePostException>().having(
            (e) => e.postId,
            'postId',
            1234,
          ),
        ),
      );
    });

    test('looks up posts by md5 including deleted ones', () async {
      final server = _FakeServer(
        (_) => _json([
          {'id': 1, 'md5': 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'},
          {'id': 2},
        ]),
      );

      final ids = await server.client.getPostIdsByMd5([
        'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
        'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
      ]);

      final query = server.requests.single.queryParameters;
      expect(
        query['tags'],
        'md5:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,'
        'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb status:any',
      );
      expect(query['only'], 'id,md5');
      expect(ids, {'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa': 1});
    });
  });
}

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

class _FakeServer implements HttpClientAdapter {
  _FakeServer(this.respond);

  final ResponseBody Function(RequestOptions options) respond;
  final requests = <RequestOptions>[];

  DanbooruClient get client => DanbooruClient(
    baseUrl: 'http://localhost:3000',
    login: 'user',
    apiKey: 'key',
    dio: Dio(BaseOptions(baseUrl: 'http://localhost:3000'))
      ..httpClientAdapter = this,
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    await requestStream?.drain<void>();
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}
