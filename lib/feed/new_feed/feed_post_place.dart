import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:treepnet/feed/post/widgets/post_wishlist.dart';
import 'package:treepnet/map/geo_regions.dart';

/// Where the post was put, under its author's name on Home (as Instagram
/// puts it; see FeedGlobeMode.placeUnderName): the place's country and
/// city (the region), in the app's language — "Uzbekistan, Tashkent". Read
/// from the post's pin on its author's travel map (the one their globe
/// shows: kept, not fetched twice) and the map data; until both are in (or
/// out at sea), the post's region as saved. Nothing when there is no place.
/// A wish (`PostBlock.isWish`) has the wishlist mark before it, its place
/// read from its own pin on the phone.
class FeedPostPlace extends StatefulWidget {
  const FeedPostPlace({required this.block, super.key});

  final PostBlock block;

  @override
  State<FeedPostPlace> createState() => _FeedPostPlaceState();
}

class _FeedPostPlaceState extends State<FeedPostPlace> {
  /// The author's travel map (the post's pin is in it); none yet.
  TravelMap? _map;

  /// A wish's own pin (none on the travel map); none yet, or a post.
  TravelPin? _wish;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant FeedPostPlace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block.author.id != widget.block.author.id ||
        oldWidget.block.id != widget.block.id) {
      _map = null;
      _wish = null;
      _load();
    }
  }

  void _load() {
    unawaited(widget.block.isWish ? _loadWish() : _loadMap());
    final geo = GeoRegions.instance;
    if (!geo.isLoaded) {
      unawaited(
        geo.load().then((_) {
          if (mounted) setState(() {});
        }, onError: (Object _) {}),
      );
    }
  }

  Future<void> _loadMap() async {
    final author = widget.block.author.id;
    TravelMap? map;
    try {
      map = await context.read<PostsRepository>().travelMapOf(userId: author);
    } catch (_) {
      // None: the region as saved.
      return;
    }
    if (!mounted || widget.block.author.id != author) return;
    setState(() => _map = map);
  }

  Future<void> _loadWish() async {
    final id = widget.block.id;
    TravelPin? pin;
    try {
      pin = await context.read<PostsRepository>().wishPinOf(postId: id);
    } catch (_) {
      // None: the region as saved.
      return;
    }
    if (!mounted || widget.block.id != id) return;
    setState(() => _wish = pin);
  }

  String _line(BuildContext context) {
    final block = widget.block;
    final lang = Localizations.localeOf(context).languageCode;
    final pin = block.isWish ? _wish : _map?.pinOf(block.id);
    final geo = GeoRegions.instance;
    final region = pin != null && geo.isLoaded
        ? geo.regionAt(pin.lng, pin.lat)
        : null;
    // No region to read (the map data not in yet, or out at sea): the post's
    // region as it was saved.
    if (region == null) return block.location?.trim() ?? '';
    final country = region.localizedCountryName(lang).trim();
    final city = region.localizedDisplayName(lang).trim();
    return [
      if (country.isNotEmpty) country,
      if (city.isNotEmpty && city.toLowerCase() != country.toLowerCase()) city,
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final line = _line(context);
    if (line.isEmpty) return const SizedBox.shrink();
    final style = context.bodySmall;
    final text = Text(
      line,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (!widget.block.isWish) return text;
    // A wish: the wishlist mark before its place.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        KeyedSubtree(
          key: const ValueKey('feedPostWishMark'),
          child: wishlistIcon(
            context,
            on: false,
            size: (style?.fontSize ?? 12) + 2,
            color: style?.color,
          ),
        ),
        const Gap.h(AppSpacing.xs),
        Flexible(child: text),
      ],
    );
  }
}
