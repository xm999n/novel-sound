import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/media_item.dart';
import 'audio_downloader.dart';
import 'audio_download_store.dart';
import 'chapter_download.dart';
import 'chapter_cache_store.dart';
import 'comic_downloads.dart';
import 'download_resume_store.dart';
import 'shelf_store.dart';

/// A transient projection of the three existing stores, never a new cache log.
class CachedContent {
  const CachedContent({
    required this.item,
    required this.chapters,
    required this.cachedIds,
    required this.bytes,
    this.pinned = false,
    this.downloading = false,
    this.toneId,
  });

  final MediaItem item;
  final List<Chapter> chapters;
  final Set<String> cachedIds;
  final int bytes;
  final bool pinned;
  final bool downloading;
  final String? toneId;

  String get key => item.kind == 'manga'
      ? '${item.kind}:${item.id}:${item.source}'
      : '${item.kind}:${item.id}:${toneId ?? ''}';
  String get progress =>
      '${cachedIds.length} ${item.kind == 'manga' ? '话' : '章'}';
  int get firstCachedIndex =>
      chapters.indexWhere((chapter) => cachedIds.contains(chapter.itemId));
}

class CachedLibrarySnapshot {
  const CachedLibrarySnapshot(this.entries, {this.failedKinds = const {}});
  final List<CachedContent> entries;
  final Set<String> failedKinds;
  int get bytes => entries.fold(0, (sum, entry) => sum + entry.bytes);
}

class CachedLibrary {
  CachedLibrary({
    ChapterCacheStore? novels,
    HiveAudioDownloadStore? audio,
    AudioDownloader? audioDownloader,
    ComicDownloads? comics,
  }) : novels = novels ?? ChapterCacheStore.instance,
       audio = audio ?? HiveAudioDownloadStore.instance,
       audioDownloader =
           audioDownloader ??
           (audio == null
               ? AudioDownloader.instance
               : AudioDownloader(
                   store: audio,
                   resumeStore: DownloadResumeStore.memory(),
                 )),
       comics = comics ?? ComicDownloads.instance;

  final ChapterCacheStore novels;
  final HiveAudioDownloadStore audio;
  final AudioDownloader audioDownloader;
  final ComicDownloads comics;

  late final Listenable changes = Listenable.merge([
    novels.changes,
    audio.changes,
    comics.inventoryChanges,
  ]);

  static MediaItem _item(String id, String title, String cover, String kind) =>
      MediaItem(
        id: id,
        title: title,
        cover: cover,
        author: '',
        badge: '',
        ep: '',
        kind: kind,
      );

  /// Missing/truncated media is removed through its original owner. In-flight
  /// `.part` files and recovery journals are deliberately not playable entries.
  Future<CachedLibrarySnapshot> load() async {
    final entries = <CachedContent>[];
    final failedKinds = <String>{};
    try {
      entries.addAll(await _novels());
    } catch (_) {
      failedKinds.add('小说');
    }
    try {
      entries.addAll(await _comics());
    } catch (_) {
      failedKinds.add('漫画');
    }
    try {
      entries.addAll(await _audio());
    } catch (_) {
      failedKinds.add('听书');
    }
    return CachedLibrarySnapshot(
      List.unmodifiable(entries),
      failedKinds: Set.unmodifiable(failedKinds),
    );
  }

  Future<List<CachedContent>> _novels() async {
    final entries = <CachedContent>[];
    final summaries = await novels.verifiedBooks();
    if (summaries.isEmpty) return entries;
    Map<String, int> imageBytes = const {};
    try {
      imageBytes = await novels.offlineIllustrationBytes(
        summaries.map((summary) => summary.book.id),
      );
    } catch (_) {
      // Keep readable chapter inventory visible if the image index is damaged.
    }
    for (final summary in summaries) {
      entries.add(
        CachedContent(
          item: _item(
            summary.book.id,
            summary.book.title,
            summary.book.cover,
            'book',
          ),
          chapters: summary.book.chapters,
          cachedIds: await novels.cachedChapterIds(summary.book.id),
          bytes: summary.stats.byteCount + (imageBytes[summary.book.id] ?? 0),
          pinned: summary.pinned,
        ),
      );
    }
    return entries;
  }

  Future<List<CachedContent>> _audio() async {
    final entries = <CachedContent>[];
    final downloader = audioDownloader;
    for (final summary in await audio.books()) {
      final valid = <CachedAudioChapter>[];
      var bytes = 0;
      for (final chapter in summary.chapters) {
        final size = await _fileBytes(chapter.filePath, chapter.bytes);
        if (size == null) {
          await audio.removeChapter(chapter.itemId, toneId: chapter.toneId);
        } else {
          valid.add(chapter);
          bytes += size;
        }
      }
      if (valid.isEmpty) continue;
      final book = summary.book;
      entries.add(
        CachedContent(
          item: _item(book.bookId, book.title, book.cover, 'audio'),
          chapters: _withMissingChapters(book.chapters, [
            for (final c in valid)
              Chapter(itemId: c.itemId, title: c.title, volumeName: ''),
          ]),
          cachedIds: {for (final c in valid) c.itemId},
          bytes: bytes,
          toneId: book.toneId,
          downloading: downloader.value.any(
            (task) =>
                task.bookId == book.bookId &&
                task.toneId == book.toneId &&
                task.status == AudioDownloadStatus.downloading,
          ),
        ),
      );
    }
    return entries;
  }

  Future<List<CachedContent>> _comics() async {
    final entries = <CachedContent>[];
    for (final summary in await comics.store.summaries()) {
      if (summary.bytes <= 0) continue;
      entries.add(
        CachedContent(
          item: summary.item,
          chapters: summary.chapters,
          cachedIds: summary.completed,
          bytes: summary.bytes,
          downloading: comics.value.any(
            (task) =>
                task.item.id == summary.item.id &&
                task.item.source == summary.item.source &&
                task.status == ComicDownloadStatus.downloading,
          ),
        ),
      );
    }
    return entries;
  }

  static List<Chapter> _withMissingChapters(
    List<Chapter> saved,
    List<Chapter> cached,
  ) {
    final known = saved.map((c) => c.itemId).toSet();
    return [...saved, ...cached.where((c) => !known.contains(c.itemId))];
  }

  static Future<int?> _fileBytes(String path, int expected) async {
    try {
      final stat = await File(path).stat();
      return stat.type == FileSystemEntityType.file &&
              expected > 0 &&
              stat.size == expected
          ? stat.size
          : null;
    } on FileSystemException {
      return null;
    }
  }

  Future<void> remove(CachedContent entry) async {
    switch (entry.item.kind) {
      case 'manga':
        await comics.removeBookAndWait(entry.item);
        return;
      case 'book':
        await WholeBookDownload.cancelAndWaitForBook(entry.item.id);
        await novels.clear(bookId: entry.item.id);
        return;
      case 'audio':
        final downloader = audioDownloader;
        await downloader.removeBookAndWait(
          bookId: entry.item.id,
          toneId: entry.toneId!,
          itemIds: entry.cachedIds,
          removeStore: () =>
              audio.removeBook(entry.item.id, toneId: entry.toneId!),
        );
        return;
      default:
        return;
    }
  }

  Future<void> clearKind(String kind) async {
    if (kind == 'manga') {
      await comics.clearKindAndWait();
      return;
    }
    if (kind == 'book') {
      final activeBook = WholeBookDownload.active?.book.id;
      if (activeBook != null) {
        await WholeBookDownload.cancelAndWaitForBook(activeBook);
      }
      await novels.clear();
      return;
    }
    if (kind == 'audio') {
      final downloader = audioDownloader;
      await downloader.clearAllAndWait(
        removeStore: () async {
          final summaries = await audio.books();
          for (final summary in summaries) {
            await audio.removeBook(
              summary.book.bookId,
              toneId: summary.book.toneId,
            );
          }
        },
      );
      return;
    }
  }

  Future<void> clearAll() async {
    final activeBook = WholeBookDownload.active?.book.id;
    if (activeBook != null) {
      await WholeBookDownload.cancelAndWaitForBook(activeBook);
    }
    final audioClear = audioDownloader.clearAllAndWait(
      removeStore: () async {
        final summaries = await audio.books();
        for (final summary in summaries) {
          await audio.removeBook(
            summary.book.bookId,
            toneId: summary.book.toneId,
          );
        }
      },
    );
    final comicClear = comics.clearAllAndWait();
    await Future.wait([audioClear, comicClear, novels.clear()]);
  }
}
