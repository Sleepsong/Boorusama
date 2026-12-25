// Dart imports:
import 'dart:async';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:test/test.dart';

// Project imports:
import 'package:boorusama/core/blacklists/providers.dart';
import 'package:boorusama/core/boorus/booru/types.dart';
import 'package:boorusama/core/cache/providers.dart';
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/configs/manage/providers.dart';
import 'package:boorusama/core/posts/post/providers.dart';
import 'package:boorusama/core/posts/post/types.dart';
import 'package:boorusama/core/search/histories/types.dart';
import 'package:boorusama/core/search/new_posts/providers.dart';
import 'package:boorusama/core/search/new_posts/types.dart';
import 'package:boorusama/core/search/queries/types.dart';
import 'package:boorusama/core/search/selected_tags/types.dart';
import 'package:boorusama/core/tags/metatag/providers.dart';

import '../../riverpod_test_utils.dart';
import '../../support/fakes/memory_repositories.dart';
import '../../support/fakes/test_post.dart';

void main() {
  group('Search keys', () {
    final cases = [
      (
        description: 'ignore tag order, case and extra spaces',
        tags: ['Cat ', 'blue_hair'],
        key: 'blue_hair cat',
      ),
      (
        description: 'treat a raw multi-tag query like separate tags',
        tags: ['cat  blue_hair'],
        key: 'blue_hair cat',
      ),
      (
        description: 'skip searches sorted by something other than newest',
        tags: ['cat', 'order:score'],
        key: null,
      ),
      (
        description: 'skip Gelbooru-style sorting',
        tags: ['sort:score:desc'],
        key: null,
      ),
    ];

    for (final c in cases) {
      test(c.description, () {
        expect(newPostQueryKey(c.tags), c.key);
      });
    }
  });

  group('Counting new posts on a page', () {
    final cases = [
      (
        description: 'counts only posts newer than the last visit',
        ids: [12, 11, 10],
        label: '2',
      ),
      (
        description: 'shows there may be more when the whole page is new',
        ids: [13, 12],
        label: '2+',
      ),
      (
        description: 'finds nothing when the newest post was already seen',
        ids: [10, 9],
        label: '0',
      ),
    ];

    for (final c in cases) {
      test(c.description, () {
        expect(NewPostCount.fromPage(c.ids, lastSeen: 10).label, c.label);
      });
    }
  });

  group('Marking new posts in search results', () {
    test('the first visit records the newest post without marking any', () {
      final container = _container();

      _load(container, [10, 9]);

      expect(container.read(newPostsSessionProvider), isNull);
      expect(container.read(newPostLastSeenProvider(_catKey)), 10);
    });

    test('posts newer than the last visit stay marked until viewed, also '
        'after a refresh', () {
      final container = _container();
      _load(container, [10, 9]);

      _load(container, [12, 11, 10]);
      container.read(newPostsSessionProvider.notifier).markSeen(12);
      _load(container, [12, 11, 10]);

      final session = container.read(newPostsSessionProvider)!;
      expect([12, 11, 10].where(session.isNew), [11]);
      expect(container.read(newPostLastSeenProvider(_catKey)), 12);
    });

    test('viewing another search clears the marks', () {
      final container = _container();
      _load(container, [10]);
      _load(container, [11, 10]);

      _load(container, [20], tags: ['dog']);

      expect(container.read(newPostsSessionProvider), isNull);
    });
  });

  group('New post counts for history', () {
    test('counts posts newer than the last visit, leaving out blacklisted '
        'ones', () async {
      final container = _container(
        posts: [
          TestPost(id: 13, tags: const {'cat', 'dog'}),
          TestPost(id: 12, tags: const {'cat'}),
          TestPost(id: 10, tags: const {'cat'}),
        ],
        blacklist: {'dog'},
      );
      await container
          .read(newPostLastSeenProvider(_catKey).notifier)
          .record(10);

      final count = await container.read(
        newPostCountProvider((_config, _catHistory)).future,
      );

      expect(count, const NewPostCount(count: 1, capped: false));
    });

    test('shows nothing when the profile has it turned off', () async {
      final repository = _FakePostRepository([TestPost(id: 12)]);
      final container = _container(repository: repository);
      await container
          .read(newPostLastSeenProvider(_catKey).notifier)
          .record(10);

      final count = await container.read(
        newPostCountProvider((
          _config.copyWith(newPostIndicators: () => false),
          _catHistory,
        )).future,
      );

      expect(count, isNull);
      expect(repository.requests, 0);
    });
  });

  test('requests to one site run one at a time', () async {
    final gate = SerialRequestGate();
    final first = Completer<void>();
    final started = <int>[];

    unawaited(
      gate.run(() {
        started.add(1);
        return first.future;
      }),
    );
    final second = gate.run(() async => started.add(2));
    await Future<void>.delayed(Duration.zero);
    expect(started, [1]);

    first.complete();
    await second;
    expect(started, [1, 2]);
  });
}

final _config = BooruConfig.defaultConfig(
  booruType: BooruType.gelbooru,
  url: 'https://gelbooru.com/',
  customDownloadFileNameFormat: null,
);
final _catKey = newPostStorageKey(_config.auth, 'cat');
final _catHistory = SearchHistory.now(
  'cat',
  QueryType.simple,
  booruTypeName: '',
  siteUrl: '',
);
final _owner = Object();

void _load(
  ProviderContainer container,
  List<int> ids, {
  List<String> tags = const ['cat'],
}) => container
    .read(newPostsSessionProvider.notifier)
    .onResultsLoaded(
      owner: _owner,
      config: _config.auth,
      rawTags: tags,
      postIds: ids,
    );

ProviderContainer _container({
  List<Post> posts = const [],
  _FakePostRepository? repository,
  Set<String> blacklist = const {},
}) => createContainer(
  overrides: [
    miscDataStoreProvider.overrideWithValue(MemoryMiscDataStore()),
    currentReadOnlyBooruConfigProvider.overrideWithValue(_config),
    postRepoProvider.overrideWith(
      (ref, config) => repository ?? _FakePostRepository(posts),
    ),
    blacklistTagsProvider.overrideWith(
      (ref, config) => Future.value(blacklist),
    ),
    metatagExtractorProvider.overrideWith((ref, config) => null),
  ],
);

class _FakePostRepository implements PostRepository {
  _FakePostRepository(this.posts);

  final List<Post> posts;
  var requests = 0;

  @override
  PostsOrError<Post> getPosts(
    String tags,
    int page, {
    int? limit,
    PostFetchOptions? options,
  }) {
    requests++;
    return TaskEither.right(PostResult(posts: posts, total: null));
  }

  @override
  PostsOrError<Post> getPostsFromController(
    SearchTagSet controller,
    int page, {
    int? limit,
    PostFetchOptions? options,
  }) => getPosts(controller.rawTagsString, page, limit: limit);

  @override
  PostOrError<Post> getPost(PostId id, {PostFetchOptions? options}) =>
      TaskEither.right(null);

  @override
  TagQueryComposer get tagComposer => throw UnimplementedError();
}
