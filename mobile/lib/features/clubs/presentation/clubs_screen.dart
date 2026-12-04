import 'package:campusconnect/core/input_text.dart';

import 'dart:async';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/app/routes.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/features/clubs/presentation/club_details_screen.dart';
import 'package:campusconnect/shared/widgets/club_logo.dart';
import 'package:campusconnect/features/clubs/presentation/club_requests_screen.dart';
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
    setState(() => _loading = true);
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
              title: const Text(
                'Explore Clubs',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
              actions: [
                IconButton.filledTonal(
                  key: const ValueKey('clubs-request-new-club'),
                  tooltip: 'Request a new club',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const ClubRequestsScreen(openNewRequest: true),
                    ),
                  ),
                  style: IconButton.styleFrom(
                    foregroundColor: CampusColors.purple,
                    backgroundColor: CampusColors.lavender,
                    minimumSize: const Size.square(48),
                  ),
                  icon: const Icon(Icons.add_rounded),
                ),
                const SizedBox(width: 8),
              ],
              bottom: const PreferredSize(
                preferredSize: Size.fromHeight(1),
                child: Divider(height: 1, color: CampusColors.line),
              ),
            ),
          ],
          body: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        inputFormatters: humanTextFormatters,
                        key: const ValueKey('club-search'),
                        controller: _searchController,
                        focusNode: _searchFocus,
                        onChanged: (_) => _criteriaChanged(),
                        maxLength: 120,
                        decoration: InputDecoration(
                          hintText: 'Search clubs by name',
                          prefixIcon: const Icon(Icons.search_rounded),
                          counterText: '',
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.clear, size: 18),
                                  onPressed: () {
                                    _searchController.clear();
                                    _criteriaChanged();
                                  },
                                )
                              : null,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Filter by category',
                      child: OutlinedButton.icon(
                        key: const ValueKey('club-category-filter'),
                        onPressed: () => _showFilterSheet(context),
                        icon: const Icon(Icons.tune_rounded, size: 18),
                        label: const Text('Category'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          backgroundColor: _categoryController.text.isEmpty
                              ? Colors.white
                              : CampusColors.lavender,
                          side: BorderSide(
                            color: _categoryController.text.isEmpty
                                ? CampusColors.line
                                : CampusColors.purple,
                          ),
                        ),
                      ),
                    ),
                  ],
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
                                    mainAxisExtent: 208,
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

  void _showFilterSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          24,
          24,
          24,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Filter by Category',
              style: TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 18,
                color: CampusColors.ink,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              inputFormatters: humanTextFormatters,
              key: const ValueKey('club-category-filter-sheet'),
              controller: _categoryController,
              maxLength: 80,
              onChanged: (_) => _criteriaChanged(),
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Category',
                prefixIcon: Icon(Icons.filter_list),
                counterText: '',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Apply filter'),
            ),
          ],
        ),
      ),
    );
  }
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
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: ClubLogo(name: club.name, source: club.logoUrl, size: 68),
            ),
            const SizedBox(height: 10),
            Text(
              club.name,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: CampusColors.ink,
                fontWeight: FontWeight.w700,
                fontSize: 14,
                height: 1.15,
              ),
            ),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    club.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: CampusColors.purple,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: CampusColors.purple,
                  size: 20,
                ),
              ],
            ),
          ],
        ),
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
