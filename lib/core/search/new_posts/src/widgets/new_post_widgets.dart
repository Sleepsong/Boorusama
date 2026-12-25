// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../configs/config/providers.dart';
import '../../../histories/types.dart';
import '../providers/new_post_providers.dart';

/// Marks the search results that NEW badges may appear in.
class NewPostsScope extends InheritedWidget {
  const NewPostsScope({
    required this.owner,
    required super.child,
    super.key,
  });

  final Object owner;

  static Object? maybeOwnerOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NewPostsScope>()?.owner;

  @override
  bool updateShouldNotify(NewPostsScope oldWidget) =>
      !identical(owner, oldWidget.owner);
}

class NewPostBadge extends ConsumerWidget {
  const NewPostBadge({
    required this.owner,
    required this.postId,
    super.key,
  });

  final Object owner;
  final int postId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isNew = ref.watch(
      newPostsSessionProvider.select(
        (session) =>
            session != null &&
            identical(session.owner, owner) &&
            session.isNew(postId),
      ),
    );

    return isNew ? _AccentPill(label: 'NEW'.hc) : const SizedBox.shrink();
  }
}

class NewPostCountChip extends ConsumerWidget {
  const NewPostCountChip({
    required this.history,
    super.key,
  });

  final SearchHistory history;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref
        .watch(newPostCountProvider((ref.watchConfig, history)))
        .valueOrNull;

    return switch (count) {
      final count? when count.count > 0 => Semantics(
        label: '${count.label} new posts'.hc,
        child: _AccentPill(label: '+${count.label}'),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class _AccentPill extends StatelessWidget {
  const _AccentPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.kurumiColors;

    return Container(
      height: 24,
      padding: const EdgeInsets.symmetric(horizontal: KurumiSpacing.sm),
      decoration: BoxDecoration(
        color: colors.accent,
        borderRadius: KurumiBorderRadius.full,
      ),
      child: Center(
        widthFactor: 1,
        child: Text(
          label,
          style: context.kurumiText.counter.copyWith(color: colors.onAccent),
        ),
      ),
    );
  }
}
