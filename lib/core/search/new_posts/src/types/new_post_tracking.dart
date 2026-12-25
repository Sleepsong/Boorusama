// Package imports:
import 'package:equatable/equatable.dart';

final _whitespace = RegExp(r'\s+');
final _orderMetatag = RegExp('^-?(order|sort):', caseSensitive: false);

/// A search's tags in a stable form, or null when its results may not be
/// newest first, which the id comparison relies on.
String? newPostQueryKey(Iterable<String> rawTags) {
  final tags =
      rawTags
          .expand((tag) => tag.trim().toLowerCase().split(_whitespace))
          .where((tag) => tag.isNotEmpty)
          .toSet()
          .toList()
        ..sort();

  if (tags.isEmpty || tags.any(_orderMetatag.hasMatch)) return null;

  return tags.join(' ');
}

String newPostSiteKey(String url) {
  final site = url.trim().toLowerCase();

  return site.endsWith('/') ? site.substring(0, site.length - 1) : site;
}

class NewPostCount extends Equatable {
  const NewPostCount({required this.count, required this.capped});

  /// Counts the posts of a search's first page that are newer than [lastSeen].
  /// When the whole page is new there may be more than one page of them.
  factory NewPostCount.fromPage(
    Iterable<int> postIds, {
    required int lastSeen,
  }) {
    final ids = postIds.toList();
    final count = ids.where((id) => id > lastSeen).length;

    return NewPostCount(count: count, capped: count > 0 && count == ids.length);
  }

  final int count;
  final bool capped;

  String get label => capped ? '$count+' : '$count';

  @override
  List<Object?> get props => [count, capped];
}

/// The search whose results get NEW badges, until another one is viewed.
class NewPostsSession extends Equatable {
  const NewPostsSession({
    required this.owner,
    required this.key,
    required this.threshold,
    this.seen = const {},
  });

  final Object owner;
  final String key;
  final int threshold;
  final Set<int> seen;

  bool isNew(int postId) => postId > threshold && !seen.contains(postId);

  NewPostsSession markSeen(int postId) => NewPostsSession(
    owner: owner,
    key: key,
    threshold: threshold,
    seen: {...seen, postId},
  );

  @override
  List<Object?> get props => [owner, key, threshold, seen];
}

/// Runs requests to one site one at a time, so that checking many tags
/// doesn't burst a public site. The HTTP client's rate limit does the rest.
class SerialRequestGate {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() request) {
    final result = _tail.then((_) => request());
    _tail = result.then<void>((_) {}, onError: (Object _) {});

    return result;
  }
}
