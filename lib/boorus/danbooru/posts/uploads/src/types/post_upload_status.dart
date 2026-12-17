// Package imports:
import 'package:equatable/equatable.dart';

// Project imports:
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../core/posts/post/types.dart';
import '../../../../../../core/posts/rating/types.dart';

class PostUploadRequest extends Equatable {
  const PostUploadRequest({
    required this.post,
    required this.source,
    required this.target,
    required this.tags,
    required this.rating,
    required this.sourceUrl,
    this.parentId,
  });

  final Post post;
  final BooruConfigAuth source;
  final BooruConfigAuth target;
  final List<String> tags;
  final Rating rating;
  final String sourceUrl;
  final int? parentId;

  @override
  List<Object?> get props => [
    post,
    source,
    target,
    tags,
    rating,
    sourceUrl,
    parentId,
  ];
}

sealed class PostUploadStatus extends Equatable {
  const PostUploadStatus();

  bool get isBusy => switch (this) {
    PostUploadFetchingFile() ||
    PostUploadSendingFile() ||
    PostUploadProcessing() ||
    PostUploadCreatingPost() => true,
    _ => false,
  };

  @override
  List<Object?> get props => [];
}

final class PostUploadIdle extends PostUploadStatus {
  const PostUploadIdle();
}

final class PostUploadFetchingFile extends PostUploadStatus {
  const PostUploadFetchingFile({this.progress});

  final double? progress;

  @override
  List<Object?> get props => [progress];
}

final class PostUploadSendingFile extends PostUploadStatus {
  const PostUploadSendingFile({this.progress});

  final double? progress;

  @override
  List<Object?> get props => [progress];
}

final class PostUploadProcessing extends PostUploadStatus {
  const PostUploadProcessing();
}

final class PostUploadCreatingPost extends PostUploadStatus {
  const PostUploadCreatingPost();
}

final class PostUploadSuccess extends PostUploadStatus {
  const PostUploadSuccess({required this.postId});

  final int postId;

  @override
  List<Object?> get props => [postId];
}

final class PostUploadDuplicate extends PostUploadStatus {
  const PostUploadDuplicate({required this.postId});

  final int postId;

  @override
  List<Object?> get props => [postId];
}

final class PostUploadFailure extends PostUploadStatus {
  const PostUploadFailure({required this.message});

  final String message;

  @override
  List<Object?> get props => [message];
}
