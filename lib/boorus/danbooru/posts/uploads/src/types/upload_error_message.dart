// Package imports:
import 'package:dio/dio.dart';

class PostUploadException implements Exception {
  const PostUploadException(this.message);

  final String message;

  @override
  String toString() => message;
}

String describePostUploadError(Object error) => switch (error) {
  PostUploadException(:final message) => message,
  DioException(:final response?) =>
    _messageFromResponseBody(response.data) ??
        'Server responded with HTTP ${response.statusCode}',
  DioException(
    type: DioExceptionType.connectionError ||
        DioExceptionType.connectionTimeout,
  ) =>
    'Could not connect to the server',
  DioException(:final message?) => message,
  _ => error.toString(),
};

String? _messageFromResponseBody(Object? data) => switch (data) {
  {'message': final String message} when message.isNotEmpty => message,
  {'errors': final Map errors} when errors.isNotEmpty =>
    errors.entries
        .map((e) => _formatFieldError(e.key.toString(), e.value))
        .join('\n'),
  {'errors': final List errors} when errors.isNotEmpty => errors.join('\n'),
  {'error': final String error} when error.isNotEmpty => error,
  _ => null,
};

String _formatFieldError(String field, Object? messages) {
  final text = switch (messages) {
    final List list => list.join(', '),
    _ => messages.toString(),
  };

  return field == 'base' ? text : '$field $text';
}
