// Package imports:
import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../../../core/boorus/booru/types.dart';
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../core/configs/manage/providers.dart';

/// Danbooru profiles that can receive an upload of a post from the browsed
/// profile: they need credentials, and uploading to the same site is pointless.
final danbooruUploadTargetsProvider =
    Provider.family<List<BooruConfig>, BooruConfigAuth>((ref, current) {
      final configs = ref.watch(booruConfigProvider);

      return selectDanbooruUploadTargets(configs, current: current);
    });

List<BooruConfig> selectDanbooruUploadTargets(
  Iterable<BooruConfig> configs, {
  required BooruConfigAuth current,
}) {
  final currentUrl = _normalizeUrl(current.url);

  return configs.where((config) {
    final auth = config.auth;

    return auth.booruType == BooruType.danbooru &&
        auth.login != null &&
        auth.apiKey != null &&
        _normalizeUrl(auth.url) != currentUrl;
  }).toList();
}

String _normalizeUrl(String url) {
  final trimmed = url.trim().toLowerCase();

  return trimmed.endsWith('/')
      ? trimmed.substring(0, trimmed.length - 1)
      : trimmed;
}

/// Remembers the last profile uploaded to for the rest of the session.
final danbooruLastUploadTargetIdProvider =
    NotifierProvider<DanbooruLastUploadTargetIdNotifier, int?>(
      DanbooruLastUploadTargetIdNotifier.new,
    );

class DanbooruLastUploadTargetIdNotifier extends Notifier<int?> {
  @override
  int? build() => null;

  void select(int configId) {
    state = configId;
  }
}

final danbooruUploadTargetProvider =
    Provider.family<BooruConfig?, BooruConfigAuth>(
      (ref, source) => resolveDanbooruUploadTarget(
        ref.watch(danbooruUploadTargetsProvider(source)),
        lastTargetId: ref.watch(danbooruLastUploadTargetIdProvider),
      ),
    );

BooruConfig? resolveDanbooruUploadTarget(
  List<BooruConfig> targets, {
  required int? lastTargetId,
}) =>
    targets.firstWhereOrNull((config) => config.id == lastTargetId) ??
    targets.firstOrNull;
