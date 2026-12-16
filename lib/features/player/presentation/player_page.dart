import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import '../../../core/services/storage_service.dart';
import '../../library/data/library_service.dart';
import '../../remote/data/remote_api_server.dart';
import '../data/audio_service.dart';
import '../data/metadata_service.dart';
import '../data/system_media_service.dart';
import '../logic/player_controller.dart';

// ── couleurs ─────────────────────────────────────────────────────────────────
const _kBg = Color(0xFF000000);
const _kCyan = Color(0xFF00C8FF);
const _kGreen = Color(0xFF009900);
const _kOrange = Color(0xFF8B4500);
const _kRed = Color(0xFF6B1515);

// ── bouton style Kivy (rectangulaire, bords arrondis) ─────────────────────────
Widget _darkBtn(
  String label,
  VoidCallback? onPressed, {
  Color bg = const Color(0xFF1E1E1E),
  Color fg = Colors.white,
  double fontSize = 11.5,
  double height = 30,
}) {
  return SizedBox(
    height: height,
    child: ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: bg,
        disabledForegroundColor: fg.withValues(alpha: 0.35),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        elevation: 0,
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label,
            style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.bold,
                color: onPressed == null ? fg.withValues(alpha: 0.35) : fg,
                letterSpacing: 0.5)),
      ),
    ),
  );
}

Widget _brandLogo({double height = 28, BoxFit fit = BoxFit.contain}) {
  return ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: Image.asset(
      'logo.JPG',
      height: height,
      fit: fit,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    ),
  );
}

// ── main page ───────────────────────────────────────────────────────────────
class PlayerPage extends StatefulWidget {
  const PlayerPage({super.key});
  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final PlayerController _controller;
  late final RemoteApiServer _remoteApi;
  SystemMediaService? _systemMediaService;
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final ScrollController _playlistScrollController = ScrollController();
  int _focusedVisibleIndex = -1;
  int _lastCurrentIndex = -1;
  double? _seekingValue; // valeur locale pendant le drag du slider
  bool _isDragging = false;
  bool _isFullScreen = false;
  bool _playlistVisible = true;
  bool _controlsVisible = true;
  Uint8List? _cachedCoverBytes;
  String? _cachedCoverTrackPath;
  DateTime _now = DateTime.now();
  Timer? _clockTimer;

  @override
  void initState() {
    super.initState();
    _controller = PlayerController(
      audioService: AudioService(),
      metadataService: MetadataService(),
      storageService: StorageService(),
      libraryService: LibraryService(),
    );
    _remoteApi = RemoteApiServer(_controller);
    _controller.addListener(_onTrackChanged);
    _clockTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => setState(() => _now = DateTime.now()),
    );
    _bootstrap();
  }

  void _onTrackChanged() {
    final idx = _controller.currentIndex;
    _updateCoverCache();
    if (idx == _lastCurrentIndex) return;
    _lastCurrentIndex = idx;
    final visible = _controller.visibleIndices;
    final visIdx = visible.indexOf(idx);
    if (visIdx < 0) return;
    setState(() => _focusedVisibleIndex = visIdx);
    SchedulerBinding.instance.addPostFrameCallback(
      (_) {
        if (mounted) _scrollToFocused();
      },
    );
  }

  Future<void> _updateCoverCache() async {
    final track = _controller.currentTrack;
    final path = track?.path;
    if (path == _cachedCoverTrackPath) return;
    _cachedCoverTrackPath = path;
    if (track == null) {
      _cachedCoverBytes = null;
      setState(() {});
      return;
    }
    // Décalage pour éviter le conflit avec le pipeline d'événements media_kit
    await Future.delayed(const Duration(milliseconds: 150));
    if (!mounted || _cachedCoverTrackPath != path) return;
    try {
      _cachedCoverBytes = await MetadataService().coverBytes(track.path);
    } catch (_) {
      _cachedCoverBytes = null;
    }
    if (mounted) setState(() {});
  }

  Future<void> _bootstrap() async {
    await _controller.init();
    await _updateCoverCache();
    _searchController.text = _controller.searchQuery;
    try {
      final systemMediaService =
          await SystemMediaService.initialize(_controller);
      if (!mounted) {
        await systemMediaService.dispose();
        return;
      }
      _systemMediaService = systemMediaService;
    } catch (e, st) {
      // The player remains usable if a platform media session is unavailable.
      debugPrint('[SystemMediaService] failed to start: $e');
      debugPrintStack(stackTrace: st);
    }
    try {
      await _remoteApi.start();
    } catch (e) {
      // ignore: avoid_print
      print('[RemoteApi] failed to start: $e');
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _controller.removeListener(_onTrackChanged);
    _searchController.dispose();
    _searchFocusNode.dispose();
    _playlistScrollController.dispose();
    unawaited(_systemMediaService?.dispose());
    _remoteApi.stop();
    _controller.disposeController();
    super.dispose();
  }

  // ── build ────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            const _FocusSearchIntent(),
      },
      child: Actions(
        actions: {
          _FocusSearchIntent: CallbackAction<_FocusSearchIntent>(
            onInvoke: (_) {
              _searchFocusNode.requestFocus();
              _searchController.selection = TextSelection(
                  baseOffset: 0, extentOffset: _searchController.text.length);
              return null;
            },
          ),
        },
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => DropTarget(
            onDragEntered: (_) => setState(() => _isDragging = true),
            onDragExited: (_) => setState(() => _isDragging = false),
            onDragDone: (details) {
              setState(() => _isDragging = false);
              _controller.addDropped(details.files.map((f) => f.path).toList());
            },
            child: Stack(
              children: [
                _buildScaffold(context),
                if (_isDragging)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        decoration: BoxDecoration(
                          color: const Color(0x99000000),
                          border: Border.all(color: _kCyan, width: 3),
                        ),
                        alignment: Alignment.center,
                        child: const Text(
                          'Déposer des fichiers ou un dossier',
                          style: TextStyle(color: _kCyan, fontSize: 20),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildScaffold(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      body: Stack(
        children: [
          // 1. pochette ou image par défaut en fond plein écran
          _buildBackground(),
          // 2. voile sombre pour lisibilité
          Positioned.fill(
            child: Container(color: const Color(0x66000000)),
          ),
          // 3. contenu
          Column(
            children: [
              _buildHeader(),
              const Expanded(child: SizedBox()),
              _buildBottomBar(),
            ],
          ),
        ],
      ),
    );
  }

  // ── background (pochette grand format ou image par défaut) ─────────────────
  Widget _buildBackground() {
    final coverBytes = _cachedCoverBytes;
    return Positioned.fill(
      child: coverBytes != null
          ? Image.memory(
              coverBytes,
              fit: BoxFit.cover,
              gaplessPlayback: true,
              color: const Color(0x77000000),
              colorBlendMode: BlendMode.darken,
            )
          : Image.asset(
              'assets/bg_default.png',
              fit: BoxFit.cover,
              gaplessPlayback: true,
              color: const Color(0x99000000),
              colorBlendMode: BlendMode.darken,
              errorBuilder: (_, __, ___) => Container(color: _kBg),
            ),
    );
  }

  // ── header ────────────────────────────────────────────────────────────────
  Widget _buildHeader() {
    return Container(
      height: 36,
      color: const Color(0xDD141414),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          _brandLogo(height: 24),
          const SizedBox(width: 8),
          const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Melophily',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold)),
              Text('Your sound. Your way.',
                  style: TextStyle(
                      color: Colors.white38,
                      fontSize: 9.5,
                      fontWeight: FontWeight.w500)),
            ],
          ),
          const Spacer(),
          // Horloge
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${_now.hour.toString().padLeft(2, '0')}:${_now.minute.toString().padLeft(2, '0')}:${_now.second.toString().padLeft(2, '0')}',
                style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()]),
              ),
              Text(
                '${_now.day.toString().padLeft(2, '0')}/${_now.month.toString().padLeft(2, '0')}/${_now.year}',
                style: const TextStyle(color: Colors.white30, fontSize: 9.5),
              ),
            ],
          ),
          const SizedBox(width: 16),
          // Plein écran
          InkWell(
            onTap: () async {
              _isFullScreen = !_isFullScreen;
              await windowManager.setFullScreen(_isFullScreen);
              setState(() {});
            },
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Icon(
                _isFullScreen ? Icons.fullscreen_exit : Icons.fullscreen,
                color: Colors.white60,
                size: 16,
              ),
            ),
          ),
          InkWell(
            onTap: () => exit(0),
            borderRadius: BorderRadius.circular(4),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Text('X',
                  style: TextStyle(
                      color: Colors.white60,
                      fontSize: 13,
                      fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }

  // ── barre du bas ──────────────────────────────────────────────────────────
  /// The bar used to be a fixed 220 px, which left about three rows for the playlist even in
  /// full screen. Only the playlist column grows now (45 % of the window, between the old height
  /// and a ceiling); the centre and the controls keep their 220 px at the bottom, so the cover
  /// shows above them instead of a dark void.
  static const double _barMinHeight = 220;
  static const double _barMaxHeight = 520;
  static const Color _barColor = Color(0xEA080808);

  double _playlistHeight(double windowHeight) =>
      (windowHeight * 0.45).clamp(_barMinHeight, _barMaxHeight);

  Widget _buildBottomBar() {
    return SizedBox(
      height: _playlistHeight(MediaQuery.sizeOf(context).height),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Playlist avec animation d'ouverture/fermeture, sur toute la hauteur
          ClipRect(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOut,
              width: _playlistVisible ? 320 : 0,
              color: _barColor,
              child: OverflowBox(
                maxWidth: 320,
                minWidth: 320,
                alignment: Alignment.centerLeft,
                child: SizedBox(width: 320, child: _buildPlaylistPanel()),
              ),
            ),
          ),
          // Volet toggle playlist
          // Playlist fermée : le volet ne garde que la hauteur d'origine, en bas
          Align(
            alignment: Alignment.bottomCenter,
            child: GestureDetector(
              onTap: () => setState(() => _playlistVisible = !_playlistVisible),
              child: Container(
                width: 14,
                height: _playlistVisible ? double.infinity : _barMinHeight,
                color: const Color(0xFF111111),
                child: Center(
                  child: Icon(
                    _playlistVisible ? Icons.chevron_left : Icons.chevron_right,
                    size: 14,
                    color: Colors.white24,
                  ),
                ),
              ),
            ),
          ),
          // Centre et contrôles : hauteur d'origine, collés en bas
          Expanded(
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Container(
                color: _barColor,
                height: _barMinHeight,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _buildCenterPanel()),
                    // Volet toggle contrôles
                    GestureDetector(
                      onTap: () =>
                          setState(() => _controlsVisible = !_controlsVisible),
                      child: Container(
                        width: 14,
                        color: const Color(0xFF111111),
                        child: Center(
                          child: Icon(
                            _controlsVisible
                                ? Icons.chevron_right
                                : Icons.chevron_left,
                            size: 14,
                            color: Colors.white24,
                          ),
                        ),
                      ),
                    ),
                    ClipRect(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeInOut,
                        width: _controlsVisible ? 200 : 0,
                        child: OverflowBox(
                          maxWidth: 200,
                          minWidth: 200,
                          alignment: Alignment.centerRight,
                          child:
                              SizedBox(width: 200, child: _buildControlsPanel()),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── panel playlist ────────────────────────────────────────────────────────
  Widget _buildPlaylistPanel() {
    final visible = _controller.visibleIndices;
    return Column(
      children: [
        // ligne 0 : playlist ouverte (menu) | nouvelle playlist
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
          child: Row(
            children: [
              Expanded(child: _buildPlaylistSelector()),
              const SizedBox(width: 4),
              SizedBox(
                width: 64,
                child: _darkBtn('+ PL', _createPlaylistDialog, fg: _kCyan),
              ),
            ],
          ),
        ),
        // ligne 1 : +FICHIER | +DOSSIER | -TITRE
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 3),
          child: Row(
            children: [
              Expanded(
                  child: _darkBtn('+FICHIER',
                      _controller.isImporting ? null : () => _controller.addFiles(),
                      fg: _kCyan)),
              const SizedBox(width: 4),
              Expanded(
                  child: _darkBtn(
                      _controller.isImporting
                          ? '${_controller.importDone}/${_controller.importTotal}'
                          : '+DOSSIER',
                      _controller.isImporting ? null : () => _controller.addFolder(),
                      fg: _kCyan)),
              const SizedBox(width: 4),
              Expanded(
                  child: _darkBtn('-TITRE', () => _controller.removeCurrent(),
                      bg: _kRed)),
            ],
          ),
        ),
        // ligne 2 : OUVRIR PL | SAUVER PL | VIDER
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
          child: Row(
            children: [
              Expanded(child: _darkBtn('OUVRIR PL', null, fg: Colors.white38)),
              const SizedBox(width: 4),
              Expanded(child: _darkBtn('SAUVER PL', null, fg: Colors.white38)),
              const SizedBox(width: 4),
              Expanded(
                  child: _darkBtn('VIDER', () => _controller.clearPlaylist())),
            ],
          ),
        ),
        // recherche + tri
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
          child: Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 28,
                  child: TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    style: const TextStyle(fontSize: 12, color: Colors.white),
                    decoration: InputDecoration(
                      hintText: 'Rechercher...',
                      hintStyle:
                          const TextStyle(fontSize: 12, color: Colors.white30),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 5),
                      filled: true,
                      fillColor: const Color(0xFF1A1A1A),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(4),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: _controller.setSearchQuery,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _darkBtn(
                'TRI: ${_controller.sortMode.toUpperCase()}',
                () => _controller.cycleSortMode(),
                fg: Colors.white60,
                fontSize: 10,
              ),
            ],
          ),
        ),
        // liste
        Expanded(
          child: Container(
            color: const Color(0xFF060606),
            child: visible.isEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) {
                      final logoHeight =
                          constraints.maxHeight < 150 ? 56.0 : 92.0;
                      final titleSize =
                          constraints.maxHeight < 150 ? 12.0 : 15.0;
                      final bodySize =
                          constraints.maxHeight < 150 ? 10.0 : 12.0;
                      // Under ~100 px (small window, selector row above) even the
                      // small logo does not fit: the words are enough.
                      final showLogo = constraints.maxHeight >= 100;
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (showLogo) ...[
                                Opacity(
                                  opacity: 0.92,
                                  child: _brandLogo(height: logoHeight),
                                ),
                                SizedBox(
                                    height:
                                        constraints.maxHeight < 150 ? 8 : 14),
                              ],
                              Text('Bienvenue dans Melophily',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white,
                                      fontSize: titleSize,
                                      fontWeight: FontWeight.bold)),
                              const SizedBox(height: 6),
                              Text(
                                  'Ajoute un fichier ou un dossier pour commencer',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.white38,
                                      fontSize: bodySize)),
                            ],
                          ),
                        ),
                      );
                    },
                  )
                : Focus(
                    onKeyEvent: (node, event) {
                      if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
                        return KeyEventResult.ignored;
                      }
                      if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                        setState(() {
                          _focusedVisibleIndex = (_focusedVisibleIndex + 1)
                              .clamp(0, visible.length - 1);
                        });
                        _scrollToFocused();
                        return KeyEventResult.handled;
                      } else if (event.logicalKey ==
                          LogicalKeyboardKey.arrowUp) {
                        setState(() {
                          _focusedVisibleIndex = (_focusedVisibleIndex - 1)
                              .clamp(0, visible.length - 1);
                        });
                        _scrollToFocused();
                        return KeyEventResult.handled;
                      } else if (event.logicalKey == LogicalKeyboardKey.enter) {
                        if (_focusedVisibleIndex >= 0 &&
                            _focusedVisibleIndex < visible.length) {
                          _controller.playAt(visible[_focusedVisibleIndex]);
                        }
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: ListView.builder(
                      controller: _playlistScrollController,
                      itemCount: visible.length,
                      itemBuilder: (context, i) {
                        final realIndex = visible[i];
                        final track = _controller.playlist[realIndex];
                        final isPlaying = realIndex == _controller.currentIndex;
                        final isFocused = i == _focusedVisibleIndex;
                        return InkWell(
                          onTap: () {
                            setState(() => _focusedVisibleIndex = i);
                            _controller.playAt(realIndex);
                          },
                          onSecondaryTapDown: (details) {
                            setState(() => _focusedVisibleIndex = i);
                            _showTrackMenu(details.globalPosition, realIndex);
                          },
                          child: Container(
                            height: 28,
                            color: isPlaying
                                ? const Color(0xFF002233)
                                : isFocused
                                    ? const Color(0xFF161622)
                                    : Colors.transparent,
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 26,
                                  child: Text(
                                    '${i + 1}',
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                      color:
                                          isPlaying ? _kCyan : Colors.white30,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color:
                                          isPlaying ? _kCyan : Colors.white70,
                                      fontWeight: isPlaying
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  // ── playlists multiples ───────────────────────────────────────────────────
  static const _menuText = TextStyle(color: Colors.white, fontSize: 12);

  Widget _buildPlaylistSelector() {
    final lists = _controller.playlists;
    return PopupMenuButton<String>(
      tooltip: 'Changer de playlist',
      color: const Color(0xFF1A1A1A),
      onSelected: (value) async {
        if (value == 'rename') {
          final name = await _askText('Renommer la playlist',
              initial: _controller.activePlaylistName);
          if (name != null) {
            await _controller.renamePlaylist(_controller.activePlaylistId, name);
          }
        } else if (value == 'delete') {
          await _deleteActivePlaylist();
        } else {
          await _controller.switchPlaylist(value);
        }
      },
      itemBuilder: (context) => [
        for (final m in lists)
          PopupMenuItem<String>(
            value: m.id,
            height: 32,
            child: Row(
              children: [
                SizedBox(
                  width: 18,
                  child: m.id == _controller.activePlaylistId
                      ? const Icon(Icons.check, size: 14, color: _kCyan)
                      : null,
                ),
                Flexible(
                  child: Text(m.name,
                      overflow: TextOverflow.ellipsis, style: _menuText),
                ),
              ],
            ),
          ),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
            value: 'rename',
            height: 32,
            child: Text('Renommer la playlist ouverte…', style: _menuText)),
        PopupMenuItem<String>(
            value: 'delete',
            enabled: lists.length > 1,
            height: 32,
            child: const Text('Supprimer la playlist ouverte…',
                style: _menuText)),
      ],
      child: Container(
        height: 30,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _controller.activePlaylistName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    color: _kCyan, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
            const Icon(Icons.arrow_drop_down, size: 18, color: Colors.white54),
          ],
        ),
      ),
    );
  }

  Future<String?> _askText(String title, {String initial = ''}) async {
    final field = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: Text(title,
            style: const TextStyle(color: Colors.white, fontSize: 15)),
        content: TextField(
          controller: field,
          autofocus: true,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('ANNULER')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, field.text),
              child: const Text('OK')),
        ],
      ),
    );
    field.dispose();
    return result;
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          content: Text(message), duration: const Duration(seconds: 2)));
  }

  Future<void> _createPlaylistDialog() async {
    final name = await _askText('Nouvelle playlist');
    if (name == null || !mounted) return;
    await _controller.createPlaylist(name);
  }

  Future<void> _deleteActivePlaylist() async {
    final name = _controller.activePlaylistName;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: Text('Supprimer « $name » ?',
            style: const TextStyle(color: Colors.white, fontSize: 15)),
        content: const Text('Les fichiers audio ne sont pas touchés.',
            style: TextStyle(color: Colors.white70, fontSize: 12)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('ANNULER')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('SUPPRIMER')),
        ],
      ),
    );
    if (ok == true) {
      await _controller.deletePlaylist(_controller.activePlaylistId);
    }
  }

  /// Clic droit sur un titre : le copier dans une autre playlist (ou une
  /// nouvelle), ou le retirer de celle-ci.
  Future<void> _showTrackMenu(Offset position, int realIndex) async {
    if (realIndex >= _controller.playlist.length) return;
    final track = _controller.playlist[realIndex];
    final others = _controller.playlists
        .where((m) => m.id != _controller.activePlaylistId)
        .toList();
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final choice = await showMenu<String>(
      context: context,
      color: const Color(0xFF1A1A1A),
      position: RelativeRect.fromRect(
          position & const Size(1, 1), Offset.zero & overlay.size),
      items: [
        for (final m in others)
          PopupMenuItem<String>(
              value: 'add:${m.id}',
              height: 32,
              child: Text('Ajouter à « ${m.name} »', style: _menuText)),
        const PopupMenuItem<String>(
            value: 'new',
            height: 32,
            child: Text('Ajouter à une nouvelle playlist…', style: _menuText)),
        const PopupMenuDivider(),
        const PopupMenuItem<String>(
            value: 'remove',
            height: 32,
            child: Text('Retirer de cette playlist', style: _menuText)),
      ],
    );
    if (choice == null || !mounted) return;
    if (choice == 'remove') {
      await _controller.removeAt(realIndex);
    } else if (choice == 'new') {
      final name = await _askText('Nouvelle playlist');
      if (name == null || !mounted) return;
      await _controller.createPlaylist(name, first: track, open: false);
      _notify('Ajouté à la nouvelle playlist');
    } else if (choice.startsWith('add:')) {
      final id = choice.substring(4);
      final target = _controller.playlists.firstWhere((m) => m.id == id);
      final added = await _controller.addTrackToPlaylist(realIndex, id);
      _notify(added
          ? 'Ajouté à « ${target.name} »'
          : 'Déjà dans « ${target.name} »');
    }
  }

  // ── panel central (cover vignette + info + VU + progress) ─────────────────
  Widget _buildCenterPanel() {
    final track = _controller.currentTrack;
    final coverBytes = _cachedCoverBytes;
    final durMs = max(1, _controller.currentDuration.inMilliseconds).toDouble();
    final posMs =
        min(_controller.currentPosition.inMilliseconds.toDouble(), durMs);

    if (track == null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 260;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Container(
                padding: EdgeInsets.all(compact ? 14 : 20),
                decoration: BoxDecoration(
                  color: const Color(0xA0121216),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _brandLogo(
                        height: compact ? 110 : 180, fit: BoxFit.contain),
                    SizedBox(height: compact ? 10 : 18),
                    Text(
                      'Melophily',
                      style: TextStyle(
                        fontSize: compact ? 19 : 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Ton lecteur audio desktop, rapide et centré sur l\'essentiel.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: compact ? 11 : 13,
                        color: Colors.white60,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      child: Column(
        children: [
          // vignette + titre/artiste/album
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  color: const Color(0xFF141414),
                  borderRadius: BorderRadius.circular(4),
                  image: coverBytes == null
                      ? null
                      : DecorationImage(
                          image: MemoryImage(coverBytes), fit: BoxFit.cover),
                ),
                child: coverBytes == null
                    ? const Icon(Icons.library_music,
                        size: 38, color: Colors.white24)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Colors.white),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 13,
                          color: _kCyan,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.album,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 11, color: Colors.white54),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _formatTrackMeta(track),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style:
                          const TextStyle(fontSize: 11, color: Colors.white38),
                    ),
                    if (_controller.nextTrack != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        'À suivre : ${_controller.nextTrack!.title} — ${_controller.nextTrack!.artist}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.white38,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // barre de progression
          Row(
            children: [
              SizedBox(
                width: 36,
                child: Text(
                  _formatDuration(_controller.currentPosition),
                  style: const TextStyle(fontSize: 11, color: Colors.white60),
                ),
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 3,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: Colors.white70,
                    inactiveTrackColor: const Color(0xFF444444),
                    thumbColor: Colors.white,
                    overlayColor: Colors.white24,
                  ),
                  child: Slider(
                    value: (_seekingValue ?? posMs).clamp(0.0, durMs),
                    max: durMs,
                    onChangeStart: (v) => setState(() => _seekingValue = v),
                    onChanged: (v) => setState(() => _seekingValue = v),
                    onChangeEnd: (v) {
                      _controller.seek(Duration(milliseconds: v.toInt()));
                      setState(() => _seekingValue = null);
                    },
                  ),
                ),
              ),
              SizedBox(
                width: 36,
                child: Text(
                  _formatDuration(_controller.currentDuration),
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 11, color: Colors.white60),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── panel contrôles ───────────────────────────────────────────────────────
  Widget _buildControlsPanel() {
    final isPlaying = !_controller.isPaused;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // |<   PAUSE/PLAY   >|
          Row(
            children: [
              SizedBox(
                width: 38,
                child: _darkBtn('|<', () => _controller.prev(),
                    height: 38, fontSize: 15),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _darkBtn(
                  isPlaying ? 'PAUSE' : 'PLAY',
                  () => _controller.playPause(),
                  bg: const Color(0xFF6B3A00),
                  height: 38,
                  fontSize: 14,
                ),
              ),
              const SizedBox(width: 4),
              SizedBox(
                width: 38,
                child: _darkBtn('>|', () => _controller.next(),
                    height: 38, fontSize: 15),
              ),
            ],
          ),
          // ALEA | BOUCLE | EQ
          Row(
            children: [
              Expanded(
                child: _darkBtn(
                  'ALEA',
                  () => _controller.toggleShuffle(),
                  bg: _controller.isShuffled
                      ? _kGreen
                      : const Color(0xFF1E1E1E),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _darkBtn(
                  'BOUCLE',
                  () => _controller.toggleRepeat(),
                  bg: _controller.isRepeat ? _kGreen : const Color(0xFF1E1E1E),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: _darkBtn('EQ', null,
                    bg: const Color(0xFF2A2000), fg: Colors.white38),
              ),
            ],
          ),
          // -  VOL slider  +
          Row(
            children: [
              _darkBtn(
                '-',
                () => _controller
                    .setVolume((_controller.volume - 0.05).clamp(0.0, 1.0)),
                fontSize: 16,
                height: 30,
              ),
              Expanded(
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 3,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6),
                    activeTrackColor: _kCyan,
                    inactiveTrackColor: const Color(0xFF333333),
                    thumbColor: _kCyan,
                    overlayColor: _kCyan.withValues(alpha: 0.2),
                  ),
                  child: Slider(
                    value: _controller.volume,
                    onChanged: _controller.setVolume,
                  ),
                ),
              ),
              _darkBtn(
                '+',
                () => _controller
                    .setVolume((_controller.volume + 0.05).clamp(0.0, 1.0)),
                bg: _kOrange,
                fontSize: 16,
                height: 30,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── helpers ───────────────────────────────────────────────────────────────
  void _scrollToFocused() {
    if (_focusedVisibleIndex < 0) return;
    _playlistScrollController.animateTo(
      _focusedVisibleIndex * 28.0,
      duration: const Duration(milliseconds: 150),
      curve: Curves.easeOut,
    );
  }

  String _formatTrackMeta(dynamic track) {
    if (track == null) return '';
    final parts = <String>[];
    if (track.year != null && track.year! > 0) parts.add('${track.year}');
    final ms = track.durationMs as int;
    if (ms > 0) parts.add(_formatDuration(Duration(milliseconds: ms)));
    return parts.join(' · ');
  }

  String _formatDuration(Duration value) {
    final m = value.inMinutes;
    final s = value.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _FocusSearchIntent extends Intent {
  const _FocusSearchIntent();
}
