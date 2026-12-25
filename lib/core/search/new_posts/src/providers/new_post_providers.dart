// Dart imports:
import 'dart:math';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../blacklists/providers.dart';
import '../../../../cache/providers.dart';
import '../../../../configs/manage/providers.dart';
import '../../../../configs/config/types.dart';
import '../../../../posts/filter/types.dart';
import '../../../../posts/post/providers.dart';
import '../../../../tags/metatag/providers.dart';
import '../../../histories/types.dart';
import '../../../selected_tags/types.dart';
import '../types/new_post_tracking.dart';

const _countPageSize = 20;
const _countCacheDuration = Duration(minutes: 10);

final newPostIndicatorsEnabledProvider = Provider<bool>(
  (ref) => ref.watch(
    currentReadOnlyBooruConfigProvider.select(
      (config) => config.newPostIndicators ?? true,
    ),
  ),
);

String newPostStorageKey(BooruConfigAuth config, String queryKey) =>
    '${newPostSiteKey(config.url)}|$queryKey';

/// The newest post id seen for a search, keyed by [newPostStorageKey].
final newPostLastSeenProvider =
    NotifierProvider.family<NewPostLastSeenNotifier, int?, String>(
      NewPostLastSeenNotifier.new,
    );

class NewPostLastSeenNotifier extends FamilyNotifier<int?, String> {
  String get _storageKey => 'new_posts_last_seen:$arg';

  @override
  int? build(String arg) =>
      int.tryParse(ref.watch(miscDataStoreProvider).get(_storageKey) ?? '');

  Future<void> record(int newestPostId) async {
    if (state case final int current when current >= newestPostId) return;

    state = newestPostId;
    await ref.read(miscDataStoreProvider).put(_storageKey, '$newestPostId');
  }
}

final newPostsSessionProvider =
    NotifierProvider<NewPostsSessionNotifier, NewPostsSession?>(
      NewPostsSessionNotifier.new,
    );

class NewPostsSessionNotifier extends Notifier<NewPostsSession?> {
  @override
  NewPostsSession? build() => null;

  /// Called whenever a search page finishes loading its first page.
  void onResultsLoaded({
    required Object owner,
    required BooruConfigAuth config,
    required Iterable<String> rawTags,
    required Iterable<int> postIds,
  }) {
    final queryKey = newPostQueryKey(rawTags);

    if (!ref.read(newPostIndicatorsEnabledProvider) ||
        queryKey == null ||
        postIds.isEmpty) {
      end(owner);
      return;
    }

    final key = newPostStorageKey(config, queryKey);
    final lastSeen = ref.read(newPostLastSeenProvider(key));

    final current = state;
    // A refresh of the same search keeps what was new marked
    final sameSearch =
        current != null &&
        identical(current.owner, owner) &&
        current.key == key;
    if (!sameSearch) {
      state = lastSeen == null
          ? null
          : NewPostsSession(owner: owner, key: key, threshold: lastSeen);
    }

    ref.read(newPostLastSeenProvider(key).notifier).record(postIds.reduce(max));
  }

  void markSeen(int postId) {
    if (state case final session? when session.isNew(postId)) {
      state = session.markSeen(postId);
    }
  }

  void end(Object owner) {
    if (state case NewPostsSession(owner: final current)
        when identical(current, owner)) {
      state = null;
    }
  }
}

final newPostRequestGateProvider = Provider.family<SerialRequestGate, String>(
  (ref, site) => SerialRequestGate(),
);

typedef _CachedCount = ({DateTime fetchedAt, int lastSeen, NewPostCount count});

final _newPostCountCacheProvider = Provider<Map<String, _CachedCount>>(
  (ref) => {},
);

/// How many posts a history search got since it was last viewed, on the
/// current profile's site. Null when there is nothing to show.
final newPostCountProvider = FutureProvider.autoDispose
    .family<NewPostCount?, (BooruConfig, SearchHistory)>((ref, params) async {
      final (config, history) = params;
      if (!(config.newPostIndicators ?? true)) return null;

      final tagSet = SearchTagSet(
        metatagExtractor: ref.watch(metatagExtractorProvider(config.auth)),
      )..addTagFromSearchHistory(history);
      final queryKey = newPostQueryKey(tagSet.rawTags);
      if (queryKey == null) return null;

      final storageKey = newPostStorageKey(config.auth, queryKey);
      final lastSeen = ref.watch(newPostLastSeenProvider(storageKey));
      if (lastSeen == null) return null;

      final cache = ref.read(_newPostCountCacheProvider);
      if (cache[storageKey] case final cached?
          when cached.lastSeen == lastSeen &&
              DateTime.now().difference(cached.fetchedAt) <
                  _countCacheDuration) {
        return cached.count;
      }

      final blacklistFuture = ref.watch(
        blacklistTagsProvider(config.filter).future,
      );
      final result = await ref
          .read(newPostRequestGateProvider(newPostSiteKey(config.url)))
          .run(
            () => ref
                .read(postRepoProvider(config.search))
                .getPostsFromController(tagSet, 1, limit: _countPageSize)
                .run(),
          );
      final blacklist = await blacklistFuture;

      final count = result.fold(
        (_) => null,
        (page) => NewPostCount.fromPage(
          page.posts
              .where(
                (post) => !blacklist.any(
                  (tag) => checkIfTagsContainsRawTagExpression(
                    post.extractTagFilterData(),
                    tag,
                  ),
                ),
              )
              .map((post) => post.id),
          lastSeen: lastSeen,
        ),
      );
      if (count != null) {
        cache[storageKey] = (
          fetchedAt: DateTime.now(),
          lastSeen: lastSeen,
          count: count,
        );
      }

      return count;
    });
