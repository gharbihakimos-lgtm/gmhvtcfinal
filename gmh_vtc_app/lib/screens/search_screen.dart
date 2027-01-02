import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme/app_theme.dart';
import '../models/place.dart';
import '../services/geocoding_service.dart';
import '../utils/address_utils.dart';
import '../services/database_service.dart';

class SearchScreen extends StatefulWidget {
  final bool isDestination;
  final String? title;

  const SearchScreen({super.key, required this.isDestination, this.title});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  List<Place> _results = [];
  bool _isSearching = false;
  Timer? _debounce;

  final User? _user = FirebaseAuth.instance.currentUser;
  Map<String, dynamic> _favorites = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
    _loadFavorites();
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    _debounce?.cancel();
    GeocodingService.resetSessionToken();
    super.dispose();
  }

  Future<void> _loadFavorites() async {
    if (_user != null) {
      final favs = await DatabaseService().getFavoriteAddresses(_user.uid);
      if (mounted) {
        setState(() => _favorites = favs);
      }
    }
  }

  void _onSearchChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 500), () async {
      if (query.length < 3) {
        if (mounted) setState(() => _results = []);
        return;
      }

      if (mounted) setState(() => _isSearching = true);
      final results = await GeocodingService.searchAddress(query);
      if (mounted) {
        setState(() {
          _results = results;
          _isSearching = false;
        });
      }
    });
  }

  Future<void> _submitSearch() async {
    final query = _controller.text.trim();
    if (query.length < 3) return;
    _debounce?.cancel();
    setState(() => _isSearching = true);
    final results = await GeocodingService.searchAddress(query);
    if (!mounted || _controller.text.trim() != query) return;
    setState(() {
      _results = results;
      _isSearching = false;
    });
    if (results.isNotEmpty) {
      final resolved = await GeocodingService.resolvePlace(results.first);
      if (mounted && resolved != null) Navigator.pop(context, resolved);
    }
  }

  void _showSearchAndSaveFavoriteDialog(String type, String title) {
    final searchCtrl = TextEditingController();
    List<Place> searchResults = [];
    bool isSearching = false;
    Timer? debounce;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            void runSearch(String query) {
              debounce?.cancel();
              debounce = Timer(const Duration(milliseconds: 500), () async {
                if (query.length < 3) return;
                setDialogState(() => isSearching = true);
                final results = await GeocodingService.searchAddress(query);
                setDialogState(() {
                  searchResults = results;
                  isSearching = false;
                });
              });
            }

            return AlertDialog(
              backgroundColor: context.surface,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppTheme.radiusLg)),
              title: Text('Enregistrer $title',
                  style: TextStyle(
                      color: context.textPrimary, fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextField(
                        controller: searchCtrl,
                        onChanged: runSearch,
                        style: TextStyle(color: context.textPrimary),
                        decoration: InputDecoration(
                          hintText: 'Rechercher l\'adresse...',
                          hintStyle: TextStyle(color: context.textSecondary),
                          prefixIcon:
                              Icon(Icons.search, color: context.primary),
                          enabledBorder: UnderlineInputBorder(
                              borderSide: BorderSide(color: context.divider)),
                          focusedBorder: UnderlineInputBorder(
                              borderSide: BorderSide(color: context.primary)),
                        ),
                      ),
                      if (isSearching)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child:
                              LinearProgressIndicator(color: context.primary),
                        ),
                      const SizedBox(height: 12),
                      searchResults.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                  'Recherchez et sélectionnez une adresse.',
                                  style: TextStyle(
                                      color: context.textSecondary,
                                      fontSize: 12)),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: searchResults.length,
                              itemBuilder: (context, index) {
                                final place = searchResults[index];
                                final placeParts = place.displayName.split(',');
                                final placeTitle = placeParts.isNotEmpty
                                    ? placeParts[0].trim()
                                    : place.displayName;
                                final placeSubtitle = placeParts.length > 1
                                    ? placeParts.sublist(1).join(',').trim()
                                    : '';
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.place_rounded,
                                      color: context.primary),
                                  title: Text(placeTitle,
                                      style: TextStyle(
                                          color: context.textPrimary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold)),
                                  subtitle: placeSubtitle.isNotEmpty
                                      ? Text(placeSubtitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              color: context.textSecondary,
                                              fontSize: 11))
                                      : null,
                                  onTap: () async {
                                    if (_user != null) {
                                      final placeData = {
                                        'displayName': place.shortName,
                                        'address': place.address,
                                        'lat': place.lat,
                                        'lng': place.lng,
                                      };
                                      await DatabaseService()
                                          .saveFavoriteAddress(
                                              _user.uid, type, placeData);
                                      await _loadFavorites();
                                      if (context.mounted)
                                        Navigator.pop(context);
                                    }
                                  },
                                );
                              },
                            ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Annuler',
                      style: TextStyle(
                          color: context.textSecondary,
                          fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showAddCustomFavoriteDialog() {
    final nameCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: context.surface,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppTheme.radiusLg)),
          title: Text('Ajouter un raccourci',
              style: TextStyle(
                  color: context.textPrimary, fontWeight: FontWeight.bold)),
          content: TextField(
            controller: nameCtrl,
            style: TextStyle(color: context.textPrimary),
            decoration: InputDecoration(
              labelText: 'Nom du raccourci (ex: Sport, Gare)',
              labelStyle: TextStyle(color: context.textSecondary),
              focusedBorder: UnderlineInputBorder(
                  borderSide: BorderSide(color: context.primary)),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Annuler',
                  style: TextStyle(color: context.textSecondary)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: context.primary),
              onPressed: () {
                final name = nameCtrl.text.trim();
                if (name.isNotEmpty) {
                  Navigator.pop(context);
                  _showSearchAndSaveFavoriteDialog(name, name);
                }
              },
              child: const Text('Suivant',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFavoriteItem({
    required String type,
    required String title,
    required IconData icon,
    required Color color,
  }) {
    final hasFav = _favorites.containsKey(type);
    final fav = _favorites[type];
    final address =
        hasFav ? fav['address'] as String : 'Aucune adresse enregistrée';
    final dispName = hasFav ? fav['displayName'] as String : title;

    return Container(
      decoration: BoxDecoration(
        color: context.surface,
        borderRadius: BorderRadius.circular(AppTheme.radiusLg),
        border: Border.all(color: context.divider),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(context.isDark ? 30 : 5),
            blurRadius: 10,
          ),
        ],
      ),
      child: ListTile(
        onTap: () {
          if (hasFav) {
            final formatted = AddressUtils.formatAddress(address.isNotEmpty ? address : dispName);
            final place = Place(
              displayName: formatted,
              address: formatted,
              lat: double.parse(fav['lat'].toString()),
              lng: double.parse(fav['lng'].toString()),
            );
            Navigator.pop(context, place);
            HapticFeedback.selectionClick();
          } else {
            _showSearchAndSaveFavoriteDialog(type, title);
          }
        },
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: color.withAlpha(20),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        title: Text(
          dispName,
          style: TextStyle(
            color: context.textPrimary,
            fontWeight: FontWeight.bold,
            fontSize: 14,
          ),
        ),
        subtitle: Text(
          address,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: context.textSecondary,
            fontSize: 12,
          ),
        ),
        trailing: hasFav
            ? IconButton(
                icon: const Icon(Icons.delete_outline,
                    color: Colors.redAccent, size: 18),
                onPressed: () async {
                  if (_user != null) {
                    setState(() {
                      _favorites.remove(type);
                    });
                    await FirebaseFirestore.instance
                        .collection('users')
                        .doc(_user.uid)
                        .update({
                      'favoriteAddresses.$type': FieldValue.delete(),
                    });
                  }
                },
              )
            : Icon(Icons.add, color: context.primary, size: 18),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topPadding = MediaQuery.of(context).padding.top;

    return Scaffold(
      backgroundColor: context.bg,
      body: Column(
        children: [
          // ═══ HEADER ═══
          Container(
            padding: EdgeInsets.fromLTRB(8, topPadding + 8, 16, 16),
            decoration: BoxDecoration(
              color: context.surface,
              border: Border(
                bottom: BorderSide(color: context.divider, width: 0.5),
              ),
            ),
            child: Column(
              children: [
                // Back button + title
                Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.arrow_back_rounded,
                          color: context.textPrimary),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      widget.title ??
                          (widget.isDestination
                              ? 'Destination'
                              : 'Point de départ'),
                      style: TextStyle(
                        fontSize: 18,
                        color: context.textPrimary,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Search field
                Container(
                  decoration: BoxDecoration(
                    color: context.isDark
                        ? Colors.black26
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                    border: Border.all(
                      color: context.primary.withAlpha(50),
                    ),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 14),
                      Icon(
                        widget.isDestination
                            ? Icons.place_rounded
                            : Icons.trip_origin,
                        color: widget.isDestination
                            ? context.primary
                            : AppTheme.success,
                        size: 20,
                      ),
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          focusNode: _focusNode,
                          onChanged: _onSearchChanged,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _submitSearch(),
                          style: TextStyle(
                            color: context.textPrimary,
                            fontSize: 15,
                          ),
                          decoration: InputDecoration(
                            hintText: widget.isDestination
                                ? 'Rechercher une adresse...'
                                : 'D\'où partez-vous ?',
                            hintStyle: TextStyle(
                                color: context.textSecondary.withAlpha(150)),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 14),
                          ),
                        ),
                      ),
                      if (_controller.text.isNotEmpty)
                        GestureDetector(
                          onTap: () {
                            _controller.clear();
                            setState(() => _results = []);
                          },
                          child: Container(
                            margin: const EdgeInsets.only(right: 8),
                            width: 28,
                            height: 28,
                            decoration: BoxDecoration(
                              color: context.divider,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(Icons.close,
                                color: context.textSecondary, size: 16),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // ═══ LOADING ═══
          if (_isSearching)
            LinearProgressIndicator(
              backgroundColor: Colors.transparent,
              valueColor: AlwaysStoppedAnimation<Color>(context.primary),
              minHeight: 2,
            ),

          // ═══ RESULTS ═══
          Expanded(
            child: _controller.text.isEmpty
                ? _buildEmptyState(context)
                : (_results.isEmpty
                    ? _buildNoResultsState(context)
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        itemCount: _results.length,
                        itemBuilder: (context, index) {
                          final place = _results[index];
                          return _buildPlaceItem(context, place, index);
                        },
                      )),
          ),
        ],
      ),
    );
  }

  Widget _buildNoResultsState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: context.divider.withAlpha(50),
              borderRadius: BorderRadius.circular(AppTheme.radiusXl),
            ),
            child: Icon(
              Icons.location_off,
              size: 36,
              color: context.textSecondary.withAlpha(80),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Aucun résultat trouvé',
            style: TextStyle(
              color: context.textSecondary,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Essayez une autre recherche',
            style: TextStyle(
              color: context.textSecondary.withAlpha(150),
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Mes Adresses Favorites'.toUpperCase(),
            style: TextStyle(
              color: context.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 16),

          // Home favorite
          _buildFavoriteItem(
            type: 'home',
            title: 'Maison',
            icon: Icons.home_rounded,
            color: context.primary,
          ),
          const SizedBox(height: 12),

          // Work favorite
          _buildFavoriteItem(
            type: 'work',
            title: 'Travail',
            icon: Icons.work_rounded,
            color: Colors.blueAccent,
          ),
          const SizedBox(height: 12),

          // Custom favorites
          ..._favorites.keys.where((k) => k != 'home' && k != 'work').map((k) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _buildFavoriteItem(
                type: k,
                title: k,
                icon: Icons.star_rounded,
                color: Colors.amber,
              ),
            );
          }),

          const SizedBox(height: 8),

          // Add custom favorite button
          GestureDetector(
            onTap: _showAddCustomFavoriteDialog,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: context.surface,
                borderRadius: BorderRadius.circular(AppTheme.radiusMd),
                border: Border.all(color: context.primary.withAlpha(50)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.add_circle_outline,
                      color: context.primary, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Ajouter un autre raccourci',
                    style: TextStyle(
                      color: context.primary,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceItem(BuildContext context, Place place, int index) {
    final parts = place.displayName.split(',');
    final title = parts.isNotEmpty ? parts[0].trim() : place.displayName;
    final subtitle = parts.length > 1 ? parts.sublist(1).join(',').trim() : '';

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: 200 + (index * 50)),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, 20 * (1 - value)),
            child: child,
          ),
        );
      },
      child: InkWell(
        onTap: () async {
          HapticFeedback.selectionClick();
          final resolved = await GeocodingService.resolvePlace(place);
          if (context.mounted && resolved != null) {
            Navigator.pop(context, resolved);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: context.surface,
              borderRadius: BorderRadius.circular(AppTheme.radiusMd),
              border: Border.all(color: context.divider, width: 0.5),
            ),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: context.primary.withAlpha(20),
                    borderRadius: BorderRadius.circular(AppTheme.radiusSm),
                  ),
                  child: Icon(Icons.place_rounded,
                      color: context.primary, size: 20),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: context.textPrimary,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (subtitle.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            subtitle,
                            style: TextStyle(
                              color: context.textSecondary,
                              fontSize: 12,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.north_west_rounded,
                    color: context.textSecondary.withAlpha(150), size: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
