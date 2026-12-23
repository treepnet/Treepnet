import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:flutter/foundation.dart' show setEquals, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:treepnet/stories/widgets/user_stories_avatar.dart';
import 'package:messenger_chat/messenger_chat.dart';
import 'package:treepnet/app/bloc/app_bloc.dart';
import 'package:treepnet/chat/chat_session.dart';
import 'package:treepnet/chat/chat_share_ref.dart';
import 'package:treepnet/chat/chat_theme.dart';
import 'package:treepnet/chat/open_chat.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/navigation/tab_reselect.dart';
import 'package:treepnet/settings/view/referral_badge.dart';
import 'package:search_repository/search_repository.dart';
import 'package:user_repository/user_repository.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';

/// The chat inbox — two tabs matching the app design:
///   • Type  ("Написать") — people to start a new chat with (follows +
///     suggestions), searchable.
///   • Chats ("Чаты")     — existing conversations, searchable.
class ChatInboxPage extends StatefulWidget {
  const ChatInboxPage({super.key});

  @override
  State<ChatInboxPage> createState() => _ChatInboxPageState();
}

class _ChatInboxPageState extends State<ChatInboxPage> {
  final _pageController = PageController(initialPage: 1);
  final _searchController = TextEditingController();
  int _tab = 1; // 0 = Type, 1 = Chats
  String _query = '';
  Future<void>? _bootstrap;

  @override
  void initState() {
    super.initState();
    _bootstrap = _start();
  }

  Future<void> _start() async {
    final me = context.read<AppBloc>().state.user;
    final repo = context.read<UserRepository>();
    await ChatSession.instance.ensureStarted(
      myUuid: me.id,
      myName: await currentChatName(repo, me),
      myAvatarUrl: me.hasAvatar ? me.avatarUrl : null,
    );
  }

  @override
  void dispose() {
    _pageController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _goToTab(int tab) {
    setState(() => _tab = tab);
    // The PageView may not be attached yet (a fast tab tap during the first
    // layout); animateToPage on a controller with no clients throws
    // "Bad state: No element". Animate when attached, else jump on the next
    // frame once the PageView has laid out.
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        tab,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeInOut,
      );
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) {
          _pageController.jumpToPage(tab);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = context.select((AppBloc bloc) => bloc.state.user.id);

    return Scaffold(
      backgroundColor: ChatTheme.background,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => FocusScope.of(context).unfocus(),
        child: SafeArea(
          bottom: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ChatInboxTabs(currentTab: _tab, onChanged: _goToTab),
              _SearchField(
                controller: _searchController,
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
              ),
              Expanded(
                child: FutureBuilder<void>(
                  future: _bootstrap,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(
                        child: CircularProgressIndicator(
                          color: ChatTheme.accent,
                        ),
                      );
                    }
                    return PageView(
                      controller: _pageController,
                      onPageChanged: (page) => setState(() => _tab = page),
                      children: [
                        _TypeList(query: _query, userId: userId),
                        _ChatsList(
                          query: _query,
                          onStartChat: () => _goToTab(0),
                          start: _start,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The "Написать" / "Чаты" header tabs; opened over another page, the back
/// arrow on their left.
@visibleForTesting
class ChatInboxTabs extends StatelessWidget {
  const ChatInboxTabs({
    required this.currentTab,
    required this.onChanged,
    super.key,
  });

  final int currentTab;
  final ValueSetter<int> onChanged;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 46,
    child: Stack(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _Tab(
              label: context.l10n.chatsTypeTabText,
              isActive: currentTab == 0,
              onTap: () => onChanged(0),
            ),
            const Gap.h(AppSpacing.xxlg),
            _Tab(
              label: context.l10n.chatsTabText,
              isActive: currentTab == 1,
              onTap: () => onChanged(1),
            ),
          ],
        ),
        // Opened over the page it came from (from Home's or the profile's
        // chat button): back there, the arrow Notifications has, where an
        // app bar puts it.
        if (ModalRoute.of(context)?.canPop ?? false)
          Positioned(
            left: AppSpacing.xs,
            top: 0,
            bottom: 0,
            child: Center(
              child: IconButton(
                key: const ValueKey('chatInboxBack'),
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () => Navigator.of(context).maybePop(),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  final String label;
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tappable(
    onTap: onTap,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: context.titleMedium?.copyWith(
            fontSize: 18,
            fontWeight: AppFontWeight.semiBold,
            color: isActive ? AppColors.white : AppColors.textSecondary,
          ),
        ),
        const Gap.v(AppSpacing.xs),
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 2,
          width: isActive ? 48 : 0,
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ],
    ),
  );
}

/// Rounded search box, matching the app's other search inputs.
class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpacing.md,
      AppSpacing.sm,
      AppSpacing.md,
      AppSpacing.sm,
    ),
    child: Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm + AppSpacing.xxs,
      ),
      decoration: BoxDecoration(
        color: AppColors.inputSpace,
        borderRadius: BorderRadius.circular(AppSpacing.md),
      ),
      child: Row(
        children: [
          Assets.icons.searchLined.svg(
            width: AppSize.iconSizeSmall,
            height: AppSize.iconSizeSmall,
            colorFilter: const ColorFilter.mode(
              AppColors.white,
              BlendMode.srcIn,
            ),
          ),
          const Gap.h(AppSpacing.sm),
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              style: context.bodyMedium?.copyWith(color: AppColors.white),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: context.l10n.searchText,
                hintStyle: context.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// "Type" tab: follows + suggestions you haven't chatted with yet. Tapping one
/// starts a conversation.
class _TypeList extends StatefulWidget {
  const _TypeList({required this.userId, required this.query});

  final String userId;
  final String query;

  @override
  State<_TypeList> createState() => _TypeListState();
}

class _TypeListState extends State<_TypeList> {
  /// A page of search results: it was 8 and nothing more.
  static const _searchPage = 30;

  List<User>? _users;
  bool _hasMore = false;
  bool _loadingMore = false;

  /// Bumped per query: a page that comes back for an older one is dropped.
  int _generation = 0;
  Timer? _debounce;

  /// Chat list events: someone just messaged drops off the suggestions.
  StreamSubscription<ChatListEvent>? _chatEvents;

  /// Back to the top when the Chat tab is tapped again.
  final _scroll = ScrollController();
  StreamSubscription<int>? _reselect;

  @override
  void initState() {
    super.initState();
    _reselect = TabReselect.scrollToTopOn(3, () => _scroll);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(_TypeList oldWidget) {
    super.didUpdateWidget(oldWidget);
    // When the user types in the inbox search, re-run the load. A non-empty
    // query does a REAL (server-first) user search across ALL accounts — not a
    // client-side filter of the pre-loaded follows/suggestions, which could
    // never surface someone you don't follow (why handles like "rakhimrb" were
    // unfindable here). Debounced so typing doesn't fire a query per keystroke.
    if (oldWidget.query != widget.query) {
      // The spinner at once, not after the pause: the old list (the
      // suggestions, or the last query's results) stayed up until then and
      // read as the results. A page still on its way for it is dropped.
      _generation++;
      _users = null;
      _hasMore = false;
      _loadingMore = false;
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 300), () {
        if (mounted) unawaited(_load());
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _chatEvents?.cancel();
    _reselect?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Rebuilds on chat list changes (once the session has a list), so the
  /// suggestions leave out whoever was just messaged.
  void _listenForChats() {
    if (_chatEvents != null) return;
    final transport = ChatSession.instance.listTransportIfAny;
    if (transport == null) return;
    _chatEvents = transport.events.listen((_) {
      if (mounted) setState(() {});
    });
  }

  /// The first page for the current query: search results, or follows and
  /// suggestions with no query.
  Future<void> _load() async {
    final generation = ++_generation;
    // Back to the spinner for the new query (nothing to reset on the first
    // load, run from initState, where setState isn't allowed).
    if (_users != null || _loadingMore) {
      setState(() {
        _users = null;
        _hasMore = false;
        _loadingMore = false;
      });
    }
    final query = widget.query;
    List<User> users;
    var hasMore = false;
    try {
      if (query.isNotEmpty) {
        users = await _search(query, offset: 0);
        hasMore = users.length >= _searchPage;
      } else {
        users = await _suggestions();
      }
    } catch (_) {
      users = const [];
    }
    if (!mounted || generation != _generation) return;
    _listenForChats();
    setState(() {
      _users = users;
      _hasMore = hasMore;
    });
  }

  /// The next page of search results, under the shown ones.
  Future<void> _loadMore() async {
    final shown = _users;
    final query = widget.query;
    if (shown == null || !_hasMore || _loadingMore || query.isEmpty) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    List<User> page;
    try {
      page = await _search(query, offset: shown.length);
    } catch (_) {
      page = const [];
    }
    if (!mounted || generation != _generation) return;
    final ids = {for (final user in shown) user.id};
    setState(() {
      _users = [...shown, ...page.where((user) => !ids.contains(user.id))];
      _hasMore = page.length >= _searchPage;
      _loadingMore = false;
    });
  }

  /// Real search across every account (server-first; see SearchRepository),
  /// so you can start a chat with anyone, not just your follows/suggestions.
  Future<List<User>> _search(String query, {required int offset}) async {
    final results = await context.read<SearchRepository>().searchUsers(
      query: query,
      limit: _searchPage,
      offset: offset,
    );
    return results
        .where((u) => u.id != widget.userId && !u.isAnonymous)
        .toList();
  }

  /// Empty query: the quick "start a chat" list — follows + suggestions.
  /// Cap followings: getFollowings with no limit fetches EVERY following (one
  /// profile query each), so a user who follows hundreds would load hundreds
  /// and render an unbounded list on inbox open. 50 keeps it fast and bounded.
  Future<List<User>> _suggestions() async {
    final repo = context.read<UserRepository>();
    final followings = await repo.getFollowings(
      userId: widget.userId,
      limit: 50,
    );
    final suggested = await repo.suggestedUsers();
    final seen = <String>{};
    final all = <User>[];
    for (final u in [...followings, ...suggested]) {
      if (u.id == widget.userId || u.isAnonymous) continue;
      if (seen.add(u.id)) all.add(u);
    }
    return all;
  }

  @override
  Widget build(BuildContext context) {
    final loaded = _users;
    if (loaded == null) {
      return const Center(
        child: SizedBox(
          height: 22,
          width: 22,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: ChatTheme.accent,
          ),
        ),
      );
    }
    // The suggestions leave out people already messaged (opened but not
    // written to stays). A search shows everyone it finds: hiding them left a
    // common name with nobody, and tapping one opens the chat you have.
    final searching = widget.query.isNotEmpty;
    final existing = searching
        ? const <String>{}
        : ChatSession.instance.listTransportIfAny?.messagedPeerUuids ??
              const <String>{};
    final users = loaded.where((u) => !existing.contains(u.id)).toList();

    if (users.isEmpty) {
      return Center(
        child: Text(
          context.l10n.noOneToMessageText,
          style: context.bodyMedium?.copyWith(color: AppColors.textSecondary),
        ),
      );
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 400) unawaited(_loadMore());
        return false;
      },
      child: ListView.separated(
        controller: _scroll,
        // The last row ends above the floating bottom bar (in its tab) or
        // the home indicator (opened over the app, no bar).
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          NavBarInset.of(context) + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: users.length + (_loadingMore ? 1 : 0),
        separatorBuilder: (_, __) => Divider(
          height: 1,
          color: AppColors.borderOutline.withValues(alpha: 0.4),
        ),
        itemBuilder: (context, index) {
          if (index == users.length) {
            return const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Center(
                child: SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: ChatTheme.accent,
                  ),
                ),
              ),
            );
          }
          final user = users[index];
          return _PersonRow(
            avatarUrl: user.avatarUrl,
            author: user,
            title: user.displayUsername,
            onTap: () => openChat(
              context,
              peerUuid: user.id,
              peerName: user.displayUsername,
              peerAvatarUrl: user.hasAvatar ? user.avatarUrl : null,
            ),
          );
        },
      ),
    );
  }
}

/// "Chats" tab: existing conversations from the shared list transport, filtered
/// by the search query and kept live via the transport's events.
class _ChatsList extends StatefulWidget {
  const _ChatsList({
    required this.query,
    required this.start,
    this.onStartChat,
  });

  final String query;

  /// Starts the chat session — again after it failed (e.g. opened offline).
  final Future<void> Function() start;

  /// Jumps to the "Type" tab from the empty-state button.
  final VoidCallback? onStartChat;

  @override
  State<_ChatsList> createState() => _ChatsListState();
}

class _ChatsListState extends State<_ChatsList> {
  final Map<String, ChatConversation> _map = {};

  /// Chats shown from the saved inbox until the server's first page comes.
  final Set<String> _fromCache = {};
  StreamSubscription<ChatListEvent>? _sub;
  bool _loading = true;

  /// Back to the top when the Chat tab is tapped again.
  final _scroll = ScrollController();
  StreamSubscription<int>? _reselect;
  Object? _error;

  /// Tries again on its own while loading has failed (5 s, 10 s, 20 s, then
  /// every 30 s), so chats come back once the connection does.
  Timer? _retryTimer;
  int _retries = 0;

  /// The list loads [_pageSize] conversations at a time; scrolling near the
  /// end loads the next page while there are more.
  static const _pageSize = 50;
  int _nextPage = 2;
  bool _hasMore = false;
  bool _loadingMore = false;

  /// Everyone I blocked or who blocked me. The chat backend doesn't know about
  /// blocks, so their conversations are hidden here (opening one is already
  /// refused in `openChatWithUser`).
  Set<String> _blocked = const {};
  StreamSubscription<Set<String>>? _blockedSub;

  /// Every listed peer's live app profile (username, avatar), from ONE query.
  /// Each row used to open its own, created in build, so any message, read
  /// or presence event re-created the queries of the whole list.
  Map<String, User> _profiles = const {};
  Set<String> _profileIds = const {};
  StreamSubscription<Map<String, User>>? _profilesSub;

  /// Re-subscribes only when the set of peers changes.
  void _watchProfiles() {
    // IfAny: while signing out the list transport goes before the session
    // stops (isStarted is still true), and listTransport threw a null check.
    final transport = ChatSession.instance.listTransportIfAny;
    if (transport == null) return;
    final ids = <String>{};
    for (final c in _map.values) {
      final uuid = transport.peerUuidOf(c.id);
      if (uuid != null && uuid.isNotEmpty) ids.add(uuid);
    }
    if (setEquals(ids, _profileIds)) return;
    _profileIds = ids;
    unawaited(_profilesSub?.cancel());
    _profilesSub = ids.isEmpty
        ? null
        : context.read<UserRepository>().profilesOf(ids: ids.toList()).listen((
            profiles,
          ) {
            if (mounted) setState(() => _profiles = profiles);
          });
  }

  @override
  void initState() {
    super.initState();
    final me = context.read<AppBloc>().state.user.id;
    _blockedSub = context
        .read<UserRepository>()
        .blockedPeersOf(userId: me)
        .listen((peers) {
          if (mounted) setState(() => _blocked = peers);
        });
    ChatSession.instance.restarts.addListener(_onSessionRestarted);
    _reselect = TabReselect.scrollToTopOn(3, () => _scroll);
    _bind();
  }

  /// The session started again by itself: listen to the new connection.
  void _onSessionRestarted() {
    if (mounted) unawaited(_bind());
  }

  Future<void> _bind() async {
    _retryTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    _error = null;
    // Opened offline, the session never started; start it now.
    if (!ChatSession.instance.isStarted) {
      try {
        await widget.start();
      } catch (_) {}
    }
    if (!mounted) return;
    if (!ChatSession.instance.isStarted) {
      setState(() {
        _loading = false;
        _error = 'not-started';
      });
      _retryLater();
      return;
    }
    // Gone already when the session is closing (see _watchProfiles).
    final transport = ChatSession.instance.listTransportIfAny;
    if (transport == null) return;
    _sub = transport.events.listen(_onEvent);
    // The chats saved on the phone show at once — offline too — and the
    // network's answer below replaces them.
    if (_map.isEmpty) {
      final saved = await transport.cachedConversations();
      if (!mounted) return;
      if (saved.isNotEmpty) {
        setState(() {
          for (final c in saved) {
            if (_map.containsKey(c.id)) continue;
            _map[c.id] = c;
            _fromCache.add(c.id);
          }
          _loading = false;
        });
        _watchProfiles();
      }
    }
    try {
      await transport.connect();
      final page = await transport.loadConversations(page: 1, size: _pageSize);
      for (final c in page.conversations) {
        _map[c.id] = c;
      }
      // A saved chat the server doesn't list any more (deleted) leaves the
      // list; one only pushed to a later page comes back with it.
      final listed = {for (final c in page.conversations) c.id};
      _map.removeWhere(
        (id, _) => _fromCache.contains(id) && !listed.contains(id),
      );
      _fromCache.clear();
      _nextPage = 2;
      _hasMore = page.hasMore;
      _retries = 0;
      if (mounted) _watchProfiles();
    } catch (e) {
      _error = e;
      _retryLater();
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadMore() async {
    // Gone already when the session is closing (see _watchProfiles).
    final transport = ChatSession.instance.listTransportIfAny;
    if (_loadingMore || !_hasMore || transport == null) return;
    setState(() => _loadingMore = true);
    try {
      final page = await transport.loadConversations(
        page: _nextPage,
        size: _pageSize,
      );
      if (!mounted) return;
      setState(() {
        for (final c in page.conversations) {
          _map[c.id] = c;
        }
        _nextPage++;
        _hasMore = page.hasMore;
      });
      _watchProfiles();
    } catch (_) {
      // The next scroll to the end tries again.
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  /// Whether [c] matches the search: by the name the row shows (the peer's
  /// live username) as well as the one the chat saved.
  bool _matches(ChatConversation c) {
    final query = widget.query;
    if (query.isEmpty) return true;
    final uuid = ChatSession.instance.listTransportIfAny?.peerUuidOf(c.id);
    final profile = uuid == null ? null : _profiles[uuid];
    return [
      c.peer.name,
      profile?.username,
      profile?.fullName,
    ].any((name) => name != null && name.toLowerCase().contains(query));
  }

  void _retryLater() {
    if (!mounted) return;
    final delay = Duration(seconds: _retries >= 3 ? 30 : 5 << _retries);
    _retries++;
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () {
      if (mounted && _error != null) unawaited(_bind());
    });
  }

  void _onEvent(ChatListEvent event) {
    if (!mounted) return;
    switch (event) {
      case ChatConversationUpserted(:final conversation):
        setState(() => _map[conversation.id] = conversation);
        _watchProfiles();
      case ChatConversationRemoved(:final conversationId):
        setState(() => _map.remove(conversationId));
        _watchProfiles();
      // The list doesn't show presence: keep it for the chat header when a
      // conversation is opened, without rebuilding the list.
      case ChatPeerPresenceChanged(
        :final peerId,
        :final isOnline,
        :final lastSeen,
      ):
        for (final c in _map.values.toList(growable: false)) {
          if (c.peer.id != peerId) continue;
          _map[c.id] = c.copyWith(
            peer: c.peer.copyWith(isOnline: isOnline, lastSeen: lastSeen),
          );
        }
      case ChatListConnectionChanged():
        break;
    }
  }

  @override
  void dispose() {
    ChatSession.instance.restarts.removeListener(_onSessionRestarted);
    _reselect?.cancel();
    _scroll.dispose();
    _retryTimer?.cancel();
    unawaited(_sub?.cancel());
    unawaited(_blockedSub?.cancel());
    unawaited(_profilesSub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: ChatTheme.accent),
      );
    }

    if (_error != null && _map.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.l10n.chatsLoadFailedText,
              style: context.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const Gap.v(AppSpacing.sm),
            TextButton(
              onPressed: () {
                _retries = 0;
                setState(() {
                  _loading = true;
                  _error = null;
                });
                _bind();
              },
              child: Text(context.l10n.retryText),
            ),
          ],
        ),
      );
    }

    final conversations =
        _map.values
            // Only conversations with an actual message — a freshly opened but
            // empty one stays out of Chats until something is written. (It
            // used to test for preview text, which hid every chat whose last
            // message was a photo, voice message, video, file or deleted.)
            .where((c) => c.lastMessageId != null)
            // The peer's app uuid (the conversation's own peer id is the
            // chat backend's).
            .where(
              (c) => !_blocked.contains(
                ChatSession.instance.listTransportIfAny?.peerUuidOf(c.id),
              ),
            )
            .where(_matches)
            .toList()
          ..sort((a, b) {
            final at = a.lastMessageAt;
            final bt = b.lastMessageAt;
            if (at == null && bt == null) return 0;
            if (at == null) return 1;
            if (bt == null) return -1;
            return bt.compareTo(at);
          });

    if (conversations.isEmpty) {
      return _ChatsEmpty(onStartChat: widget.onStartChat);
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.metrics.extentAfter < 600) unawaited(_loadMore());
        return false;
      },
      child: ListView.separated(
        controller: _scroll,
        // The last row ends above the floating bottom bar (in its tab) or
        // the home indicator (opened over the app, no bar).
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          0,
          AppSpacing.md,
          NavBarInset.of(context) + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: conversations.length + (_loadingMore ? 1 : 0),
        separatorBuilder: (_, __) => Divider(
          height: 1,
          color: AppColors.borderOutline.withValues(alpha: 0.4),
        ),
        itemBuilder: (context, index) {
          if (index == conversations.length) {
            return const Padding(
              padding: EdgeInsets.all(AppSpacing.md),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          final conversation = conversations[index];
          final peerUuid = ChatSession.instance.listTransportIfAny?.peerUuidOf(
            conversation.id,
          );
          return _ConversationTile(
            conversation: conversation,
            peerUuid: peerUuid,
            profile: peerUuid == null ? null : _profiles[peerUuid],
          );
        },
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    this.peerUuid,
    this.profile,
  });

  final ChatConversation conversation;

  /// The peer's app-side id, when known.
  final String? peerUuid;

  /// The peer's live app profile, from the list's shared query.
  final User? profile;

  String _preview(BuildContext context) {
    final l10n = context.l10n;
    if (conversation.lastMessageDeleted) {
      return l10n.chatMessageDeletedPreviewText;
    }
    final last = conversation.lastMessage;
    if (last.isNotEmpty) return sharedContentPreview(last, l10n) ?? last;
    return switch (conversation.lastMessageKind) {
      ChatMessageKind.photo => '📷 ${l10n.chatPhotoPreviewText}',
      ChatMessageKind.video => '🎬 ${l10n.chatVideoPreviewText}',
      ChatMessageKind.voice => '🎤 ${l10n.chatVoicePreviewText}',
      ChatMessageKind.file => '📎 ${l10n.chatFilePreviewText}',
      ChatMessageKind.text => '',
    };
  }

  String _time(BuildContext context, DateTime? utc) => utc == null
      ? ''
      : chatListTime(utc, yesterday: context.l10n.yesterdayText);

  /// Long-press → confirm → delete the conversation for the user only (the
  /// peer keeps it; it comes back here with their next message).
  Future<void> _confirmDelete(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final couldNotDelete = context.l10n.couldNotDeleteChatText;
    // The app's own confirmation, as in the chat's menu.
    final confirmed = await context.showConfirmationDialog(
      title: context.l10n.deleteChatText,
      content: context.l10n.chatDeleteConfirmationText,
      yesText: context.l10n.deleteText,
      noText: context.l10n.cancelText,
    );
    if (confirmed != true || !ChatSession.instance.isStarted) return;
    try {
      await ChatSession.instance.listTransport.deleteConversation(
        conversation.id,
      );
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(couldNotDelete)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final uuid = peerUuid;
    if (uuid == null || uuid.isEmpty) {
      return _row(
        context,
        peerUuid: null,
        name: conversation.peer.name,
        avatarUrl: conversation.peer.avatarUrl,
      );
    }
    // Prefer the peer's LIVE app profile (username/avatar) over the name the
    // chat backend cached on the conversation row — that copy goes stale after
    // the peer changes their username or avatar.
    final profile = this.profile;
    final name = (profile != null && profile.displayUsername != 'Unknown')
        ? profile.displayUsername
        : conversation.peer.name;
    final avatarUrl = (profile != null && profile.hasAvatar)
        ? profile.avatarUrl
        : conversation.peer.avatarUrl;
    return _row(context, peerUuid: uuid, name: name, avatarUrl: avatarUrl);
  }

  Widget _row(
    BuildContext context, {
    required String? peerUuid,
    required String name,
    required String? avatarUrl,
  }) {
    final unread = conversation.unreadCount;
    final preview = _preview(context);

    // The story ring needs the peer's app uuid (the ChatUser carries only the
    // backend id).
    final author = (peerUuid != null && peerUuid.isNotEmpty)
        ? User(id: peerUuid, username: name, avatarUrl: avatarUrl)
        : null;

    return _PersonRow(
      avatarUrl: avatarUrl,
      author: author,
      title: name,
      subtitle: preview.isEmpty ? null : preview,
      onTap: () => openConversationScreen(
        context,
        conversationId: conversation.id,
        peer: conversation.peer.copyWith(name: name, avatarUrl: avatarUrl),
      ),
      onLongPress: () => _confirmDelete(context),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (unread > 0)
            Container(
              constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              // A pill, so "99+" fits; one digit still makes a circle.
              decoration: BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.circular(11),
              ),
              alignment: Alignment.center,
              child: Text(
                unread > 99 ? '99+' : '$unread',
                style: context.labelSmall?.copyWith(
                  color: AppColors.black,
                  fontWeight: AppFontWeight.bold,
                ),
              ),
            )
          else
            const SizedBox(height: 22),
          const Gap.v(AppSpacing.xs),
          Text(
            _time(context, conversation.lastMessageAt),
            style: context.labelSmall?.copyWith(color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// The empty "Chats" state — a large chat glyph, a title and a button that
/// jumps to the "Type" tab (matching the old chat design).
class _ChatsEmpty extends StatelessWidget {
  const _ChatsEmpty({this.onStartChat});

  final VoidCallback? onStartChat;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Transform.flip(
              flipX: true,
              child: Assets.icons.chatCircle.svg(
                height: 86,
                width: 86,
                colorFilter: const ColorFilter.mode(
                  AppColors.white,
                  BlendMode.srcIn,
                ),
              ),
            ),
            const Gap.v(AppSpacing.sm),
            Text(
              context.l10n.noChatsText,
              style: context.headlineLarge?.copyWith(
                fontWeight: AppFontWeight.semiBold,
                color: AppColors.white,
              ),
            ),
            if (onStartChat != null) ...[
              const Gap.v(AppSpacing.md),
              Tappable.scaled(
                onTap: onStartChat,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xlg,
                    vertical: AppSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF414141),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    context.l10n.startChatText,
                    style: context.labelLarge?.copyWith(
                      color: AppColors.white,
                      fontWeight: AppFontWeight.semiBold,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A single inbox row (person or conversation), laid out with an explicit
/// [Row] instead of [ListTile].
///
/// [ListTile] measures its own intrinsic width and asserts when a `leading`
/// widget ends up as wide as the tile — which is exactly what happened inside
/// the swipeable [PageView] on some Android devices, blanking the whole page.
/// A plain Row with a fixed-size avatar and an [Expanded] text column is
/// immune to that and always lays out against the width it is given.
class _PersonRow extends StatelessWidget {
  const _PersonRow({
    required this.avatarUrl,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
    this.onLongPress,
    this.author,
  });

  final String? avatarUrl;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Widget? trailing;
  final VoidCallback? onLongPress;

  /// When set, the avatar shows the app-wide story ring for this user. The
  /// avatar itself stays non-interactive (wrapped in [IgnorePointer]) so the
  /// row's own tap — opening the chat — still wins.
  final User? author;

  @override
  Widget build(BuildContext context) {
    return Tappable(
      onTap: onTap,
      onLongPress: onLongPress,
      backgroundColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              height: 44,
              child: author != null
                  ? UserStoriesAvatar(
                      author: author!,
                      isLarge: false,
                      radius: 20,
                      withAdaptiveBorder: false,
                      // Only the WHITE (unseen) ring in chat — no grey "seen"
                      // ring.
                      enableInactiveBorder: false,
                      // Tapping the avatar opens an unseen story; with no
                      // (unseen) story it falls through to opening the chat,
                      // same as tapping the rest of the row.
                      onAvatarTap: (_) => onTap(),
                    )
                  : UserProfileAvatar(
                      avatarUrl: avatarUrl,
                      isLarge: false,
                      radius: 22,
                      enableBorder: false,
                    ),
            ),
            const Gap.h(AppSpacing.md),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context.bodyLarge?.copyWith(
                            fontWeight: AppFontWeight.semiBold,
                          ),
                        ),
                      ),
                      // The checkmark, as beside every other name in the app.
                      if (author != null) ...[
                        const Gap.h(AppSpacing.xs),
                        TravelTierBadge(userId: author!.id),
                      ],
                    ],
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const Gap.v(AppSpacing.xxs),
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const Gap.h(AppSpacing.sm), trailing!],
          ],
        ),
      ),
    );
  }
}

/// The inbox's time for a chat's last message, by the phone's clock: the time
/// today, "Yesterday", then "12.10" — and "12.10.25" from another year, so an
/// old chat no longer reads like one from this year. Same rules as the
/// thread's "last seen".
@visibleForTesting
String chatListTime(DateTime utc, {required String yesterday, DateTime? now}) {
  final dt = utc.toLocal();
  final today = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final day = DateTime(dt.year, dt.month, dt.day);
  if (day == DateTime(today.year, today.month, today.day)) {
    return '${two(dt.hour)}:${two(dt.minute)}';
  }
  if (day == DateTime(today.year, today.month, today.day - 1)) return yesterday;
  final date = '${two(dt.day)}.${two(dt.month)}';
  return dt.year == today.year ? date : '$date.${two(dt.year % 100)}';
}
