import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:fqapp/models/chapter_media.dart';
import 'package:hive_ce/hive.dart';

import 'package:fqapp/models/media_item.dart';
import 'package:fqapp/services/audio_downloader.dart';
import 'package:fqapp/services/audio_download_store.dart';
import 'package:fqapp/services/comic_download_store.dart';
import 'package:fqapp/services/comic_downloads.dart';
import 'package:fqapp/services/cached_library.dart';
import 'package:fqapp/services/chapter_cache_store.dart';
import 'package:fqapp/services/download_resume_store.dart';
import 'package:fqapp/services/imported_book_store.dart';
import 'package:fqapp/services/shelf_store.dart';
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late ChapterCacheStore novels;
  late HiveAudioDownloadStore audio;
  late ComicDownloads comics;
  late CachedLibrary library;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('cached-library-');
    Hive.init(root.path);
    novels = ChapterCacheStore();
    audio = HiveAudioDownloadStore(directoryResolver: () async => root);
    comics = ComicDownloads(
      store: ComicDownloadStore(directoryResolver: () async => root),
      imageLoader: (_, _, _) async => const [
        ComicImage(url: 'https://example.test/page.png'),
      ],
      clientFactory: () => MockClient(
        (request) async => MockClient.pngResponse(request: request),
      ),
    );
    library = CachedLibrary(
      novels: novels,
      audio: audio,
      comics: comics,
    );
  });

  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  Future<File> sound(String tone) async {
    final file = File('${(await audio.directory()).path}/a__$tone.m4a');
    await file.writeAsBytes(List.filled(32, 2));
    await audio.ensureBook(
      CachedAudioBook(
        bookId: 'same',
        title: '听书',
        cover: '',
        toneId: tone,
        chapters: [
          Chapter(itemId: 'not-cached', title: '', volumeName: ''),
          Chapter(itemId: 'a', title: '音频', volumeName: ''),
        ],
      ),
    );
    await audio.saveChapter(
      CachedAudioChapter(
        bookId: 'same',
        itemId: 'a',
        toneId: tone,
        title: '音频',
        index: 1,
        keyHex: '',
        bytes: 32,
        filePath: file.path,
        cachedAt: 1,
      ),
    );
    return file;
  }

  Future<void> novel() async {
    await novels.saveBook(
      CachedBook(
        id: 'same',
        title: '小说',
        chapters: [Chapter(itemId: 'n', title: '正文', volumeName: '')],
      ),
    );
    await novels.write(
      bookId: 'same',
      chapterId: 'n',
      title: '正文',
      text: '正文',
      pinned: true,
    );
  }

  test(
    'merges existing stores and keeps colliding audio tones distinct',
    () async {
      await novel();
      await novels.saveOfflineIllustration(
        'same',
        'n',
        'https://images.example.test/chapter.png',
        Uint8List(4),
      );
      await sound('one');
      await sound('two');
      final snapshot = await library.load();
      expect(
        snapshot.entries.map((e) => e.item.kind),
        unorderedEquals(['book', 'audio', 'audio']),
      );
      expect(snapshot.entries.map((e) => e.key).toSet(), hasLength(3));
      expect(snapshot.bytes, 6 + 4 + 32 + 32);
      expect(snapshot.entries.every((e) => e.cachedIds.length == 1), isTrue);
      expect(snapshot.entries.last.firstCachedIndex, 1);
      expect(snapshot.entries.first.chapters.single.itemId, 'n');
    },
  );

  test(
    'comic downloads appear in cache inventory and deletion removes source files',
    () async {
      final item = MediaItem(
        id: 'shared-comic-id',
        title: '离线漫画',
        cover: '',
        author: '',
        badge: '',
        ep: '',
        kind: 'manga',
        source: 'comic-plugin',
      );
      final chapter = Chapter(
        itemId: 'comic-chapter',
        title: '第一话',
        volumeName: '',
      );
      await comics.enqueue(item, [chapter], catalogue: [chapter]);
      final stopwatch = Stopwatch()..start();
      while (comics.value.single.status != ComicDownloadStatus.completed) {
        if (stopwatch.elapsed > const Duration(seconds: 3)) {
          throw StateError('Comic download did not finish');
        }
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }

      final snapshot = await library.load();
      final entry = snapshot.entries.singleWhere(
        (value) => value.item.kind == 'manga',
      );
      expect(entry.item.source, 'comic-plugin');
      expect(entry.progress, '1 话');
      expect(entry.bytes, greaterThan(0));

      await library.remove(entry);
      expect(await comics.store.summary(item), isNull);
    },
  );

  test(
    'filters missing and truncated files and cleans their original records',
    () async {
      final missing = await sound('gone');
      await missing.delete();
      final truncated = await sound('one');
      await truncated.writeAsBytes([1]);
      await sound('kept');
      final snapshot = await library.load();
      expect(snapshot.entries.map((e) => e.toneId), ['kept']);
      expect(snapshot.bytes, 32);
      expect(await audio.chapter('a', toneId: 'gone'), isNull);
      expect(await audio.chapter('a', toneId: 'one'), isNull);
    },
  );

  test(
    'a catalogue with a deleted body box cannot advertise readable chapters',
    () async {
      await novel();
      await Hive.close();
      await Hive.deleteBoxFromDisk('chapter_cache_v1');
      expect((await library.load()).entries, isEmpty);
      expect((await novels.stats()).chapterCount, 0);
      expect(await novels.cachedChapterIds('same'), isEmpty);
      expect(await novels.savedCatalogue('same'), isNotNull);
    },
  );

  test(
    'lazy reconciliation reads persisted bodies and repairs a same-count wrong index',
    () async {
      await novel();
      final catalog = Hive.box<dynamic>('chapter_cache_catalog_v1');
      final raw = Map<String, dynamic>.from(catalog.get('book:same'));
      raw['cachedChapterIds'] = ['wrong'];
      raw['cachedByteCount'] = 1000;
      await catalog.put('book:same', raw);
      await Hive.close();
      final snapshot = await library.load();
      expect(snapshot.entries.single.cachedIds, {'n'});
      expect(snapshot.bytes, 6);
      expect(Hive.isBoxOpen('chapter_cache_v1'), isFalse);
    },
  );

  test(
    'deletion updates item counts and byte totals without removing another tone',
    () async {
      await novel();
      final one = await sound('one');
      final two = await sound('two');
      var snapshot = await library.load();
      await library.remove(
        snapshot.entries.firstWhere((e) => e.toneId == 'one'),
      );
      snapshot = await library.load();
      expect(snapshot.entries, hasLength(2));
      expect(snapshot.bytes, 6 + 32);
      expect(await one.exists(), isFalse);
      expect(await two.exists(), isTrue);
      for (final entry in snapshot.entries) {
        await library.remove(entry);
      }
      snapshot = await library.load();
      expect(snapshot.entries, isEmpty);
      expect(snapshot.bytes, 0);
      expect(await two.exists(), isFalse);
    },
  );

  test(
    'clear all removes cache owners and preserves source data and progress',
    () async {
      await novel();
      await sound('one');

      final history = await Hive.openBox<dynamic>('history');
      await history.put('same', {
        'id': 'same',
        'kind': 'book',
        'chapterId': 'n',
        'position': 42.0,
      });
      await ShelfStore.instance.init();
      final shelfItem = MediaItem(
        id: 'same',
        title: '小说',
        cover: '',
        author: '',
        badge: '',
        ep: '',
        kind: 'book',
      );
      await ShelfStore.instance.add(shelfItem);
      final importedStore = ImportedBookStore(
        rootDirectoryProvider: () async => root,
      );
      final imported = await importedStore.importBytes(
        fileName: '本地导入.txt',
        bytes: Uint8List.fromList(utf8.encode('本地导入\n第一章\n原书正文')),
      );

      await library.clearAll();

      expect((await library.load()).entries, isEmpty);
      expect(history.get('same')['position'], 42.0);
      expect(ShelfStore.instance.containsItem(shelfItem), isTrue);
      expect(await importedStore.book(imported.id), isNotNull);
      expect(
        await importedStore.chapterText(
          imported.id,
          imported.chapters.single.itemId,
        ),
        contains('原书正文'),
      );
    },
  );

  test('audio cache deletion waits for its active download cleanup', () async {
    final file = await sound('one');
    final entry = (await library.load()).entries.single;
    final releaseCleanup = Completer<void>();
    final downloader = _WaitingAudioDownloader(
      store: audio,
      tasks: [
        const AudioDownloadTask(
          bookId: 'same',
          itemId: 'a',
          toneId: 'one',
          title: '音频',
          index: 0,
          status: AudioDownloadStatus.downloading,
        ),
      ],
      cleanup: releaseCleanup.future,
    );
    addTearDown(downloader.dispose);
    final withDownloader = CachedLibrary(
      novels: novels,
      audio: audio,
      audioDownloader: downloader,
    );

    final removing = withDownloader.remove(entry);
    await Future<void>.delayed(Duration.zero);
    expect(file.existsSync(), isTrue);
    expect(await audio.chapter('a', toneId: 'one'), isNotNull);
    releaseCleanup.complete();
    await removing;

    expect(file.existsSync(), isFalse);
    expect(await audio.chapter('a', toneId: 'one'), isNull);
  });

  test(
    'one unavailable store preserves other sources and reports partial data',
    () async {
      await sound('one');
      final partial = CachedLibrary(
        novels: _UnavailableNovels(),
        audio: audio,
        comics: comics,
      );
      final snapshot = await partial.load();
      expect(snapshot.entries.map((entry) => entry.item.kind), ['audio']);
      expect(snapshot.bytes, 32);
      expect(snapshot.failedKinds, {'小说'});
    },
  );
}

class _UnavailableNovels extends ChapterCacheStore {
  @override
  Future<List<CachedBookSummary>> verifiedBooks() =>
      Future.error(StateError('Unavailable key'));
}

class _WaitingAudioDownloader extends AudioDownloader {
  _WaitingAudioDownloader({
    required AudioDownloadStore store,
    required this.tasks,
    required this.cleanup,
  }) : super(store: store, resumeStore: DownloadResumeStore.memory());

  final List<AudioDownloadTask> tasks;
  final Future<void> cleanup;

  @override
  List<AudioDownloadTask> get value => tasks;

  @override
  Future<void> discardAndWait(String itemId, {String toneId = ''}) => cleanup;
}
