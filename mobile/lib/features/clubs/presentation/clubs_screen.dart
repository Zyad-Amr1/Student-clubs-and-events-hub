import 'package:campusconnect/core/input_text.dart';

import 'dart:async';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/app/routes.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/core/club_categories.dart';
import 'package:campusconnect/features/clubs/presentation/club_details_screen.dart';
import 'package:campusconnect/shared/widgets/club_cover_photo.dart';
import 'package:campusconnect/shared/widgets/club_logo.dart';
import 'package:material_ui/material_ui.dart';

class ClubsScreen extends StatefulWidget {
  const ClubsScreen({super.key});

  @override
  State<ClubsScreen> createState() => _ClubsScreenState();
}

class _ClubsScreenState extends State<ClubsScreen> {
  final List<CampusClub> _clubs = [];
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final _categoryController = TextEditingController();
  Timer? _debounce;
  int _generation = 0;
  int _page = 1;
  int _total = 0;
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(reset: true));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _searchFocus.dispose();
    _categoryController.dispose();
    super.dispose();
  }

  bool get _filtered =>
      _searchController.text.trim().isNotEmpty ||
      _categoryController.text.trim().isNotEmpty;

  void _criteriaChanged() {
    _debounce?.cancel();
    _generation++;
    if (_searchController.text.length > 120) {
      setState(() {
        _searchError = 'Search cannot exceed 120 characters.';
        _loading = false;
        _loadingMore = false;
        _clubs.clear();
        _total = 0;
        _page = 1;
      });
      return;
    }
    setState(() {
      _searchError = null;
      _loading = true;
    });
    _debounce = Timer(
      const Duration(milliseconds: 250),
      () => _load(reset: true),
    );
  }

  void _clearFilters() {
    _searchController.clear();
    _categoryController.clear();
    _load(reset: true);
  }

  void _selectCategory(String? category) {
    _categoryController.text = category ?? '';
    FocusScope.of(context).unfocus();
    _criteriaChanged();
  }

  Future<void> _load({bool reset = false}) async {
    if (!mounted) return;
    if (reset) {
      _debounce?.cancel();
      _generation++;
      setState(() {
        _clubs.clear();
        _total = 0;
        _page = 1;
        _loading = true;
        _loadingMore = false;
        _error = null;
        _searchError = null;
      });
    } else {
      if (_loadingMore || _clubs.length >= _total) return;
      setState(() {
        _loadingMore = true;
        _error = null;
      });
    }
    final generation = _generation;
    final page = _page;
    final search = _searchController.text;
    final category = _categoryController.text;
    try {
      final session = StudentSessionScope.of(context);
      final result = await session.authenticated(
        (token) => session.api.clubs(
          token,
          page: page,
          search: search,
          category: category,
        ),
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _clubs.addAll(result.clubs);
        _total = result.total;
        _page++;
      });
    } on ApiFailure catch (error) {
      if (!mounted || generation != _generation) return;
      if (error.statusCode == 401) {
        Navigator.of(
          context,
        ).pushNamedAndRemoveUntil(AppRoutes.authentication, (route) => false);
        return;
      }
      setState(() => _error = error.message);
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _error = 'Could not load clubs. Please retry.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = StudentSessionScope.of(context);
    final categories = <String>[...clubDiscoveryCategories];
    for (final club in _clubs) {
      final label = displayClubCategory(club.category);
      if (!categories.contains(label)) categories.add(label);
    }
    if (!session.signedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('Clubs')),
        body: Center(
          child: FilledButton(
            onPressed: () => Navigator.of(context).pushNamedAndRemoveUntil(
              AppRoutes.authentication,
              (route) => false,
            ),
            child: const Text('Sign in to browse clubs'),
          ),
        ),
      );
    }
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    final bannerHeight = keyboardOpen ? 128.0 : 170.0;
    return Scaffold(
      backgroundColor: CampusColors.canvas,
      body: SafeArea(
        top: false,
        child: NestedScrollView(
          headerSliverBuilder: (context, innerBoxIsScrolled) => [
            SliverAppBar(
              pinned: true,
              backgroundColor: Colors.white,
              foregroundColor: CampusColors.ink,
              title: const CampusBrandLockup(logoSize: 30, fontSize: 16),
              bottom: const PreferredSize(
                preferredSize: Size.fromHeight(1),
                child: Divider(height: 1, color: CampusColors.line),
              ),
            ),
          ],
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: SizedBox(
                    height: bannerHeight,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: CampusColors.gradient,
                          ),
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Color(0xD1371266),
                                Color(0x8C471B76),
                                Color(0x543B126F),
                              ],
                              begin: Alignment.centerLeft,
                              end: Alignment.centerRight,
                            ),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.all(keyboardOpen ? 10 : 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Explore Clubs',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: keyboardOpen ? 17 : 20,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (!keyboardOpen) ...[
                                const SizedBox(height: 3),
                                const Text(
                                  'Find a community that feels like yours.',
                                  style: TextStyle(
                                    color: Color(0xFFF1E8FA),
                                    fontSize: 12,
                                  ),
                                ),
                                const Spacer(),
                              ] else
                                const SizedBox(height: 3),
                              TextField(
                                inputFormatters: humanTextFormatters,
                                key: const ValueKey('club-search'),
                                controller: _searchController,
                                focusNode: _searchFocus,
                                onChanged: (_) => _criteriaChanged(),
                                style: const TextStyle(
                                  color: CampusColors.ink,
                                  fontSize: 14,
                                ),
                                decoration: InputDecoration(
                                  isDense: true,
                                  filled: true,
                                  fillColor: Colors.white,
                                  hintText: 'Search clubs',
                                  prefixIcon: const Icon(Icons.search_rounded),
                                  prefixIconConstraints:
                                      const BoxConstraints.tightFor(
                                        width: 44,
                                        height: 44,
                                      ),
                                  suffixIcon: _searchController.text.isNotEmpty
                                      ? IconButton(
                                          tooltip: 'Clear search',
                                          icon: const Icon(
                                            Icons.clear,
                                            size: 18,
                                          ),
                                          onPressed: () {
                                            _searchController.clear();
                                            _criteriaChanged();
                                          },
                                        )
                                      : null,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: keyboardOpen ? 6 : 10,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(14),
                                    borderSide: BorderSide.none,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    _categoryChip(
                      'All',
                      selected: _categoryController.text.isEmpty,
                      onSelected: () => _selectCategory(null),
                    ),
                    for (final category in categories)
                      _categoryChip(
                        category,
                        selected: _categoryController.text == category,
                        onSelected: () => _selectCategory(category),
                      ),
                  ],
                ),
              ),
              if (_searchError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _searchError!,
                      style: const TextStyle(color: CampusColors.redFg),
                    ),
                  ),
                ),
              if (_filtered)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: TextButton.icon(
                      onPressed: _clearFilters,
                      icon: const Icon(Icons.close_rounded, size: 16),
                      label: const Text('Clear filters'),
                    ),
                  ),
                ),
              if (!_loading && _clubs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 2),
                  child: Row(
                    children: [
                      Text(
                        '$_total ${_total == 1 ? 'club' : 'clubs'}',
                        style: const TextStyle(
                          color: CampusColors.ink,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                        ),
                      ),
                      const Spacer(),
                      if (_error == null && _clubs.length < _total)
                        TextButton(
                          key: const ValueKey('load-more-clubs'),
                          onPressed: _loadingMore ? null : () => _load(),
                          style: TextButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          child: Text(
                            _loadingMore ? 'Loading...' : 'Load more',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _error != null && _clubs.isEmpty
                    ? _MessageState(
                        message: _error!,
                        onRetry: () => _load(reset: true),
                        actionLabel: 'Retry',
                      )
                    : _clubs.isEmpty
                    ? _MessageState(
                        message: _filtered
                            ? 'No clubs match your search and category.'
                            : 'No approved active clubs are available yet.',
                        onRetry: _filtered
                            ? _clearFilters
                            : () => _load(reset: true),
                        actionLabel: _filtered ? 'Clear filters' : 'Refresh',
                      )
                    : RefreshIndicator(
                        onRefresh: () => _load(reset: true),
                        child: ListView(
                          key: const ValueKey('club-list'),
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          children: [
                            GridView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              gridDelegate:
                                  const SliverGridDelegateWithMaxCrossAxisExtent(
                                    maxCrossAxisExtent: 220,
                                    mainAxisExtent: 252,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                  ),
                              itemCount: _clubs.length,
                              itemBuilder: (context, index) {
                                final club = _clubs[index];
                                return _ClubCard(
                                  key: ValueKey('club-${club.id}'),
                                  club: club,
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          ClubDetailsScreen(club: club),
                                    ),
                                  ),
                                );
                              },
                            ),
                            if (_error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: CampusFeedback(
                                  _error!,
                                  icon: Icons.error_outline,
                                  retry: () => _load(),
                                  retryLabel: 'Retry',
                                ),
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _categoryChip(
    String label, {
    required bool selected,
    required VoidCallback onSelected,
  }) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      key: ValueKey(
        'category-chip-${label.toLowerCase().replaceAll(' ', '-')}',
      ),
      label: Text(label),
      selected: selected,
      onSelected: (_) => onSelected(),
      selectedColor: CampusColors.purple,
      labelStyle: TextStyle(
        color: selected ? Colors.white : CampusColors.purple,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
      backgroundColor: Colors.white,
      side: BorderSide(
        color: selected ? CampusColors.purple : CampusColors.line,
      ),
      visualDensity: VisualDensity.compact,
      showCheckmark: false,
    ),
  );
}

class _ClubCard extends StatelessWidget {
  const _ClubCard({required this.club, required this.onTap, super.key});

  final CampusClub club;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 104,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: ClubCoverPhoto(
                    category: club.category,
                    clubName: club.name,
                    height: 104,
                  ),
                ),
                Positioned(
                  left: 12,
                  bottom: -18,
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: CampusColors.line),
                    ),
                    child: ClubLogo(
                      name: club.name,
                      source: club.logoUrl,
                      size: 42,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 24, 12, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    club.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CampusColors.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    displayClubCategory(club.category),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CampusColors.purple,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Expanded(
                    child: Text(
                      club.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: CampusColors.inkMuted,
                        fontSize: 11,
                        height: 1.2,
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'View club',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: CampusColors.purple,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        color: CampusColors.purple,
                        size: 16,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _MessageState extends StatelessWidget {
  const _MessageState({
    required this.message,
    required this.onRetry,
    this.actionLabel = 'Refresh',
  });

  final String message;
  final VoidCallback onRetry;
  final String actionLabel;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: CampusColors.lavender,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.explore_outlined,
              size: 40,
              color: CampusColors.purple,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: CampusColors.inkMuted, fontSize: 15),
          ),
          const SizedBox(height: 16),
          OutlinedButton(
            key: const ValueKey('retry-clubs'),
            onPressed: onRetry,
            child: Text(actionLabel),
          ),
        ],
      ),
    ),
  );
}
