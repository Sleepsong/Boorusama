// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../create/providers.dart';

class NewPostIndicatorsSwitch extends ConsumerWidget {
  const NewPostIndicatorsSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final enabled = ref.watch(
      editBooruConfigProvider(
        ref.watch(editBooruConfigIdProvider),
      ).select((value) => value.newPostIndicators ?? true),
    );

    return KurumiSwitchListTile(
      contentPadding: const EdgeInsets.only(left: 4),
      title: Text('New posts in search history'.hc),
      subtitle: Text(
        'Show how many posts each tag got since you last viewed it, and mark them in the results'
            .hc,
      ),
      value: enabled,
      onChanged: ref.editNotifier.updateNewPostIndicators,
    );
  }
}
