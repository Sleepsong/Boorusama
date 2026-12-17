// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../core/posts/post/types.dart';
import '../../../../../../core/widgets/adaptive_button_row.dart';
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
    widget: DanbooruPostUploadButton(onPressed: open),
    title: 'Upload to Danbooru'.hc,
    onTap: open,
  );
}

class DanbooruPostUploadButton extends StatelessWidget {
  const DanbooruPostUploadButton({
    required this.onPressed,
    super.key,
  });

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return KurumiTooltip(
      message: 'Upload to Danbooru'.hc,
      child: IconButton(
        splashRadius: 16,
        onPressed: onPressed,
        icon: const KurumiIcon(KurumiIcons.upload),
      ),
    );
  }
}
