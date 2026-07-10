import 'package:isar/isar.dart';
part 'song_model.g.dart';

@collection
class Song {
  Id id = Isar.autoIncrement;
  String? title;
  String? artist;
  String? album;
  late String path;
  String? directory;
  String? mood;
  String? coverArtPath; 
}