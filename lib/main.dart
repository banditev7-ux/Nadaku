import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

void main() => runApp(MaterialApp(
      title: 'NadaKu',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: Colors.black,
          colorScheme: const ColorScheme.dark(primary: Colors.white, onPrimary: Colors.black)),
      home: const Home(),
    ));

const audioTypes = ['mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac'];

String nameOf(File f) => f.path.split('/').last;
String stem(File f) {
  final n = nameOf(f);
  final dot = n.lastIndexOf('.');
  return dot < 0 ? n : n.substring(0, dot);
}

String extOf(String n) => n.split('.').last.toLowerCase();

Widget glass({required Widget child, double radius = 24}) => ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white24),
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Colors.white.withOpacity(0.18), Colors.white.withOpacity(0.04)]),
          ),
          child: Material(color: Colors.transparent, child: child),
        ),
      ),
    );

Widget orb(double size, Alignment at) => Align(
      alignment: at,
      child: Container(
        width: size,
        height: size,
        decoration: const BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [Colors.white38, Colors.transparent])),
      ),
    );

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final player = AudioPlayer();
  List<File> songs = [];
  List<MapEntry<Duration, String>> lines = [];
  File? current;
  bool full = false;

  @override
  void initState() {
    super.initState();
    load();
    player.processingStateStream.listen((s) {
      if (s == ProcessingState.completed) skip(1);
    });
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  Future<Directory> folder() async {
    final root = await getApplicationDocumentsDirectory();
    return Directory('${root.path}/lagu').create(recursive: true);
  }

  Future<void> load() async {
    final dir = await folder();
    final found = dir.listSync().whereType<File>().where((f) => audioTypes.contains(extOf(f.path))).toList()
      ..sort((a, b) => nameOf(a).toLowerCase().compareTo(nameOf(b).toLowerCase()));
    if (mounted) setState(() => songs = found);
  }

  Future<void> add() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res == null) return;
    final dir = await folder();
    for (final f in res.files) {
      final ext = extOf(f.name);
      if (f.path != null && (ext == 'lrc' || audioTypes.contains(ext))) {
        await File(f.path!).copy('${dir.path}/${f.name}');
      }
    }
    await load();
    if (current != null) await readLyrics(current!);
  }

  Future<void> readLyrics(File song) async {
    final dot = song.path.lastIndexOf('.');
    final file = File('${song.path.substring(0, dot)}.lrc');
    final out = <MapEntry<Duration, String>>[];
    if (await file.exists()) {
      final tag = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\]');
      final src = utf8.decode(await file.readAsBytes(), allowMalformed: true);
      for (final row in const LineSplitter().convert(src)) {
        for (final m in tag.allMatches(row)) {
          final ms = int.parse(m[1]!) * 60000 + (double.parse(m[2]!) * 1000).round();
          out.add(MapEntry(Duration(milliseconds: ms), row.replaceAll(tag, '').trim()));
        }
      }
      out.sort((a, b) => a.key.compareTo(b.key));
    }
    if (mounted) setState(() => lines = out);
  }

  Future<void> play(File song) async {
    setState(() => current = song);
    await readLyrics(song);
    try {
      await player.setFilePath(song.path);
      player.play();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Lagu ini tidak bisa diputar.')));
      }
    }
  }

  void skip(int step) {
    if (current == null || songs.isEmpty) return;
    final i = songs.indexWhere((s) => s.path == current!.path);
    play(songs[(i + step) % songs.length]);
  }

  Future<void> remove(File song) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.grey.shade900,
        title: const Text('Hapus dari NadaKu?'),
        content: Text(stem(song)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Hapus')),
        ],
      ),
    );
    if (yes != true) return;
    if (current?.path == song.path) {
      await player.stop();
      setState(() {
        current = null;
        full = false;
      });
    }
    await song.delete();
    await load();
  }

  Widget playButton(double size) => StreamBuilder<bool>(
        stream: player.playingStream,
        builder: (context, s) => IconButton.filled(
            iconSize: size,
            icon: Icon(s.data == true ? Icons.pause : Icons.play_arrow),
            onPressed: () => s.data == true ? player.pause() : player.play()),
      );

  Widget library() => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
          child: Row(children: [
            const Expanded(
                child: Text('NadaKu', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold))),
            glass(child: IconButton(onPressed: add, icon: const Icon(Icons.add))),
          ]),
        ),
        Expanded(
          child: songs.isEmpty
              ? const Center(child: Text('Ketuk + untuk menambah lagu dan file .lrc.'))
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: songs.length,
                  itemBuilder: (context, i) {
                    final on = songs[i].path == current?.path;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: glass(
                        radius: 18,
                        child: ListTile(
                          leading: Icon(on ? Icons.graphic_eq : Icons.music_note),
                          title: Text(stem(songs[i]),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: on ? FontWeight.bold : FontWeight.normal)),
                          onTap: () => play(songs[i]),
                          onLongPress: () => remove(songs[i]),
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (current != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: glass(
              child: ListTile(
                onTap: () => setState(() => full = true),
                title: Text(stem(current!), maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: const Text('Ketuk untuk lirik'),
                trailing: playButton(24),
              ),
            ),
          ),
      ]);

  Widget nowPlaying() => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          Row(children: [
            IconButton(
                onPressed: () => setState(() => full = false),
                icon: const Icon(Icons.keyboard_arrow_down)),
            Expanded(
                child: Text(stem(current!),
                    textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 48),
          ]),
          Expanded(
            child: StreamBuilder<Duration>(
              stream: player.positionStream,
              builder: (context, snap) {
                final pos = snap.data ?? Duration.zero;
                final total = (player.duration ?? Duration.zero).inMilliseconds.toDouble();
                final max = total > 0 ? total : 1.0;
                final i = lines.lastIndexWhere((l) => l.key <= pos);
                return Column(children: [
                  Expanded(
                    child: lines.isEmpty
                        ? const Center(child: Text('Belum ada lirik untuk lagu ini.'))
                        : SingleChildScrollView(
                            child: Column(children: [
                              const SizedBox(height: 48),
                              for (var n = i - 2; n <= i + 4; n++)
                                if (n >= 0 && n < lines.length)
                                  Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 10),
                                    child: Text(lines[n].value,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                            fontSize: n == i ? 28 : 18,
                                            fontWeight: n == i ? FontWeight.bold : FontWeight.normal,
                                            color: n == i ? Colors.white : Colors.white38)),
                                  ),
                            ]),
                          ),
                  ),
                  glass(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(children: [
                        Slider(
                          max: max,
                          value: pos.inMilliseconds.toDouble().clamp(0.0, max),
                          onChanged: (v) => player.seek(Duration(milliseconds: v.toInt())),
                        ),
                        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                          IconButton(onPressed: () => skip(-1), icon: const Icon(Icons.skip_previous)),
                          playButton(40),
                          IconButton(onPressed: () => skip(1), icon: const Icon(Icons.skip_next)),
                        ]),
                      ]),
                    ),
                  ),
                ]);
              },
            ),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !full,
        onPopInvoked: (didPop) {
          if (!didPop) setState(() => full = false);
        },
        child: Scaffold(
          body: Stack(children: [
            orb(360, const Alignment(-1.6, -0.8)),
            orb(300, const Alignment(1.7, 0.1)),
            orb(340, const Alignment(-0.6, 1.3)),
            SafeArea(child: full && current != null ? nowPlaying() : library()),
          ]),
        ),
      );
}
