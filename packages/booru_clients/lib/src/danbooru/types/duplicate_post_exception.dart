class DanbooruDuplicatePostException implements Exception {
  const DanbooruDuplicatePostException(this.postId);

  final int postId;

  @override
  String toString() => 'Duplicate of post #$postId';
}
