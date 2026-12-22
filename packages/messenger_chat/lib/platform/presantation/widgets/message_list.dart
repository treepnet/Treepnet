part of messenger_chat;

class _MessageList extends StatefulWidget {
  const _MessageList({
    required this.messageStyle,
    required this.listScrollController,
    this.bottomPaddingNotifier,
    this.hasAppBar = false,
    this.onReply,
    this.onLongPress,
  });

  final ChatMessageStyle messageStyle;
  final ScrollController listScrollController;
  final ValueListenable<double>? bottomPaddingNotifier;
  final bool hasAppBar;

  /// Xabarga swipe qilinganda javob rejimini yoqadi.
  final void Function(_MessageModel message)? onReply;

  /// Xabarga uzoq bosilganda amallar menyusini ochadi.
  final void Function(_MessageModel message)? onLongPress;

  @override
  State<_MessageList> createState() => _MessageListState();
}

class _MessageListState extends State<_MessageList> {
  late final FocusNode focusNode;

  /// Each shown message's place in the list, by id — to scroll to the one a
  /// quote points at.
  final _itemKeys = <String, GlobalKey>{};

  /// The message a quote was tapped for, lit up for a moment.
  String? _highlightedId;
  Timer? _highlightTimer;
  bool _jumping = false;

  @override
  void initState() {
    super.initState();
    focusNode = FocusNode();
  }

  @override
  void dispose() {
    _highlightTimer?.cancel();
    focusNode.dispose();
    super.dispose();
  }

  GlobalKey _keyOf(String messageId) =>
      _itemKeys.putIfAbsent(messageId, GlobalKey.new);

  /// Scrolls to [messageId] and lights it up. The list only builds what is
  /// near the screen, so until the message is built this moves towards where
  /// it should be; a message older than those loaded loads the pages before
  /// (a few at most).
  Future<void> _jumpTo(String messageId) async {
    if (_jumping) return;
    _jumping = true;
    try {
      final cubit = context.read<ChatCubit>();
      var olderPagesLoaded = 0;
      for (var attempt = 0; attempt < 12 && mounted; attempt++) {
        final target = _itemKeys[messageId]?.currentContext;
        if (target != null) {
          await Scrollable.ensureVisible(
            target,
            alignment: 0.5,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
          if (!mounted) return;
          _highlightTimer?.cancel();
          setState(() => _highlightedId = messageId);
          _highlightTimer = Timer(const Duration(milliseconds: 1500), () {
            if (mounted) setState(() => _highlightedId = null);
          });
          return;
        }
        final messages = cubit.state.messages;
        final index = messages.messages.indexWhere((m) => m.id == messageId);
        if (index < 0) {
          if (!messages.hasNextPage || olderPagesLoaded >= 5) return;
          olderPagesLoaded++;
          await cubit.getMessages(page: messages.currentPage + 1);
          continue;
        }
        // Not built yet: where it should be, from the average message height
        // (the list is reversed, so older is further).
        final position = widget.listScrollController.position;
        final total = position.maxScrollExtent + position.viewportDimension;
        final estimate =
            total / messages.messages.length * index -
            position.viewportDimension / 2;
        widget.listScrollController.jumpTo(
          estimate.clamp(0.0, position.maxScrollExtent),
        );
        await WidgetsBinding.instance.endOfFrame;
      }
    } finally {
      _jumping = false;
    }
  }

  @override
  Widget build(BuildContext context) => _ReplyJumpScope(
    onJump: _jumpTo,
    child: _buildList(context),
  );

  Widget _buildList(BuildContext context) => BlocBuilder<ChatCubit, ChatState>(
    // Not on "typing…" and other state the list doesn't show: it used to
    // rebuild every message each time the peer started or stopped typing.
    buildWhen: (previous, current) =>
        previous.messages != current.messages ||
        previous.isLoading != current.isLoading ||
        previous.isLoadMore != current.isLoadMore ||
        previous.failure != current.failure ||
        previous.config != current.config,
    builder: (context, state) => RefreshIndicator(
      notificationPredicate: (scrollNotification) {
        if (scrollNotification is ScrollEndNotification) {
          if (scrollNotification.metrics.maxScrollExtent <=
              scrollNotification.metrics.pixels) {
            context.read<ChatCubit>().getMessages(
              page: state.messages.currentPage + 1,
            );
          }
        }

        return false;
      },
      onRefresh: () async {
        return;
      },
      child: state.isLoading
          ? ListView.builder(
              itemCount: 15,
              reverse: true,
              itemBuilder: (context, index) {
                final isAdmin = math.Random().nextBool();

                return Column(
                  children: [
                    _SlideUpFadeTransition(
                      child: _CustomShimmerEffect(
                        isLoading: true,
                        effectType: _ShimmerEffectType.leaf,
                        child: Builder(
                          builder: (context) {
                            final contentType = math.Random().nextBool()
                                ? _ContentType.text
                                : _ContentType.photo;
                            final String content = contentType.isText
                                ? _RandomLoremIpsum.generate()
                                : '';
                            return _ChatBubble(
                              config: state.config,
                              isAdmin: !isAdmin,
                              message: _MessageModel.initial.copyWith(
                                contentType: contentType,
                                content: Message(content: content),
                              ),
                              showDate: false,
                              showSenderName: isAdmin,
                              showPeerAvatar: true,
                              date: '',
                              messageStyle: widget.messageStyle,
                            );
                          },
                        ),
                      ),
                    ),
                    SizedBox(height: index == 0 ? 70 : 0),
                  ],
                );
              },
            )
          : state.messages.messages.isEmpty && state.failure.isNotEmpty
          // The first page didn't load (after one retry): say so, with Retry,
          // instead of an empty conversation.
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _AppTexts.messagesLoadFailed,
                    style: widget.messageStyle.dateSeparatorTextStyle,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => context.read<ChatCubit>().reloadMessages(),
                    child: Text(_AppTexts.retry),
                  ),
                ],
              ),
            )
          : ValueListenableBuilder<double>(
              valueListenable:
                  widget.bottomPaddingNotifier ?? ValueNotifier<double>(0.0),
              builder: (context, bottomPadding, _) {
                final topPadding = widget.hasAppBar
                    ? (MediaQuery.paddingOf(context).top + 72.0)
                    : 8.0;

                return ListView.builder(
                  controller: widget.listScrollController,
                  reverse: true,
                  // Scrolling the messages puts the keyboard away.
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.only(
                    bottom: bottomPadding + 8,
                    top: topPadding,
                  ),
                  physics: const AlwaysScrollableScrollPhysics(),
                  itemCount: state.messages.messages.length,
                  itemBuilder: (context, index) {
                    final message = state.messages.messages[index];
                    // Never reached the server: offer Retry / Delete.
                    final failed =
                        message.isLocal &&
                        message.status == MessageStatus.error;
                    final DateTime dateTime =
                        DateTime.tryParse(message.date) ?? DateTime.now();

                    final nextMessage =
                        index + 1 < state.messages.messages.length
                        ? state.messages.messages[index + 1]
                        : null;

                    final showDate = _DateUtility.shouldShowDate(
                      dateTime,
                      DateTime.tryParse(nextMessage?.date ?? ''),
                    );
                    final bool showSenderName =
                        message.isFromPeer &&
                            !(nextMessage?.isFromPeer ?? false) ||
                        !(nextMessage?.senderName == message.senderName);
                    final previousMessage = index - 1 >= 0
                        ? state.messages.messages[index - 1]
                        : null;

                    final isCurrentFromPeer = message.isFromPeer;
                    final isPreviousFromPeer =
                        previousMessage?.isFromPeer ?? false;

                    final showPeerAvatar =
                        isCurrentFromPeer && !isPreviousFromPeer ||
                        message.senderName != previousMessage?.senderName;

                    final date = _DateUtility.getFormattedDateAndMonth(
                      dateTime,
                    );

                    return Column(
                      key: ValueKey(
                        !message.isLocal
                            ? 'msg_id_${message.id}'
                            : 'msg_key_${message.key}',
                      ),
                      children: [
                        _AnimatedVisibleVertical(
                          visible:
                              state.messages.messages.length - 1 == index &&
                              state.isLoadMore &&
                              !state.isLoading &&
                              state.messages.hasNextPage,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(4.0),
                              child: SizedBox(
                                width: 36,
                                height: 36,
                                child: _CircularLoading(
                                  color: widget
                                      .messageStyle
                                      .clientMessageBackgroundColor,
                                ),
                              ),
                            ),
                          ),
                        ),
                        AnimatedContainer(
                          key: message.isLocal ? null : _keyOf(message.id),
                          duration: const Duration(milliseconds: 250),
                          padding: EdgeInsets.zero,
                          // Where a tapped quote led: lit up for a moment.
                          color: _highlightedId == message.id
                              ? Colors.white.withValues(alpha: 0.12)
                              : Colors.transparent,
                          child: VisibilityDetector(
                            key: Key('${message.id}'),
                            onVisibilityChanged: (info) {
                              final percentage = info.visibleFraction * 100;

                              if (message.isRead ||
                                  percentage != 100 ||
                                  !message.isFromPeer)
                                return;

                              // One signal for all of them (see markAsRead).
                              context.read<ChatCubit>()
                                ..markAsRead()
                                ..markMessageAsRead(message.id);
                            },
                            child: _SwipeToReply(
                              enabled:
                                  widget.onReply != null && !message.isLocal,
                              onReply: () => widget.onReply?.call(message),
                              onLongPress: !message.isLocal
                                  ? () => widget.onLongPress?.call(message)
                                  : failed
                                  ? () => _showFailedMessageActions(
                                      context,
                                      message,
                                    )
                                  : null,
                              child: GestureDetector(
                                onTap: failed
                                    ? () => _showFailedMessageActions(
                                        context,
                                        message,
                                      )
                                    : null,
                                child: _ChatBubble(
                                  isAdmin: message.isFromPeer,
                                  message: message,
                                  config: state.config,
                                  showDate: showDate,
                                  showSenderName: showSenderName,
                                  showPeerAvatar: showPeerAvatar,
                                  date: date,
                                  messageStyle: widget.messageStyle,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
    ),
  );
}

/// Xabarni o'ngga surib javob berish (Telegram/WhatsApp uslubi). Gorizontal
/// suring: chegaradan o'tsa - javob rejimi yoqiladi. Vertikal scroll ta'sir
/// qilmaydi (faqat gorizontal drag ushlanadi).
class _SwipeToReply extends StatefulWidget {
  const _SwipeToReply({
    required this.child,
    required this.onReply,
    this.onLongPress,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback onReply;
  final VoidCallback? onLongPress;
  final bool enabled;

  @override
  State<_SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<_SwipeToReply> {
  static const double _maxDrag = 80;
  static const double _threshold = 52;

  double _dx = 0;
  bool _triggered = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      // No swipe (e.g. a message not sent yet), but a long press still works:
      // it was dropped here, so long-pressing a failed message did nothing.
      final onLongPress = widget.onLongPress;
      if (onLongPress == null) return widget.child;
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onLongPress: onLongPress,
        child: widget.child,
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: widget.onLongPress,
      onHorizontalDragUpdate: (details) {
        setState(() {
          _dx = (_dx + details.delta.dx).clamp(0.0, _maxDrag);
          if (_dx >= _threshold && !_triggered) {
            _triggered = true;
            HapticFeedback.selectionClick();
          }
        });
      },
      onHorizontalDragEnd: (_) {
        if (_dx >= _threshold) widget.onReply();
        setState(() {
          _dx = 0;
          _triggered = false;
        });
      },
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          Positioned(
            left: 16,
            child: Opacity(
              opacity: (_dx / _threshold).clamp(0.0, 1.0),
              child: const Icon(Icons.reply, color: Colors.white),
            ),
          ),
          Transform.translate(
            offset: Offset(_dx, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// Serverga yetmagan xabar uchun: qayta yuborish yoki o'chirish.
///
/// Matnli xabar o'sha kalit bilan qayta yuboriladi (server dublikat
/// saqlamaydi); fayl esa qaytadan yuklab yuboriladi.
Future<void> _showFailedMessageActions(
  BuildContext context,
  _MessageModel message,
) async {
  final cubit = context.read<ChatCubit>();
  final action = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: _chatSheetColor,
    shape: _chatSheetShape,
    builder: (sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.refresh, color: Colors.white),
            title: Text(
              _AppTexts.retry,
              style: const TextStyle(color: Colors.white),
            ),
            onTap: () => Navigator.pop(sheetContext, 'retry'),
          ),
          ListTile(
            leading: const Icon(
              Icons.delete_outline,
              color: _chatDestructiveColor,
            ),
            title: Text(
              _AppTexts.delete,
              style: const TextStyle(color: _chatDestructiveColor),
            ),
            onTap: () => Navigator.pop(sheetContext, 'delete'),
          ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  if (action == 'delete') {
    cubit.removeLocalMessage(message.key);
    return;
  }
  // Only text is ever sent, so only text can be waiting for a retry.
  await cubit.retryTextMessage(message);
}

/// Gives a quote inside a message ([_QuotedReply]) the way to bring its
/// original into view.
class _ReplyJumpScope extends InheritedWidget {
  const _ReplyJumpScope({required this.onJump, required super.child});

  final Future<void> Function(String messageId) onJump;

  static Future<void> Function(String messageId)? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_ReplyJumpScope>()?.onJump;

  @override
  bool updateShouldNotify(_ReplyJumpScope oldWidget) => false;
}
