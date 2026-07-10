import 'package:flutter/material.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:path_provider/path_provider.dart';
import 'package:isar/isar.dart';         
import 'song_model.dart';
import 'music_screen.dart'; // Archivo que crearemos a continuación

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  await JustAudioBackground.init(
    androidNotificationChannelId: 'com.ryanheise.bg_demo.channel.audio',
    androidNotificationChannelName: 'Reproducción de Audio',
    androidNotificationOngoing: true,
  );

  final dir = await getApplicationDocumentsDirectory();
  final isar = await Isar.open(
    [SongSchema], 
    directory: dir.path,
  );

  runApp(MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(),
    home: MusicScreen(isar: isar),
  ));
}