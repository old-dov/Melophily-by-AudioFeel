import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:onlyaudio_by_audiofeel/core/models/track.dart';
import 'package:onlyaudio_by_audiofeel/core/services/storage_service.dart';
import 'package:onlyaudio_by_audiofeel/features/player/logic/player_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

Track _t(String name) => Track(path: '/music/$name.mp3', title: name);

void main() {
  group('StorageService playlists', () {
    test('a fresh install has one playlist, open and empty', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();

      final index = await storage.loadPlaylistIndex();

      expect(index.lists.map((m) => m.name), ['Playlist 1']);
      expect(index.activeId, StorageService.legacyPlaylistId);
      expect(await storage.loadPlaylist(index.activeId), isEmpty);
    });

    test(
        'the single playlist of an older install becomes Playlist 1, untouched',
        () async {
      SharedPreferences.setMockInitialValues({
        'playlist_v1': jsonEncode([_t('a').toJson(), _t('b').toJson()]),
      });
      final storage = StorageService();

      final index = await storage.loadPlaylistIndex();
      final tracks = await storage.loadPlaylist(index.activeId);

      expect(index.lists, hasLength(1));
      expect(tracks.map((t) => t.title), ['a', 'b']);
    });

    test('playlists keep their own tracks, names and positions', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      final index = PlaylistIndex.initial()
        ..lists.add(PlaylistMeta(id: '2', name: 'Soir', index: 4))
        ..activeId = '2';

      await storage.savePlaylist('1', [_t('a')]);
      await storage.savePlaylist('2', [_t('b'), _t('c')]);
      await storage.savePlaylistIndex(index);

      final back = await storage.loadPlaylistIndex();
      expect(back.activeId, '2');
      expect(back.lists.map((m) => m.name), ['Playlist 1', 'Soir']);
      expect(back.lists.last.index, 4);
      expect((await storage.loadPlaylist('1')).map((t) => t.title), ['a']);
      expect((await storage.loadPlaylist('2')).map((t) => t.title), ['b', 'c']);
    });

    test('Playlist 1 keeps the storage key older builds read', () async {
      SharedPreferences.setMockInitialValues({});
      await StorageService().savePlaylist('1', [_t('a')]);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('playlist_v1'), isNotNull);
    });

    test('deleting a playlist forgets its tracks', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = StorageService();
      await storage.savePlaylist('2', [_t('a')]);

      await storage.deletePlaylist('2');

      expect(await storage.loadPlaylist('2'), isEmpty);
    });

    test('a damaged playlist or index opens empty instead of failing',
        () async {
      SharedPreferences.setMockInitialValues({
        'playlist_v2_2': '{not json',
        'playlists_index_v2': '{not json',
      });
      final storage = StorageService();

      expect(await storage.loadPlaylist('2'), isEmpty);
      final index = await storage.loadPlaylistIndex();
      expect(index.lists, hasLength(1));
    });

    test('an index naming a missing active playlist opens the first one',
        () async {
      SharedPreferences.setMockInitialValues({
        'playlists_index_v2': jsonEncode({
          'active': '9',
          'lists': [
            {'id': '1', 'name': 'A', 'index': 0},
            {'id': '2', 'name': 'B', 'index': 0},
          ],
        }),
      });

      final index = await StorageService().loadPlaylistIndex();

      expect(index.activeId, '1');
    });
  });

  group('indexAfterRemoval', () {
    test('removing a track before the playing one shifts it back', () {
      expect(indexAfterRemoval(current: 5, removed: 2, newLength: 9), 4);
    });

    test('removing a track after the playing one leaves it', () {
      expect(indexAfterRemoval(current: 2, removed: 5, newLength: 9), 2);
    });

    test('removing the playing one lands on the track that takes its place',
        () {
      expect(indexAfterRemoval(current: 3, removed: 3, newLength: 9), 3);
    });

    test('removing the playing last one lands on the new last', () {
      expect(indexAfterRemoval(current: 9, removed: 9, newLength: 9), 8);
    });

    test('emptying the playlist goes back to 0', () {
      expect(indexAfterRemoval(current: 0, removed: 0, newLength: 0), 0);
    });
  });
}
