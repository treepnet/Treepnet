import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart' hide NumDurationExtension;
import 'package:treepnet/feed/bloc/feed_bloc.dart';
import 'package:treepnet/l10n/l10n.dart';

/// A post card's Delete (the user's own post; see `PostPinCard.onDeleteTap`):
/// asked first, in the words the post's menu asks in; once yes, deleted as
/// the menu deletes it, and out of Home's list. [onDeleted]: what the card
/// does once it is gone (back on its pin, its photo off the globe).
Future<void> deletePostAsked(
  BuildContext context, {
  required PostBlock block,
  VoidCallback? onDeleted,
}) {
  final l10n = context.l10n;
  final posts = context.read<PostsRepository>();
  final feed = context.read<FeedBloc>();
  return context.confirmAction(
    title: l10n.deletePostText,
    content: l10n.deletePostConfirmationText,
    noText: l10n.cancelText,
    yesText: l10n.deleteText,
    fn: () {
      unawaited(posts.deletePost(id: block.id));
      feed.add(
        FeedUpdateRequested(
          update: FeedPageUpdate(
            newPost: block.toPost,
            type: PageUpdateType.delete,
          ),
        ),
      );
      onDeleted?.call();
    },
  );
}
