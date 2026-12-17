// Project imports:
import '../../../../../../core/tags/tag/types.dart';

String? _danbooruCategoryPrefix(String categoryName) =>
    switch (categoryName.toLowerCase()) {
      'artist' => 'artist',
      'copyright' => 'copyright',
      'character' => 'character',
      'meta' || 'metadata' => 'meta',
      _ => null,
    };

String _normalizeTagName(String name) =>
    name.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).join('_');

/// Prefixes non-general tags with their category so that tags that don't exist
/// yet on the target server are created with the right category, like Grabber's
/// `%all:includenamespace%` token.
String buildDanbooruUploadTagString(Iterable<Tag> tags) {
  final seen = <String>{};
  final parts = <String>[];

  for (final tag in tags) {
    final name = _normalizeTagName(tag.name);
    if (name.isEmpty || !seen.add(name.toLowerCase())) continue;

    parts.add(
      switch (_danbooruCategoryPrefix(tag.category.name)) {
        final String prefix => '$prefix:$name',
        null => name,
      },
    );
  }

  return parts.join(' ');
}

List<String> splitDanbooruUploadTags(String text) =>
    text.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
