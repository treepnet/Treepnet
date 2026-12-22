import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:treepnet/comments/comment/comment.dart';
import 'package:treepnet/comments/comments.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';

class CommentsPage extends StatefulWidget {
  const CommentsPage({
    required this.post,
    required this.scrollController,
    required this.draggableScrollController,
    super.key,
  });

  final PostBlock post;
  final ScrollController scrollController;
  final DraggableScrollableController draggableScrollController;

  static CommentInheritedWidget of(BuildContext context) {
    final provider = context
        .getInheritedWidgetOfExactType<CommentInheritedWidget>();
    assert(provider != null, 'No CommentInheritedWidget found in context!');
    return provider!;
  }

  @override
  State<CommentsPage> createState() => _CommentsPageState();
}

class _CommentsPageState extends State<CommentsPage> {
  late TextEditingController _commentTextController;
  late FocusNode _commentFocusNode;

  late CommentInputController _commentInputController;

  @override
  void initState() {
    super.initState();
    _commentTextController = TextEditingController();
    _commentFocusNode = FocusNode()..addListener(_commentFocusNodeListener);

    _commentInputController = CommentInputController()
      ..init(
        commentFocusNode: _commentFocusNode,
        commentTextController: _commentTextController,
      );
  }

  void _commentFocusNodeListener() {
    if (_commentFocusNode.hasFocus) {
      if (!widget.draggableScrollController.isAttached) return;
      if (widget.draggableScrollController.size == 1.0) return;
      widget.draggableScrollController.animateTo(
        1,
        duration: 250.ms,
        curve: Curves.ease,
      );
    }
  }

  @override
  void dispose() {
    _commentInputController
      ..commentFocusNode
      ..removeListener(_commentFocusNodeListener)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => CommentsBloc(
        postId: widget.post.id,
        postOwnerId: widget.post.author.id,
        postsRepository: context.read<PostsRepository>(),
      )..add(const CommentsSubscriptionRequested()),
      child: CommentInheritedWidget(
        commentInputController: _commentInputController,
        child: CommentsView(
          post: widget.post,
          scrollController: widget.scrollController,
          scrollableSheetController: widget.draggableScrollController,
        ),
      ),
    );
  }
}

class CommentsView extends StatelessWidget {
  const CommentsView({
    required this.post,
    required this.scrollController,
    required this.scrollableSheetController,
    super.key,
  });

  final PostBlock post;
  final ScrollController scrollController;
  final DraggableScrollableController scrollableSheetController;

  @override
  Widget build(BuildContext context) {
    // The design is a single dark page colour. (The old
    // `customReversedAdaptiveColor` call *swapped* its arguments and returned
    // white in dark mode, which is why this sheet came up white.)
    const backgroundColor = AppColors.background;

    return AppScaffold(
      releaseFocus: true,
      resizeToAvoidBottomInset: true,
      backgroundColor: backgroundColor,
      // Figma: a normal header — back arrow on the left, white bold title
      // centred. It used to be a 24px strip with a grey title and no way back.
      appBar: AppBar(
        elevation: 0,
        backgroundColor: backgroundColor,
        surfaceTintColor: backgroundColor,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.white),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          context.l10n.commentsText,
          style: context.titleMedium?.copyWith(
            color: AppColors.white,
            fontWeight: AppFontWeight.semiBold,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      bottomNavigationBar: CommentTextField(
        postId: post.id,
        controller: scrollableSheetController,
      ),
      body: CommentsListView(post: post, scrollController: scrollController),
    );
  }
}

class CommentsListView extends StatelessWidget {
  const CommentsListView({
    required this.post,
    required this.scrollController,
    super.key,
  });

  final PostBlock post;
  final ScrollController scrollController;

  /// Each comment's row, by its id: worked out once per list, not for every
  /// row looked up.
  static Map<String, int> _indexOf(List<Comment> comments) =>
      _indexes[comments] ??= {
        for (final (index, comment) in comments.indexed) comment.id: index,
      };

  static final _indexes = Expando<Map<String, int>>();

  @override
  Widget build(BuildContext context) {
    final comments = context.select((CommentsBloc bloc) => bloc.state.comments);
    final status = context.select((CommentsBloc bloc) => bloc.state.status);

    return CustomScrollView(
      controller: scrollController,
      slivers: [
        if (comments.isNotEmpty)
          SliverList.builder(
            itemCount: comments.length,
            // Each row is its comment's (keyed by id) and moves with it when
            // one above goes (deleted, a block): kept by position, a row
            // went on liking, deleting and showing the replies of the comment
            // that used to be there.
            findChildIndexCallback: (key) =>
                key is ValueKey<String> ? _indexOf(comments)[key.value] : null,
            itemBuilder: (context, index) {
              final comment = comments[index];

              return CommentView(
                key: ValueKey(comment.id),
                comment: comment,
                post: post,
              );
            },
          )
        // Not "No comments" while they are still on their way.
        else if (status == CommentsStatus.initial)
          SliverFillRemaining(
            child: Center(
              child: AppCircularProgress(context.colorScheme.primary),
            ),
          )
        else
          SliverFillRemaining(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xlg),
                child: Text(
                  status == CommentsStatus.unavailable
                      ? context.l10n.commentsWhenOnlineText
                      : context.l10n.noCommentsText,
                  style: context.headlineSmall,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
