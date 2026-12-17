// Dart imports:
import 'dart:async';

// Package imports:
import 'package:booru_clients/danbooru.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../core/posts/post/types.dart';
import '../../../../../../core/tags/tag/providers.dart';
import '../../../../../../core/tags/tag/types.dart';
import '../../../../client_provider.dart';
import '../data/upload_media_fetcher.dart';
import '../types/post_upload_status.dart';
import '../types/upload_error_message.dart';
import '../types/upload_tag_string.dart';
import 'server_presence_provider.dart';

const _maxProcessingPolls = 60;

final danbooruUploadPollIntervalProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 1),
);

final danbooruUploadInitialTagsProvider = FutureProvider.autoDispose
    .family<String, (BooruConfigAuth, Post)>((ref, params) async {
      final (config, post) = params;
      final extractor = ref.watch(tagExtractorProvider(config));

      try {
        final tags = await extractor?.extractTags(post);
        if (tags != null && tags.isNotEmpty) {
          return buildDanbooruUploadTagString(tags);
        }
      } catch (_) {
        // Fall back to the uncategorized tags below
      }

      return buildDanbooruUploadTagString(
        TagExtractor.extractTagsFromGenericPost(post),
      );
    });

final danbooruPostUploadProvider =
    AutoDisposeNotifierProvider<DanbooruPostUploadNotifier, PostUploadStatus>(
      DanbooruPostUploadNotifier.new,
    );

class DanbooruPostUploadNotifier extends AutoDisposeNotifier<PostUploadStatus> {
  CancelToken? _cancelToken;
  var _disposed = false;

  @override
  PostUploadStatus build() {
    ref.onDispose(() {
      _disposed = true;
      _cancelToken?.cancel();
    });

    return const PostUploadIdle();
  }

  void cancel() {
    _cancelToken?.cancel();
  }

  Future<void> upload(PostUploadRequest request) async {
    if (state.isBusy) return;

    final cancelToken = CancelToken();
    _cancelToken = cancelToken;
    // Keeps the fetcher and the Dio it owns alive until the download is done
    final fetcher = ref.listen(
      uploadMediaFetcherProvider(request.source),
      (_, _) {},
    );

    try {
      _emit(const PostUploadFetchingFile());
      final file = await fetcher.read().fetch(
        request.post,
        onReceiveProgress: (received, total) => _emit(
          PostUploadFetchingFile(progress: _ratio(received, total)),
        ),
        cancelToken: cancelToken,
      );

      final client = ref.read(danbooruClientProvider(request.target));

      _emit(const PostUploadSendingFile(progress: 0));
      final created = await client.createUploadFromFile(
        file: MultipartFile.fromBytes(file.bytes, filename: file.filename),
        onSendProgress: (sent, total) => _emit(
          PostUploadSendingFile(progress: _ratio(sent, total)),
        ),
        cancelToken: cancelToken,
      );

      _emit(const PostUploadProcessing());
      final upload = await _waitForProcessing(client, created, cancelToken);
      final asset = _finishedAsset(upload);

      if (asset.mediaAssetPostId case final int postId) {
        _recordOnServer(request, postId);
        _emit(PostUploadDuplicate(postId: postId));
        return;
      }

      _emit(const PostUploadCreatingPost());
      final post = await client.createPost(
        mediaAssetId: asset.mediaAssetId ?? 0,
        uploadMediaAssetId: asset.id!,
        rating: request.rating.toShortString(),
        source: request.sourceUrl,
        tags: request.tags,
        parentId: request.parentId,
      );

      if (post.id case final int id) _recordOnServer(request, id);
      _emit(switch (post.id) {
        final int id => PostUploadSuccess(postId: id),
        null => const PostUploadFailure(
          message: 'The server did not return the created post',
        ),
      });
    } on DanbooruDuplicatePostException catch (e) {
      _recordOnServer(request, e.postId);
      _emit(PostUploadDuplicate(postId: e.postId));
    } catch (e) {
      _emit(
        cancelToken.isCancelled
            ? const PostUploadIdle()
            : PostUploadFailure(message: describePostUploadError(e)),
      );
    } finally {
      fetcher.close();
      if (identical(_cancelToken, cancelToken)) _cancelToken = null;
    }
  }

  void _recordOnServer(PostUploadRequest request, int postId) {
    if (_disposed) return;
    if (normalizeUploadMd5(request.post.md5) case final String md5) {
      ref
          .read(danbooruServerPresenceProvider(request.target).notifier)
          .markPresent(md5, postId);
    }
  }

  Future<UploadDto> _waitForProcessing(
    DanbooruClient client,
    UploadDto upload,
    CancelToken cancelToken,
  ) async {
    final interval = ref.read(danbooruUploadPollIntervalProvider);
    var current = upload;

    for (var i = 0; i < _maxProcessingPolls && _isProcessing(current); i++) {
      await Future<void>.delayed(interval);
      if (cancelToken.isCancelled) {
        throw DioException.requestCancelled(
          requestOptions: RequestOptions(),
          reason: 'Upload cancelled',
        );
      }

      final id = current.id;
      if (id == null) break;

      current = await client.getUpload(id, cancelToken: cancelToken);
    }

    if (_isProcessing(current)) {
      throw const PostUploadException(
        'The server is still processing the file, finish it from My uploads',
      );
    }

    return current;
  }

  UploadMediaAssetsDto _finishedAsset(UploadDto upload) {
    final asset = upload.uploadMediaAssets?.firstOrNull;

    return switch ((upload.status, asset)) {
      ('error', _) => throw PostUploadException(
        upload.error ?? 'The server rejected the file',
      ),
      (_, null) => throw const PostUploadException(
        'The server did not return any media for this upload',
      ),
      (_, UploadMediaAssetsDto(status: 'failed', :final error)) =>
        throw PostUploadException(
          error ?? 'The server could not process the file',
        ),
      (_, UploadMediaAssetsDto(id: null)) => throw const PostUploadException(
        'The server returned an invalid upload',
      ),
      (_, final UploadMediaAssetsDto asset) => asset,
    };
  }

  bool _isProcessing(UploadDto upload) {
    const unfinished = {'pending', 'processing'};
    final asset = upload.uploadMediaAssets?.firstOrNull;

    return unfinished.contains(upload.status) ||
        unfinished.contains(asset?.status);
  }

  void _emit(PostUploadStatus next) {
    if (_disposed || next == state) return;
    state = next;
  }

  double? _ratio(int done, int total) =>
      total > 0 ? ((done / total) * 100).floorToDouble() / 100 : null;
}
