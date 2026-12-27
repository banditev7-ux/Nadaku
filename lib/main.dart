import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:just_audio/just_audio.dart';

void main() => runApp(MaterialApp(
      title: 'NadaKu',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF00796B), brightness: Brightness.dark),
      home: const Home(),
    ));

class Line {
  Line(this.at, this.text);
  final Duration at;
  final String text;
}

List<Line> parseLrc(String src) {
  final tag = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\]');
  final out = <Line>[];
  for (final row in const LineSplitter().convert(src)) {
    final text = row.replaceAll(tag, '').trim();
    for (final m in tag.allMatches(row)) {
      final ms = int.parse(m[1]!) * 60000 + (double.parse(m[2]!) * 1000).round();
      out.add(Line(Duration(milliseconds: ms), text));
    }
  }
  return out..sort((a, b) => a.at.compareTo(b.at));
}

String base(String name) {
  final dot = name.lastIndexOf('.');
  return (dot < 0 ? name : name.substring(0, dot)).toLowerCase();
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final player = AudioPlayer();
  final songs = <PlatformFile>[];
  final lyrics = <String, List<Line>>{};
  int current = -1;

  @override
  void initState() {
    super.initState();
    player.processingStateStream.listen((s) {
      if (s == ProcessingState.completed && current + 1 < songs.length) play(current + 1);
    });
  }

  @override
  void dispose() {
    player.dispose();
    super.dispose();
  }

  void say(String msg) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> add() async {
    final res = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (res == null) return;
    for (final f in res.files) {
      if (f.path == null) continue;
      final ext = (f.extension ?? '').toLowerCase();
      if (ext == 'lrc') {
        final bytes = await File(f.path!).readAsBytes();
        lyrics[base(f.name)] = parseLrc(utf8.decode(bytes, allowMalformed: true));
      } else if (['mp3', 'm4a', 'aac', 'wav', 'ogg', 'flac'].contains(ext)) {
        songs.add(f);
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> play(int i) async {
    setState(() => current = i);
    try {
      await player.setFilePath(songs[i].path!);
      player.play();
    } catch (_) {
      say('Lagu ini tidak bisa diputar. Coba file lain.');
    }
  }

  String clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Widget lyricView(Duration pos) {
    final lines = lyrics[base(songs[current].name)] ?? [];
    if (lines.isEmpty) {
      return const Center(child: Text('Belum ada lirik. Tambahkan file .lrc bernama sama.'));
    }
    final i = lines.lastIndexWhere((l) => l.at <= pos);
    String at(int n) => n >= 0 && n < lines.length ? lines[n].text : '';
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      for (var n = i - 1; n <= i + 2; n++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 16),
          child: Text(at(n),
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                  fontSize: n == i ? 22 : 15,
                  color: n == i ? Colors.tealAccent : Colors.white54)),
        ),
    ]);
  }

  Widget controls() => StreamBuilder<Duration>(
        stream: player.positionStream,
        builder: (context, snap) {
          final pos = snap.data ?? Duration.zero;
          final total = player.duration ?? Duration.zero;
          final max = total.inMilliseconds.toDouble();
          return Column(children: [
            SizedBox(height: 180, child: lyricView(pos)),
            Slider(
              max: max > 0 ? max : 1,
              value: pos.inMilliseconds.toDouble().clamp(0, max > 0 ? max : 1),
              onChanged: (v) => player.seek(Duration(milliseconds: v.toInt())),
            ),
            Text('${clock(pos)} / ${clock(total)}'),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(
                  icon: const Icon(Icons.skip_previous),
                  onPressed: current > 0 ? () => play(current - 1) : null),
              StreamBuilder<bool>(
                stream: player.playingStream,
                builder: (context, s) => IconButton.filled(
                    iconSize: 36,
                    icon: Icon(s.data == true ? Icons.pause : Icons.play_arrow),
                    onPressed: () => s.data == true ? player.pause() : player.play()),
              ),
              IconButton(
                  icon: const Icon(Icons.skip_next),
                  onPressed: current + 1 < songs.length ? () => play(current + 1) : null),
            ]),
          ]);
        },
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('NadaKu')),
        floatingActionButton: current < 0
            ? FloatingActionButton.extended(
                onPressed: add, icon: const Icon(Icons.add), label: const Text('Tambah lagu'))
            : null,
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: songs.isEmpty
                  ? const Center(child: Text('Pilih lagu (dan file .lrc) dari HP kamu.'))
                  : ListView.builder(
                      itemCount: songs.length,
                      itemBuilder: (context, i) => ListTile(
                        leading: const Icon(Icons.music_note),
                        title: Text(songs[i].name),
                        selected: i == current,
                        onTap: () => play(i),
                      ),
                    ),
            ),
            if (current >= 0) ...[
              TextButton(onPressed: add, child: const Text('Tambah lagu')),
              controls(),
            ],
          ]),
        ),
      );
}
