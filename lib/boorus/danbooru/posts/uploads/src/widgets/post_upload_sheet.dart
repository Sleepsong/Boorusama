// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../../../core/configs/config/types.dart';
import '../../../../../../core/images/booru_image.dart';
import '../../../../../../core/posts/post/providers.dart';
import '../../../../../../core/posts/post/types.dart';
import '../../../../../../core/posts/rating/types.dart';
import '../../../../../../core/posts/sources/types.dart';
import '../../../../../../foundation/url_launcher.dart';
import '../providers/post_upload_notifier.dart';
import '../providers/server_presence_provider.dart';
import '../providers/upload_target_providers.dart';
import '../types/post_upload_status.dart';
import '../types/upload_tag_string.dart';

Future<void> showDanbooruPostUploadSheet(
  BuildContext context, {
  required Post post,
  required BooruConfigAuth source,
}) => Kurumi.showAppModalBottomSheet<void>(
  context: context,
  resizeToAvoidBottomInset: true,
  enableDrag: false,
  showDragHandle: false,
  routeSettings: const RouteSettings(name: 'danbooru_post_upload'),
  builder: (_) => DanbooruPostUploadSheet(post: post, source: source),
);

String danbooruPostUrl(String baseUrl, int postId) {
  final base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';

  return '${base}posts/$postId';
}

const _uploadRatings = [
  Rating.general,
  Rating.sensitive,
  Rating.questionable,
  Rating.explicit,
];

class DanbooruPostUploadSheet extends ConsumerStatefulWidget {
  const DanbooruPostUploadSheet({
    required this.post,
    required this.source,
    super.key,
  });

  final Post post;
  final BooruConfigAuth source;

  @override
  ConsumerState<DanbooruPostUploadSheet> createState() =>
      _DanbooruPostUploadSheetState();
}

class _DanbooruPostUploadSheetState
    extends ConsumerState<DanbooruPostUploadSheet> {
  final _tagsController = TextEditingController();
  late final TextEditingController _sourceController;
  final _parentController = TextEditingController();
  late Rating? _rating = _uploadRatings.contains(widget.post.rating)
      ? widget.post.rating
      : null;
  var _tagsEdited = false;

  @override
  void initState() {
    super.initState();

    _sourceController = TextEditingController(
      text: switch (widget.post.source.url) {
        final String url when url.isNotEmpty => url,
        _ =>
          ref
              .read(postLinkGeneratorProvider(widget.source))
              .getLink(widget.post),
      },
    );

    ref.listenManual(
      danbooruUploadInitialTagsProvider((widget.source, widget.post)),
      (_, next) {
        if (next case AsyncData(:final value) when !_tagsEdited) {
          _tagsController.text = value;
        }
      },
      fireImmediately: true,
    );
  }

  @override
  void dispose() {
    _tagsController.dispose();
    _sourceController.dispose();
    _parentController.dispose();
    super.dispose();
  }

  void _upload(BooruConfig target, Rating rating) {
    ref.read(danbooruLastUploadTargetIdProvider.notifier).select(target.id);
    ref
        .read(danbooruPostUploadProvider.notifier)
        .upload(
          PostUploadRequest(
            post: widget.post,
            source: widget.source,
            target: target.auth,
            tags: splitDanbooruUploadTags(_tagsController.text),
            rating: rating,
            sourceUrl: _sourceController.text.trim(),
            parentId: int.tryParse(_parentController.text.trim()),
          ),
        );
  }

  void _openPost(BooruConfig target, int postId) {
    launchExternalUrlString(
      danbooruPostUrl(target.url, postId),
      launcher: ref.read(externalUrlLauncherProvider),
    );
  }

  @override
  Widget build(BuildContext context) {
    final targets = ref.watch(danbooruUploadTargetsProvider(widget.source));
    final target = ref.watch(danbooruUploadTargetProvider(widget.source));
    final existingPostId = ref.watch(
      danbooruExistingPostIdProvider((widget.source, widget.post.md5)),
    );
    final status = ref.watch(danbooruPostUploadProvider);
    final isBusy = status.isBusy;
    final isLoadingTags = ref
        .watch(danbooruUploadInitialTagsProvider((widget.source, widget.post)))
        .isLoading;
    final rating = _rating;

    ref.listen(danbooruPostUploadProvider, (_, next) {
      if (next case PostUploadSuccess(:final postId) when target != null) {
        Kurumi.showSuccessToast(
          context,
          'Uploaded to ${target.name} as post #$postId'.hc,
        );
        Navigator.of(context).pop();
      }
    });

    final canUpload = !isBusy && target != null && rating != null;

    return PopScope(
      canPop: !isBusy,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KurumiBottomSheetHeader(
            title: 'Upload to Danbooru'.hc,
            closeTooltip: context.t.generic.action.cancel,
            confirmTooltip: 'Upload'.hc,
            isConfirming: isBusy,
            onClose: isBusy
                ? ref.read(danbooruPostUploadProvider.notifier).cancel
                : () => Navigator.of(context).maybePop(),
            onConfirm: canUpload ? () => _upload(target, rating) : null,
            dense: true,
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: AbsorbPointer(
                absorbing: isBusy,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _TargetRow(
                      post: widget.post,
                      source: widget.source,
                      targets: targets,
                      target: target,
                    ),
                    const SizedBox(height: 16),
                    KurumiTextField(
                      controller: _tagsController,
                      minLines: 3,
                      maxLines: 8,
                      keyboardType: TextInputType.multiline,
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (_) => _tagsEdited = true,
                      decoration: InputDecoration(
                        labelText: 'Tags'.hc,
                        hintText: isLoadingTags ? 'Loading tags…'.hc : null,
                        helperText: 'artist:, copyright:, character: and meta: prefixes set the category of new tags'
                            .hc,
                        helperMaxLines: 2,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Rating'.hc,
                      style: context.kurumiText.sectionTitle,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final value in _uploadRatings)
                          ChoiceChip(
                            label: Text(value.toFullString().sentenceCase),
                            selected: rating == value,
                            onSelected: (_) => setState(() => _rating = value),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    KurumiTextField(
                      controller: _sourceController,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      decoration: InputDecoration(labelText: 'Source'.hc),
                    ),
                    const SizedBox(height: 16),
                    KurumiTextField(
                      controller: _parentController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: 'Parent post ID (optional)'.hc,
                      ),
                    ),
                    const SizedBox(height: 16),
                    _StatusView(
                      status: status,
                      existingPostId: existingPostId,
                      onOpenPost: target != null
                          ? (postId) => _openPost(target, postId)
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TargetRow extends ConsumerWidget {
  const _TargetRow({
    required this.post,
    required this.source,
    required this.targets,
    required this.target,
  });

  final Post post;
  final BooruConfigAuth source;
  final List<BooruConfig> targets;
  final BooruConfig? target;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = context.kurumiText;
    final target = this.target;

    return Row(
      children: [
        SizedBox.square(
          dimension: 64,
          child: BooruImage(
            config: source,
            imageUrl: post.thumbnailImageUrl,
            fit: BoxFit.cover,
            forceCover: true,
            borderRadius: const BorderRadius.all(Radius.circular(8)),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: switch (target) {
            null => Text(
              'Add a Danbooru profile with a login and API key to upload'.hc,
              style: text.body,
            ),
            final BooruConfig selected when targets.length > 1 =>
              DropdownButtonFormField<int>(
                initialValue: selected.id,
                isExpanded: true,
                decoration: InputDecoration(labelText: 'Upload to'.hc),
                items: [
                  for (final config in targets)
                    DropdownMenuItem(
                      value: config.id,
                      child: Text(
                        config.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (id) {
                  if (id == null) return;
                  ref
                      .read(danbooruLastUploadTargetIdProvider.notifier)
                      .select(id);
                },
              ),
            final BooruConfig selected => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Upload to'.hc, style: text.caption),
                Text(selected.name, style: text.body),
                Text(
                  selected.url,
                  style: text.secondary,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          },
        ),
      ],
    );
  }
}

class _StatusView extends StatelessWidget {
  const _StatusView({
    required this.status,
    required this.existingPostId,
    required this.onOpenPost,
  });

  final PostUploadStatus status;
  final int? existingPostId;
  final void Function(int postId)? onOpenPost;

  @override
  Widget build(BuildContext context) {
    return switch (status) {
      PostUploadIdle() when existingPostId != null => _ExistingPostRow(
        message: 'Already on the server as post #$existingPostId'.hc,
        postId: existingPostId!,
        onOpenPost: onOpenPost,
      ),
      PostUploadIdle() || PostUploadSuccess() => const SizedBox.shrink(),
      PostUploadFetchingFile(:final progress) => _ProgressRow(
        label: 'Downloading original file…'.hc,
        progress: progress,
      ),
      PostUploadSendingFile(:final progress) => _ProgressRow(
        label: 'Sending file to server…'.hc,
        progress: progress,
      ),
      PostUploadProcessing() => _ProgressRow(
        label: 'Server is processing the file…'.hc,
      ),
      PostUploadCreatingPost() => _ProgressRow(
        label: 'Creating post…'.hc,
      ),
      PostUploadDuplicate(:final postId) => _ExistingPostRow(
        message: 'This file is already post #$postId on the server'.hc,
        postId: postId,
        onOpenPost: onOpenPost,
      ),
      PostUploadFailure(:final message) => Text(
        message,
        style: TextStyle(color: context.kurumiColors.dangerText),
      ),
    };
  }
}

class _ExistingPostRow extends StatelessWidget {
  const _ExistingPostRow({
    required this.message,
    required this.postId,
    required this.onOpenPost,
  });

  final String message;
  final int postId;
  final void Function(int postId)? onOpenPost;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: Text(message)),
        if (onOpenPost case final open?)
          TextButton(
            onPressed: () => open(postId),
            child: Text('Open'.hc),
          ),
      ],
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.label,
    this.progress,
  });

  final String label;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          progress != null ? '$label ${(progress * 100).floor()}%' : label,
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: progress),
      ],
    );
  }
}
