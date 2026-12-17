// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../core/posts/post/types.dart';
import '../../../../../../core/widgets/adaptive_button_row.dart';
import '../providers/server_presence_provider.dart';
import '../providers/upload_target_providers.dart';
import 'post_upload_sheet.dart';

extension DanbooruPostUploadWidgetRef on WidgetRef {
  bool canUploadToDanbooru(BooruConfigAuth source) =>
      watch(danbooruUploadTargetsProvider(source)).isNotEmpty;
}

ButtonData danbooruPostUploadButtonData(
  BuildContext context, {
  required Post post,
  required BooruConfigAuth source,
}) {
  void open() => showDanbooruPostUploadSheet(
    context,
    post: post,
    source: source,
  );

  return ButtonData(
    required: true,
    widget: DanbooruPostUploadButton(
      post: post,
      source: source,
      onPressed: open,
    ),
    title: 'Upload to Danbooru'.hc,
    onTap: open,
  );
}

class DanbooruPostUploadButton extends ConsumerWidget {
  const DanbooruPostUploadButton({
    required this.post,
    required this.source,
    required this.onPressed,
    super.key,
  });

  final Post post;
  final BooruConfigAuth source;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final existingPostId = ref.watch(
      danbooruExistingPostIdProvider((source, post.md5)),
    );

    return KurumiTooltip(
      message: switch (existingPostId) {
        null => 'Upload to Danbooru'.hc,
        final id => 'Already uploaded as post #$id'.hc,
      },
      child: IconButton(
        splashRadius: 16,
        onPressed: onPressed,
        icon: KurumiIcon(
          existingPostId == null ? KurumiIcons.upload : KurumiIcons.uploaded,
        ),
      ),
    );
  }
}
