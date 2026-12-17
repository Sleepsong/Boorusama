// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../core/posts/post/types.dart';
import '../../../../../../core/posts/post/widgets.dart';
import '../providers/server_presence_provider.dart';

class DanbooruServerPresenceBadge extends ConsumerWidget {
  const DanbooruServerPresenceBadge({
    required this.post,
    required this.source,
    super.key,
  });

  final Post post;
  final BooruConfigAuth source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final postId = ref.watch(
      danbooruExistingPostIdProvider((source, post.md5)),
    );

    return switch (postId) {
      null => const SizedBox.shrink(),
      final id => Semantics(
        label: 'Already uploaded as post #$id'.hc,
        child: ImageOverlayIcon(icon: KurumiIcons.uploaded.data),
      ),
    };
  }
}
