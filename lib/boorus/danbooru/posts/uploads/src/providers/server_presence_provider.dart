// Dart imports:
import 'dart:async';
import 'dart:math';

// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../../../core/configs/config/types.dart';
import '../../../../client_provider.dart';
import 'upload_target_providers.dart';

const _batchSize = 100;
final _md5Pattern = RegExp(r'^[0-9a-f]{32}$');

/// Some boorus put other hashes in the md5 field, which Danbooru can't match.
String? normalizeUploadMd5(String hash) {
  final value = hash.trim().toLowerCase();

  return _md5Pattern.hasMatch(value) ? value : null;
}

final danbooruPresenceTimingProvider =
    Provider<({Duration batchDelay, Duration retryDelay})>(
      (ref) => (
        batchDelay: const Duration(milliseconds: 300),
        retryDelay: const Duration(seconds: 30),
      ),
    );

/// Post ids on a Danbooru server by md5, null for files it doesn't have.
final danbooruServerPresenceProvider =
    NotifierProvider.family<
      DanbooruServerPresenceNotifier,
      Map<String, int?>,
      BooruConfigAuth
    >(DanbooruServerPresenceNotifier.new);

/// The post the current upload target already has for a file, if any.
final danbooruExistingPostIdProvider = Provider.autoDispose
    .family<int?, (BooruConfigAuth source, String md5)>((ref, params) {
      final (source, hash) = params;
      final target = ref.watch(danbooruUploadTargetProvider(source));
      final md5 = normalizeUploadMd5(hash);
      if (target == null || md5 == null) return null;

      final provider = danbooruServerPresenceProvider(target.auth);
      ref.read(provider.notifier).request(md5);

      return ref.watch(provider.select((posts) => posts[md5]));
    });

class DanbooruServerPresenceNotifier
    extends FamilyNotifier<Map<String, int?>, BooruConfigAuth> {
  final _queued = <String>{};
  final _inFlight = <String>{};
  Timer? _timer;
  var _flushing = false;
  var _failures = 0;
  var _disposed = false;

  @override
  Map<String, int?> build(BooruConfigAuth arg) {
    ref.onDispose(() {
      _disposed = true;
      _timer?.cancel();
    });

    return const {};
  }

  void request(String md5) {
    if (state.containsKey(md5) || _inFlight.contains(md5)) return;
    if (_queued.add(md5)) _schedule();
  }

  void markPresent(String md5, int postId) {
    state = {...state, md5: postId};
  }

  void _schedule() {
    if (_disposed || _flushing || (_timer?.isActive ?? false)) return;

    final timing = ref.read(danbooruPresenceTimingProvider);
    // Back off while the server is unreachable, e.g. away from home
    final delay = _failures == 0
        ? timing.batchDelay
        : timing.retryDelay * (1 << (min(_failures, 5) - 1));

    _timer = Timer(delay, _flush);
  }

  Future<void> _flush() async {
    final batch = _queued.take(_batchSize).toList();
    _queued.removeAll(batch);
    _inFlight.addAll(batch);
    _flushing = true;

    try {
      final found = await ref
          .read(danbooruClientProvider(arg))
          .getPostIdsByMd5(batch);
      if (_disposed) return;

      _failures = 0;
      state = {...state, for (final md5 in batch) md5: found[md5]};
    } catch (_) {
      _failures++;
      _queued.addAll(batch);
    } finally {
      _inFlight.removeAll(batch);
      _flushing = false;
    }

    if (_queued.isNotEmpty) _schedule();
  }
}
