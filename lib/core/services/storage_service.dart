import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/player_state.dart';
import '../models/track.dart';

/// The name and remembered position of one playlist; its tracks are stored apart.
class PlaylistMeta {
  PlaylistMeta({required this.id, required this.name, this.index = 0});

  final String id;
  String name;

  /// The track the playlist was on when the user left it.
  int index;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'index': index};

  factory PlaylistMeta.fromJson(Map<String, dynamic> json) => PlaylistMeta(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        index: json['index'] as int? ?? 0,
      );
}

/// Which playlists exist and which one is open.
class PlaylistIndex {
  PlaylistIndex({required this.lists, required this.activeId});

  final List<PlaylistMeta> lists;
  String activeId;

  /// What a fresh install, or one from before several playlists, starts with.
  factory PlaylistIndex.initial() => PlaylistIndex(
        lists: [
          PlaylistMeta(id: StorageService.legacyPlaylistId, name: 'Playlist 1')
        ],
        activeId: StorageService.legacyPlaylistId,
      );
}

class StorageService {
  static const _playlistKey = 'playlist_v1';
  static const _playlistKeyPrefix = 'playlist_v2_';
  static const _indexKey = 'playlists_index_v2';
  static const _stateKey = 'player_state_v1';

  /// The playlist every install had before there were several: it keeps its
  /// original storage key, so nothing is copied or lost on upgrade, and an older
  /// build still finds it.
  static const legacyPlaylistId = '1';

  SharedPreferences? _prefs;
  Future<SharedPreferences> _getPrefs() async =>
      _prefs ??= await SharedPreferences.getInstance();

  static String _keyFor(String id) =>
      id == legacyPlaylistId ? _playlistKey : '$_playlistKeyPrefix$id';

  Future<void> savePlaylist(String id, List<Track> tracks) async {
    final prefs = await _getPrefs();
    final payload = tracks.map((t) => t.toJson()).toList();
    await prefs.setString(_keyFor(id), jsonEncode(payload));
  }

  Future<List<Track>> loadPlaylist(String id) async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_keyFor(id));
    if (raw == null || raw.isEmpty) {
      return [];
    }
    try {
      return (jsonDecode(raw) as List<dynamic>)
          .map((e) => Track.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return []; // a damaged list opens empty rather than keeping the app from starting
    }
  }

  Future<void> deletePlaylist(String id) async {
    final prefs = await _getPrefs();
    await prefs.remove(_keyFor(id));
  }

  Future<void> savePlaylistIndex(PlaylistIndex index) async {
    final prefs = await _getPrefs();
    await prefs.setString(
      _indexKey,
      jsonEncode({
        'active': index.activeId,
        'lists': index.lists.map((m) => m.toJson()).toList(),
      }),
    );
  }

  Future<PlaylistIndex> loadPlaylistIndex() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_indexKey);
    if (raw == null || raw.isEmpty) return PlaylistIndex.initial();
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final lists = (json['lists'] as List<dynamic>)
          .map((e) => PlaylistMeta.fromJson(e as Map<String, dynamic>))
          .toList();
      if (lists.isEmpty) return PlaylistIndex.initial();
      final active = json['active'] as String?;
      return PlaylistIndex(
        lists: lists,
        activeId: lists.any((m) => m.id == active) ? active! : lists.first.id,
      );
    } catch (_) {
      return PlaylistIndex.initial();
    }
  }

  Future<void> saveState(PlayerStateModel state) async {
    final prefs = await _getPrefs();
    await prefs.setString(_stateKey, jsonEncode(state.toJson()));
  }

  Future<PlayerStateModel> loadState() async {
    final prefs = await _getPrefs();
    final raw = prefs.getString(_stateKey);
    if (raw == null || raw.isEmpty) {
      return PlayerStateModel();
    }
    return PlayerStateModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }
}
