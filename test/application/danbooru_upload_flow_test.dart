// Dart imports:
import 'dart:convert';
import 'dart:typed_data';

// Package imports:
import 'package:booru_clients/danbooru.dart' show DanbooruClient;
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kurumi/kurumi.dart' show KurumiTooltip;
import 'package:material_ui/material_ui.dart' show TextField;

// Project imports:
import 'package:boorusama/boorus/danbooru/client_provider.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/data/upload_media_fetcher.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/providers/post_upload_notifier.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/providers/server_presence_provider.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/src/widgets/post_upload_sheet.dart';
import 'package:boorusama/boorus/danbooru/posts/uploads/widgets.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/posts/post/widgets.dart';

import 'support/fake_booru_backend.dart';
import 'support/headless_app_harness.dart';

void main() {
  testWidgets(
    'uploading from the viewer sends the post to the other Danbooru profile '
    'and closes the sheet',
    (tester) async {
      final server = _FakeDanbooruServer();
      final harness = await _mount(tester, server);

      await harness.driver.openPost(101);
      await harness.driver.tapAndSettle(find.byType(DanbooruPostUploadButton));
      await harness.pumpUntil(
        () => _fieldText(tester, 'Tags').isNotEmpty,
        description: 'tags to be filled from the post',
      );

      expect(_fieldText(tester, 'Source'), 'https://source.booru.test/101');

      await harness.driver.tapAndSettle(find.byTooltip('Upload'));
      await harness.pumpUntil(
        () => find.byType(DanbooruPostUploadSheet).evaluate().isEmpty,
        description: 'the upload sheet to close',
      );

      final post = server.createdPost!;
      expect(post['post[rating]'], 'g');
      expect(post['post[source]'], 'https://source.booru.test/101');
      expect(
        (post['post[tag_string]'] as String).split(' ').toSet(),
        {'cat', 'blue_hair'},
      );
    },
  );

  testWidgets(
    'uploading a file the server already has shows the existing post',
    (tester) async {
      final server = _FakeDanbooruServer(existingPostId: 99);
      final harness = await _mount(tester, server);

      await harness.driver.openPost(101);
      await harness.driver.tapAndSettle(find.byType(DanbooruPostUploadButton));
      await harness.driver.tapAndSettle(find.byTooltip('Upload'));
      await harness.pumpUntilFound(
        find.text('This file is already post #99 on the server'),
      );

      expect(find.byType(DanbooruPostUploadSheet), findsOneWidget);
      expect(server.createdPost, isNull);
    },
  );

  testWidgets('the grid menu opens the upload sheet for the pressed post', (
    tester,
  ) async {
    final harness = await _mount(tester, _FakeDanbooruServer());

    await harness.driver.openPostMenu(102);
    await harness.driver.choosePostMenuAction('Upload to Danbooru');
    await harness.pumpUntil(
      () => _fieldText(tester, 'Tags') == 'landscape',
      description: 'tags of the pressed post',
    );
  });

  testWidgets(
    'posts the server already has are marked in the grid and the viewer',
    (tester) async {
      final server = _FakeDanbooruServer(postsByMd5: {_md5: 77});
      final harness = await _mount(tester, server, md5s: {101: _md5});
      final badge = find.descendant(
        of: find.byType(DanbooruServerPresenceBadge),
        matching: find.byType(ImageOverlayIcon),
      );

      await harness.pumpUntilFound(badge);
      expect(badge, findsOneWidget);

      await harness.driver.openPost(101);
      await harness.pumpUntilFound(
        find.byWidgetPredicate(
          (widget) =>
              widget is KurumiTooltip &&
              widget.message == 'Already uploaded as post #77',
        ),
      );
      await harness.driver.tapAndSettle(find.byType(DanbooruPostUploadButton));

      expect(
        find.text('Already on the server as post #77'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'the upload button is hidden without another Danbooru profile that has '
    'credentials',
    (tester) async {
      final harness = await _mount(
        tester,
        _FakeDanbooruServer(),
        targetHasCredentials: false,
      );

      await harness.driver.openPost(101);

      expect(find.byType(DanbooruPostUploadButton), findsNothing);
    },
  );
}

const _md5 = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

Future<HeadlessAppHarness> _mount(
  WidgetTester tester,
  _FakeDanbooruServer server, {
  bool targetHasCredentials = true,
  Map<int, String> md5s = const {},
}) {
  final backend = FakeBooruBackend();
  for (final (index, post) in backend.posts.indexed) {
    if (md5s[post.id] case final md5?) {
      backend.posts[index] = TestPost(
        id: post.id,
        tags: post.tags,
        source: post.source,
        md5: md5,
      );
    }
  }
  final target = targetHasCredentials
      ? backend.configB.copyWith(login: 'user', apiKey: 'key')
      : backend.configB;

  return HeadlessAppHarness.mount(
    tester,
    booruBackend: backend,
    runtime: backend.createRuntime(configs: [backend.config, target]),
    additionalOverrides: [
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
}

String _fieldText(WidgetTester tester, String label) {
  final field = find.byWidgetPredicate(
    (widget) => widget is TextField && widget.decoration?.labelText == label,
  );

  return tester.widget<TextField>(field).controller?.text ?? '';
}

class _FakeMediaFetcher implements UploadMediaFetcher {
  const _FakeMediaFetcher();

  @override
  Future<UploadMediaFile> fetch(
    Post post, {
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async => UploadMediaFile(
    bytes: Uint8List.fromList([1, 2, 3]),
    filename: '${post.id}.png',
  );
}

class _FakeDanbooruServer implements HttpClientAdapter {
  _FakeDanbooruServer({this.existingPostId, this.postsByMd5 = const {}});

  final int? existingPostId;
  final Map<String, int> postsByMd5;
  Map<String, dynamic>? createdPost;

  DanbooruClient get client => DanbooruClient(
    baseUrl: FakeBooruBackend.siteUrlB,
    dio: Dio(BaseOptions(baseUrl: FakeBooruBackend.siteUrlB))
      ..httpClientAdapter = this,
  );

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await requestStream?.drain<void>();

    return switch ((options.method, options.uri.path)) {
      ('POST', '/uploads.json') => _json({
        'id': 5,
        'status': 'completed',
        'upload_media_assets': [
          {
            'id': 7,
            'status': 'active',
            'media_asset_id': 11,
            'media_asset': {
              'id': 11,
              if (existingPostId case final id?) 'post': {'id': id},
            },
          },
        ],
      }),
      ('GET', '/posts.json') => _json([
        for (final MapEntry(key: md5, value: id) in postsByMd5.entries)
          if ((options.queryParameters['tags'] as String).contains(md5))
            {'id': id, 'md5': md5},
      ]),
      ('POST', '/posts.json') => () {
        createdPost = Map<String, dynamic>.from(options.data as Map);
        return _json({'id': 42});
      }(),
      _ => _json({}, status: 404),
    };
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);
