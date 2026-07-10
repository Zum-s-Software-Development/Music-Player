import 'dart:io';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:audiotags/audiotags.dart';
import 'package:isar/isar.dart';
import 'package:path_provider/path_provider.dart'; // CORRECCIÓN: Librería importada
import 'song_model.dart';
import 'bluetooth_manager.dart';

class MusicScreen extends StatefulWidget {
  final Isar isar;
  const MusicScreen({super.key, required this.isar});

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  // LÓGICA CORE
  final AudioPlayer _audioPlayer = AudioPlayer();
  final BluetoothManager _btManager = BluetoothManager();
  late Directory _appDocDir; 
  
  // ESTADOS
  List<Song> _localSongs = [];
  List<Song> _currentQueue = [];
  String _groupMode = 'Todas';
  int? _lastIndex;

  @override
  void initState() {
    super.initState();
    _initializeSystems();
    _setupAutoPlayRule();
  }

  void _setupAutoPlayRule() {
    _audioPlayer.currentIndexStream.listen((index) {
      if (index != null) {
        if (_lastIndex != null && _lastIndex != index) _audioPlayer.play();
        _lastIndex = index;
      }
    });
  }

  Future<void> _initializeSystems() async {
    _appDocDir = await getApplicationDocumentsDirectory(); 
    await _loadSongsFromDatabase(); 
    await _syncFileSystemToDatabase(); 
    _btManager.connectToPC();
  }

  // --- MÉTODOS DE REPRODUCCIÓN (O(1)) ---
  Future<void> _setupPlaylist(List<Song> queue) async {
    final audioSources = queue.map((song) {
      return AudioSource.uri(
        Uri.file(song.path),
        tag: MediaItem(
          id: song.id.toString(),
          album: song.album ?? "Álbum Desconocido",
          title: song.title ?? "Desconocido",
          artist: song.artist ?? "Artista Desconocido",
          artUri: song.coverArtPath != null ? Uri.file(song.coverArtPath!) : null, 
        ),
      );
    }).toList();
    
    await _audioPlayer.setAudioSources(audioSources);
    await _audioPlayer.setLoopMode(LoopMode.all);
  }

  Future<void> _playQueue(List<Song> queue, int index) async {
    try {
      if (_currentQueue != queue) {
        _currentQueue = queue;
        await _setupPlaylist(queue);
      }
      await _audioPlayer.seek(Duration.zero, index: index);
      _audioPlayer.play();
    } catch (e) {
      print("Error al reproducir: $e");
    }
  }

  // --- MÉTODOS DE BASE DE DATOS Y DFS ---
  Future<void> _loadSongsFromDatabase() async {
    final songs = await widget.isar.songs.where().findAll();
    if (mounted) {
      setState(() => _localSongs = songs);
      _currentQueue = songs;
      await _setupPlaylist(_currentQueue);
    }
  }

  Future<void> _syncFileSystemToDatabase() async {
    var status = await Permission.storage.request();
    if (status.isDenied || status.isPermanentlyDenied) status = await Permission.audio.request();

    if (status.isGranted) {
      Directory rootDir = Directory('/storage/emulated/0/');
      
      Future<void> dfs(Directory dir) async {
        try {
          var entities = dir.listSync(recursive: false);
          for (var entity in entities) {
            if (entity is File) {
              String path = entity.path.toLowerCase();
              if (path.endsWith('.mp3') || path.endsWith('.m4a') || path.endsWith('.wav') || path.endsWith('.flac')) {
                await _processAndSaveSong(entity);
              }
            } else if (entity is Directory) {
              String folderName = entity.path.split('/').last;
              if (!folderName.startsWith('.') && folderName != 'Android') await dfs(entity);
            }
          }
        } catch (e) { /* Ignorar denegados */ }
      }

      await dfs(rootDir);
      await _loadSongsFromDatabase();
    }
  }

  Future<void> _processAndSaveSong(File file) async {
    // CORRECCIÓN: Usamos filter() en lugar de where() para campos no indexados O(N)
    final existingSong = widget.isar.songs.filter().pathEqualTo(file.path).findFirstSync();
    if (existingSong == null) {
      String? title, artist, album, coverPath;
      
      try {
        Tag? tag = await AudioTags.read(file.path);
        if (tag != null) {
          title = tag.title;
          artist = tag.trackArtist;
          album = tag.album;

          if (tag.pictures.isNotEmpty) {
            final picture = tag.pictures.first;
            final safeAlbum = (album ?? "Single").replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
            final safeArtist = (artist ?? "Unknown").replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
            
            final imageFile = File('${_appDocDir.path}/covers/${safeArtist}_$safeAlbum.jpg');
            
            if (!imageFile.existsSync()) {
              imageFile.createSync(recursive: true);
              imageFile.writeAsBytesSync(picture.bytes);
            }
            coverPath = imageFile.path;
          }
        }
      } catch (e) { /* Sin tags o archivo protegido */ }

      final newSong = Song()
        ..title = title ?? file.path.split('/').last
        ..artist = artist ?? "Artista Desconocido"
        ..album = album ?? "Álbum Desconocido"
        ..path = file.path
        ..directory = file.parent.path.split('/').last
        ..coverArtPath = coverPath;

      await widget.isar.writeTxn(() async {
        await widget.isar.songs.put(newSong);
      });
    }
  }

  // --- CONTROLADORES DE INTERFAZ (UI) ---
  void _showEditDialog(Song song) {
    final titleCtrl = TextEditingController(text: song.title);
    final artistCtrl = TextEditingController(text: song.artist);
    final albumCtrl = TextEditingController(text: song.album);
    final moodCtrl = TextEditingController(text: song.mood);

    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: Colors.grey[900],
          title: const Text("Editar Metadatos", style: TextStyle(color: Colors.white)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: titleCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: "Título", labelStyle: TextStyle(color: Colors.greenAccent))),
                TextField(controller: artistCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: "Artista", labelStyle: TextStyle(color: Colors.greenAccent))),
                TextField(controller: albumCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: "Álbum", labelStyle: TextStyle(color: Colors.greenAccent))),
                TextField(controller: moodCtrl, style: const TextStyle(color: Colors.white), decoration: const InputDecoration(labelText: "Grupo Personalizado", labelStyle: TextStyle(color: Colors.blueAccent))),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text("Cancelar", style: TextStyle(color: Colors.grey))),
            TextButton(
              onPressed: () async {
                song.title = titleCtrl.text.trim().isEmpty ? "Desconocido" : titleCtrl.text.trim();
                song.artist = artistCtrl.text.trim().isEmpty ? "Artista Desconocido" : artistCtrl.text.trim();
                song.album = albumCtrl.text.trim().isEmpty ? "Álbum Desconocido" : albumCtrl.text.trim();
                song.mood = moodCtrl.text.trim().isEmpty ? null : moodCtrl.text.trim();

                widget.isar.writeTxnSync(() => widget.isar.songs.putSync(song));
                Navigator.pop(context);
                await _loadSongsFromDatabase();
              },
              child: const Text("Guardar", style: TextStyle(color: Colors.greenAccent, fontWeight: FontWeight.bold)),
            ),
          ],
        );
      }
    );
  }

  String _formatDuration(Duration? duration) {
    if (duration == null) return "--:--";
    String twoDigits(int n) => n.toString().padLeft(2, "0");
    return "${twoDigits(duration.inMinutes.remainder(60))}:${twoDigits(duration.inSeconds.remainder(60))}";
  }

  @override
  void dispose() {
    _btManager.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  // =======================================================
  // WIDGETS MODULARES (Desacoplamiento de la UI)
  // =======================================================

  Widget _buildCategoryChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Row(
        children: ['Todas', 'Artistas', 'Álbumes', 'Carpetas', 'Grupos'].map((mode) {
          return Padding(
            padding: const EdgeInsets.only(right: 8.0),
            child: ChoiceChip(
              label: Text(mode),
              selectedColor: Colors.greenAccent,
              labelStyle: TextStyle(color: _groupMode == mode ? Colors.black : Colors.white),
              backgroundColor: Colors.grey[850],
              selected: _groupMode == mode,
              onSelected: (selected) {
                if (selected) setState(() => _groupMode = mode);
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildProgressBar() {
    return StreamBuilder<Duration?>(
      stream: _audioPlayer.positionStream,
      builder: (context, snapshot) {
        final position = snapshot.data ?? Duration.zero;
        final duration = _audioPlayer.duration ?? Duration.zero;
        
        double current = position.inSeconds.toDouble();
        double max = duration.inSeconds.toDouble();
        if (current > max) current = max;
        if (max <= 0) max = 1; 

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Row(
            children: [
              Text(_formatDuration(position), style: const TextStyle(color: Colors.white70)),
              Expanded(
                child: Slider(
                  value: current, min: 0.0, max: max,
                  activeColor: Colors.greenAccent, inactiveColor: Colors.grey[800],
                  onChanged: (val) => _audioPlayer.seek(Duration(seconds: val.toInt())),
                ),
              ),
              Text(_formatDuration(duration), style: const TextStyle(color: Colors.white70)),
            ],
          ),
        );
      }
    );
  }

  Widget _buildControls() {
    return StreamBuilder<PlayerState>(
      stream: _audioPlayer.playerStateStream,
      builder: (context, playerSnapshot) {
        final isPlaying = playerSnapshot.data?.playing ?? false;
        
        // NUEVO: Escuchamos el estado del Shuffle en tiempo real
        return StreamBuilder<bool>(
          stream: _audioPlayer.shuffleModeEnabledStream,
          builder: (context, shuffleSnapshot) {
            final isShuffle = shuffleSnapshot.data ?? false;

            return Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // BOTÓN DE SHUFFLE (Aleatorio)
                IconButton(
                  iconSize: 28,
                  color: isShuffle ? Colors.greenAccent : Colors.grey[700],
                  icon: const Icon(Icons.shuffle),
                  onPressed: () async {
                    final enable = !isShuffle;
                    if (enable) {
                      // Genera la nueva permutación Fisher-Yates interna O(N)
                      await _audioPlayer.shuffle();
                    }
                    // Activa o desactiva el modo aleatorio O(1)
                    await _audioPlayer.setShuffleModeEnabled(enable);
                  },
                ),
                const SizedBox(width: 15),

                // CONTROLES DE REPRODUCCIÓN EXISTENTES
                IconButton(
                  iconSize: 40, color: Colors.white, 
                  icon: const Icon(Icons.skip_previous), 
                  onPressed: () => _audioPlayer.seekToPrevious()
                ),
                IconButton(
                  iconSize: 50, color: Colors.greenAccent,
                  icon: Icon(isPlaying ? Icons.pause_circle_filled : Icons.play_circle_fill),
                  onPressed: () => isPlaying ? _audioPlayer.pause() : _audioPlayer.play(),
                ),
                IconButton(
                  iconSize: 40, color: Colors.white, 
                  icon: const Icon(Icons.skip_next), 
                  onPressed: () => _audioPlayer.seekToNext()
                ),
                
                const SizedBox(width: 15),
                // BOTÓN DE BUCLE (Loop) - Para mantener simetría visual
                IconButton(
                  iconSize: 28,
                  color: Colors.greenAccent, // Actualmente siempre activo por LoopMode.all
                  icon: const Icon(Icons.repeat),
                  onPressed: () {}, 
                ),
              ],
            );
          }
        );
      }
    );
  }

  Widget _buildSongList() {
    return Expanded(
      child: _localSongs.isEmpty 
        ? const Center(child: CircularProgressIndicator(color: Colors.greenAccent))
        : StreamBuilder<int?>(
            stream: _audioPlayer.currentIndexStream,
            builder: (context, snapshot) {
              final currentIndex = snapshot.data;

              // Modo Plano O(N)
              if (_groupMode == 'Todas') {
                return ListView.builder(
                  itemCount: _localSongs.length,
                  itemBuilder: (context, index) {
                    final song = _localSongs[index]; 
                    final isPlaying = _currentQueue == _localSongs && currentIndex == index;
                    return ListTile(
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(6), 
                        child: song.coverArtPath != null && File(song.coverArtPath!).existsSync()
                            ? Image.file(
                                File(song.coverArtPath!), 
                                width: 50, height: 50, fit: BoxFit.cover,
                                color: isPlaying ? Colors.greenAccent.withOpacity(0.5) : null,
                                colorBlendMode: isPlaying ? BlendMode.srcOver : null,
                              )
                            : Container(
                                width: 50, height: 50, color: Colors.grey[850],
                                child: Icon(Icons.music_note, color: isPlaying ? Colors.greenAccent : Colors.grey),
                              ),
                      ),
                      title: Text(song.title ?? "Desconocido", style: TextStyle(color: isPlaying ? Colors.greenAccent : Colors.white, fontSize: 14)),
                      subtitle: Text(song.artist ?? "Desconocido", style: const TextStyle(color: Colors.white54, fontSize: 12)),
                      onTap: () => _playQueue(_localSongs, index),
                      onLongPress: () => _showEditDialog(song),
                    );
                  },
                );
              }

              // Algoritmo Buckets (Índice Invertido)
              Map<String, List<Song>> buckets = {};
              for (var song in _localSongs) {
                List<String> keys = [];
                if (_groupMode == 'Artistas') {
                  keys = (song.artist ?? 'Artista Desconocido').split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
                  if (keys.isEmpty) keys = ['Artista Desconocido'];
                } else if (_groupMode == 'Grupos') {
                  keys = (song.mood ?? 'Sin Grupo').split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
                  if (keys.isEmpty) keys = ['Sin Grupo'];
                } else if (_groupMode == 'Álbumes') {
                  keys = [song.album ?? 'Álbum Desconocido'];
                } else { 
                  keys = [song.directory ?? 'Carpeta Raíz']; 
                }
                for (var key in keys) buckets.putIfAbsent(key, () => []).add(song);
              }

              final sortedKeys = buckets.keys.toList()..sort();

              return ListView.builder(
                itemCount: sortedKeys.length,
                itemBuilder: (context, bucketIndex) {
                  final key = sortedKeys[bucketIndex];
                  final groupSongs = buckets[key]!;
                  return ExpansionTile(
                    iconColor: Colors.greenAccent, collapsedIconColor: Colors.white54,
                    title: Text(key, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                    subtitle: Text("${groupSongs.length} pistas", style: const TextStyle(color: Colors.greenAccent, fontSize: 12)),
                    children: groupSongs.map((song) {
                      final songIndex = groupSongs.indexOf(song);
                      final isPlaying = _currentQueue == groupSongs && currentIndex == songIndex;
                      return ListTile(
                        contentPadding: const EdgeInsets.only(left: 40, right: 16),
                        leading: ClipRRect(
                        borderRadius: BorderRadius.circular(6), 
                        child: song.coverArtPath != null && File(song.coverArtPath!).existsSync()
                            ? Image.file(
                                File(song.coverArtPath!), 
                                width: 50, height: 50, fit: BoxFit.cover,
                                color: isPlaying ? Colors.greenAccent.withOpacity(0.5) : null,
                                colorBlendMode: isPlaying ? BlendMode.srcOver : null,
                              )
                            : Container(
                                width: 50, height: 50, color: Colors.grey[850],
                                child: Icon(Icons.music_note, color: isPlaying ? Colors.greenAccent : Colors.grey),
                              ),
                      ),
                        title: Text(song.title ?? 'Desconocido', style: TextStyle(color: isPlaying ? Colors.greenAccent : Colors.white70, fontSize: 13)),
                        onTap: () => _playQueue(groupSongs, songIndex),
                        onLongPress: () => _showEditDialog(song),
                      );
                    }).toList(),
                  );
                }
              );
            }
          ),
    );
  }

  // --- ÁRBOL DE WIDGETS PRINCIPAL ---
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text('Música (${_localSongs.length})', style: const TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.grey[900],
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      body: Column(
        children: [
          _buildCategoryChips(),
          const Divider(height: 1, color: Colors.grey),
          _buildProgressBar(),
          _buildControls(),
          _buildSongList(),
        ],
      ),
    );
  }
}