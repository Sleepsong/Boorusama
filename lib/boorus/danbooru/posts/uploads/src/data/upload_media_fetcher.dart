// Dart imports:
import 'dart:typed_data';

// Package imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../core/configs/network/providers.dart';
import '../../../../../../core/ddos/handler/providers.dart';
import '../../../../../../core/downloads/urls/providers.dart';
import '../../../../../../core/downloads/urls/types.dart';
import '../../../../../../core/http/client/providers.dart';
import '../../../../../../core/http/client/types.dart';
import '../../../../../../core/images/providers.dart';
import '../../../../../../core/posts/post/types.dart';
import '../types/upload_error_message.dart';

class UploadMediaFile extends Equatable {
  const UploadMediaFile({
    required this.bytes,
    required this.filename,
  });

  final Uint8List bytes;
  final String filename;

  @override
  List<Object?> get props => [bytes, filename];
}

abstract interface class UploadMediaFetcher {
  Future<UploadMediaFile> fetch(
    Post post, {
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  });
}

final uploadMediaFetcherProvider = Provider.autoDispose
    .family<UploadMediaFetcher, BooruConfigAuth>(
      (ref, config) => DioUploadMediaFetcher(
        urlExtractor: ref.watch(downloadFileUrlExtractorProvider(config)),
        network: ref.watch(networkSettingsProvider(config)),
        headers: ref.watch(httpHeadersProvider(config)),
        dio: ref.watch(dioForWidgetProvider(config)),
        mediaOverrideDio: ref.watch(mediaOverrideDioProvider(config)),
        cacheManager: ref.watch(defaultImageCacheManagerProvider),
        bypassHeaders: (url) => ref.read(bypassDdosHeadersProvider(url).future),
      ),
    );

/// Fetches the original file of a post into memory, resolving the URL and
/// headers the same way the downloader does, so nothing is written to the
/// download folder.
class DioUploadMediaFetcher implements UploadMediaFetcher {
  const DioUploadMediaFetcher({
    required this.urlExtractor,
    required this.network,
    required this.headers,
    required this.dio,
    required this.mediaOverrideDio,
    required this.cacheManager,
    required this.bypassHeaders,
  });

  final DownloadFileUrlExtractor urlExtractor;
  final NetworkSettings network;
  final Map<String, String> headers;
  final Dio dio;
  final Dio mediaOverrideDio;
  final ImageCacheManager cacheManager;
  final Future<Map<String, String>> Function(String url) bypassHeaders;

  @override
  Future<UploadMediaFile> fetch(
    Post post, {
    ProgressCallback? onReceiveProgress,
    CancelToken? cancelToken,
  }) async {
    final urlData = await urlExtractor.getDownloadFileUrl(
      post: post,
      quality: 'original',
    );

    if (urlData == null || urlData.url.isEmpty) {
      throw const PostUploadException('This post has no downloadable file');
    }

    final cookie = urlData.cookie;
    final request = network.resolveMedia(
      urlData.url,
      headers: {
        ...headers,
        AppHttpHeaders.cookieHeader: ?cookie,
      },
    );
    final filename = uploadFilenameFor(request.url, format: post.format);

    final cached = await cacheManager.getCachedFileBytes(
      cacheManager.generateCacheKey(request.url),
    );
    if (cached != null && cached.isNotEmpty) {
      return UploadMediaFile(bytes: cached, filename: filename);
    }

    final extraHeaders = await bypassHeaders(request.url);
    final response = await (request.overridden ? mediaOverrideDio : dio)
        .get<List<int>>(
          request.url,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {
              ...request.headers,
              ...extraHeaders,
              if (!request.overridden) AppHttpHeaders.cookieHeader: ?cookie,
            },
          ),
          onReceiveProgress: onReceiveProgress,
          cancelToken: cancelToken,
        );

    return switch (response.data) {
      final Uint8List bytes when bytes.isNotEmpty => UploadMediaFile(
        bytes: bytes,
        filename: filename,
      ),
      final List<int> bytes when bytes.isNotEmpty => UploadMediaFile(
        bytes: Uint8List.fromList(bytes),
        filename: filename,
      ),
      _ => throw const PostUploadException('Downloaded file is empty'),
    };
  }
}

String uploadFilenameFor(String url, {required String format}) {
  final name =
      Uri.tryParse(url)?.pathSegments.lastWhereOrNull((e) => e.isNotEmpty) ??
      '';
  if (name.contains('.')) return name;

  final ext = format.startsWith('.') ? format.substring(1) : format;
  final base = name.isNotEmpty ? name : 'file';

  return ext.isNotEmpty ? '$base.$ext' : base;
}
