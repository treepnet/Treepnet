import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/map.dart';
import 'package:treepnet/map/region_search.dart';
import 'package:user_repository/user_repository.dart';

/// The last onboarding step: mark the places you've already been, so the travel
/// map — the app's whole point — is coloured in from day one instead of staying
/// blank until the first post.
///
/// Two ways to pick: tap regions straight on the map, or search one by name —
/// picking a result also flies the map there, so the two ways never disagree.
///
/// Saving is best-effort: if it fails the user still gets into the app rather
/// than being stuck behind a broken step.
class VisitedRegionsPage extends StatefulWidget {
  const VisitedRegionsPage({super.key});

  @override
  State<VisitedRegionsPage> createState() => _VisitedRegionsPageState();
}

class _VisitedRegionsPageState extends State<VisitedRegionsPage> {
  final _selected = <String>{};
  LatLngBounds? _focus;
  int _focusToken = 0;

  /// Captured once: a future recreated per build would reset the map. Made
  /// again only by Retry, after a failed load.
  late Future<void> _geoReady = GeoRegions.instance.load();
  bool _saving = false;

  /// The opening view: Central Asia framed, with the surrounding countries
  /// still on screen. Opening on a single province was far too tight.
  static final _centralAsia = LatLngBounds(
    const LatLng(33, 46),
    const LatLng(49, 85),
  );

  /// Camera box around a single region. The padding is a small fraction of the
  /// region — a fixed or generous margin made big regions (Karakalpakstan,
  /// say) frame so wide that picking one zoomed the map *out*.
  LatLngBounds? _boundsOf(String iso) {
    final b = GeoRegions.instance.regionByIso(iso)?.lngLatBounds;
    if (b == null) return null;
    final padLng = (b.width * 0.3).clamp(0.12, 2.0);
    final padLat = (b.height * 0.3).clamp(0.12, 2.0);
    return LatLngBounds(
      LatLng((b.top - padLat).clamp(-85, 85), (b.left - padLng).clamp(-180, 180)),
      LatLng(
        (b.bottom + padLat).clamp(-85, 85),
        (b.right + padLng).clamp(-180, 180),
      ),
    );
  }

  /// A tap on the globe marks a region, or unmarks a marked one.
  void _toggle(String iso) => setState(() {
    if (!_selected.remove(iso)) _selected.add(iso);
  });

  /// A search result marks the place (never unmarks it: searching a region
  /// already tapped, to check it, silently took it off) and flies there.
  void _pickFromSearch(String iso) => setState(() {
    _selected.add(iso);
    _focus = _boundsOf(iso);
    _focusToken++;
  });

  Future<void> _finish() async {
    if (_saving) return;
    setState(() => _saving = true);
    final users = context.read<UserRepository>();
    final userId = context.read<AppBloc>().state.user.id;
    try {
      if (_selected.isNotEmpty) {
        await users.setVisitedRegions(userId: userId, regionIsos: _selected);
      }
    } catch (_) {
      // Marking places is a nice-to-have; never block getting into the app.
    }
    try {
      await users.completeOnboarding();
    } catch (_) {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return TreepNetAmbientBackground(
      child: AppScaffold(
        backgroundColor: AppColors.transparent,
        body: SafeArea(
          child: FutureBuilder<void>(
            future: _geoReady,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return LoadFailed(
                  onRetry: () => setState(
                    () => _geoReady = GeoRegions.instance.load(),
                  ),
                );
              }
              // The first frame needs a camera box too, not just after a tap.
              _focus ??= _centralAsia;
              return _buildBody(context);
            },
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final counts = {for (final iso in _selected) iso: 1};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.md,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.visitedTitle,
                style: context.displayMedium?.copyWith(
                  color: AppColors.white,
                  fontWeight: AppFontWeight.bold,
                ),
              ),
              const Gap.v(AppSpacing.xxs),
              Text(
                context.l10n.visitedSubtitle,
                style: context.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),

        // The map is the main surface: tap any region to mark it and watch it
        // colour in immediately.
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              0,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.md),
              child: GlobeView(
                visitedCounts: counts,
                tapAnyRegion: true,
                viewerId: context.read<AppBloc>().state.user.id,
                focusBounds: _focus,
                focusToken: _focusToken,
                borderRadius: AppSpacing.md,
                onTargetTap: (target) => _toggle(target.region.iso),
              ),
            ),
          ),
        ),

        // Search: type a region or country, tap a result to mark it and fly
        // the map there.
        _RegionSearch(
          selected: _selected,
          onPicked: _pickFromSearch,
        ),

        Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: _WideButton(
            label: _selected.isEmpty
                ? context.l10n.onboardingSkipText
                : '${context.l10n.visitedStartText} (${_selected.length})',
            busy: _saving,
            onTap: _finish,
          ),
        ),
      ],
    );
  }
}

/// Region search over the whole admin-1 index: type a name, tap a result to
/// mark it (and fly the map there). Matches the start of any word of a region's
/// or its country's name in English, Russian or Uzbek, like the place picker
/// (see region_search.dart); results are shown in the app's language. They sit
/// above the field since it lives near the bottom of the screen.
class _RegionSearch extends StatefulWidget {
  const _RegionSearch({required this.selected, required this.onPicked});

  /// The regions marked already: their results carry a tick.
  final Set<String> selected;
  final ValueChanged<String> onPicked;

  @override
  State<_RegionSearch> createState() => _RegionSearchState();
}

class _RegionSearchState extends State<_RegionSearch> {
  final _controller = TextEditingController();
  List<GeoRegion> _results = const [];

  static const _maxResults = 8;

  @override
  void initState() {
    super.initState();
    unawaited(prepareRegionSearch());
  }

  void _onChanged(String raw) {
    final query = normalizeSearch(raw);
    if (query.isEmpty) {
      setState(() => _results = const []);
      return;
    }
    setState(() => _results = searchRegions(query, limit: _maxResults));
  }

  void _pick(GeoRegion region) {
    widget.onPicked(region.iso);
    _controller.clear();
    setState(() => _results = const []);
    FocusScope.of(context).unfocus();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = Localizations.localeOf(context).languageCode;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_results.isNotEmpty)
          Container(
            constraints: const BoxConstraints(maxHeight: 220),
            margin: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
            decoration: BoxDecoration(
              color: AppColors.inputSpace,
              borderRadius: BorderRadius.circular(10),
            ),
            // Its own see-through Material: the grey under the results hid
            // a tap's ripple, which a ListTile draws on the Material under
            // it, and Flutter (3.50 on) reports that in debug builds.
            child: Material(
              type: MaterialType.transparency,
              child: ListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: _results.length,
                itemBuilder: (context, i) {
                  final region = _results[i];
                  return ListTile(
                    dense: true,
                    onTap: () => _pick(region),
                    title: Text(
                      region.localizedDisplayName(lang),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppColors.white),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          region.localizedCountryName(lang),
                          style: const TextStyle(
                            color: AppColors.grey,
                            fontSize: 12,
                          ),
                        ),
                        if (widget.selected.contains(region.iso)) ...[
                          const Gap.h(AppSpacing.sm),
                          const Icon(
                            Icons.check_rounded,
                            color: AppColors.white,
                            size: 18,
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.sm,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: TextField(
            controller: _controller,
            onChanged: _onChanged,
            style: const TextStyle(color: AppColors.white),
            decoration: InputDecoration(
              hintText: context.l10n.searchText,
              hintStyle: const TextStyle(color: AppColors.grey),
              prefixIcon: const Icon(Icons.search, color: AppColors.grey),
              filled: true,
              fillColor: AppColors.inputSpace,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _WideButton extends StatelessWidget {
  const _WideButton({
    required this.label,
    required this.busy,
    required this.onTap,
  });

  final String label;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: Tappable.scaled(
        onTap: busy ? null : onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          decoration: BoxDecoration(
            color: AppColors.white,
            borderRadius: BorderRadius.circular(AppSpacing.md),
          ),
          child: Center(
            child: busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    label,
                    style: context.labelLarge?.copyWith(
                      color: AppColors.black,
                      fontWeight: AppFontWeight.semiBold,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
