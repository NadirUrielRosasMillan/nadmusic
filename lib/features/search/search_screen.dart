import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/metadata_store.dart';
import '../../models/track.dart';
import '../common/track_cover_image.dart';
import '../player/player_controller.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.api});

  final MusicApi? api;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final MusicApi _api = widget.api ?? MusicApi();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;

  List<Track> _searchResults = [];
  bool _loading = false;
  String? _error;
  String _query = '';

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _query = value.trim();
    if (_query.isEmpty) {
      setState(() {
        _searchResults = [];
        _loading = false;
        _error = null;
      });
      return;
    }

    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      setState(() {
        _loading = true;
        _error = null;
      });

      try {
        var results = await _api.fetchTracks(search: _query);
        if (results.isEmpty) {
          final allTracks = await _api.fetchTracks();
          final needle = _query.toLowerCase();
          results = allTracks.where((raw) {
            final t = trackMetadataStore.displayTrack(raw);
            return t.title.toLowerCase().contains(needle) ||
                t.artist.toLowerCase().contains(needle) ||
                t.album.toLowerCase().contains(needle);
          }).toList();
        }
        if (widget.api == null && results.isNotEmpty) {
          trackMetadataStore.resolveTracksInBackground(results);
        }
        if (!mounted) return;
        setState(() {
          _searchResults = results;
          _loading = false;
        });
      } catch (err) {
        if (!mounted) return;
        setState(() {
          _error = err.toString();
          _loading = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Buscar'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: isDark ? Colors.grey.shade900 : Colors.grey.shade200,
                borderRadius: BorderRadius.circular(12),
              ),
              child: TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  icon: const Icon(Icons.search, color: Colors.grey),
                  hintText: 'Artistas, canciones, álbumes...',
                  border: InputBorder.none,
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 20),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        )
                      : null,
                ),
                onChanged: _onSearchChanged,
              ),
            ),
          ),
          Expanded(
            child: _buildSearchBody(theme),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(_error!, textAlign: TextAlign.center),
        ),
      );
    }

    if (_query.isNotEmpty && _searchResults.isEmpty) {
      return Center(
        child: Text('No se encontraron resultados para "$_query".'),
      );
    }

    if (_query.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Explorar categorías',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
            const SizedBox(height: 16),
            Expanded(
              child: GridView.count(
                crossAxisCount: 2,
                crossAxisSpacing: 12,
                mainAxisSpacing: 12,
                childAspectRatio: 1.8,
                children: const [
                  _CategoryTile(
                    title: 'Pop / Éxitos',
                    color: Colors.pinkAccent,
                    icon: Icons.star,
                  ),
                  _CategoryTile(
                    title: 'Rock & Alternative',
                    color: Colors.orangeAccent,
                    icon: Icons.graphic_eq,
                  ),
                  _CategoryTile(
                    title: 'Urbano / Reggaeton',
                    color: Colors.purpleAccent,
                    icon: Icons.equalizer,
                  ),
                  _CategoryTile(
                    title: 'Electrónica / Dance',
                    color: Colors.blueAccent,
                    icon: Icons.speaker,
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    return AnimatedBuilder(
      animation: trackMetadataStore,
      builder: (context, _) {
        final resolved =
            _searchResults.map(trackMetadataStore.displayTrack).toList();
        return ListView.separated(
          itemCount: resolved.length,
          separatorBuilder: (_, _) => const Divider(height: 1, indent: 64),
          itemBuilder: (context, index) {
            final track = resolved[index];
            return ListTile(
              leading: TrackCoverImage(
                coverUrl: _api.coverUrlForTrackObject(track),
                width: 46,
                height: 46,
                borderRadius: BorderRadius.circular(10),
              ),
              title: Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(
                track.subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                track.durationLabel,
                style: theme.textTheme.bodySmall,
              ),
              onTap: () => playerController.playTrack(
                track,
                queue: resolved,
                initialIndex: index,
              ),
            );
          },
        );
      },
    );
  }
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.title,
    required this.color,
    required this.icon,
  });

  final String title;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.3),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: Colors.white, size: 28),
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }
}
