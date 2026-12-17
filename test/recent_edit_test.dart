import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:fqapp/services/library_store.dart';
import 'package:fqapp/services/media_history_store.dart';

/// F08：最近页的编辑/选择/删除。
///
/// 官方依据：
/// - `Me()` 进编辑、`Le()` 完成、`Ke()` 全选/取消全选（`bf()` 把文案换成
///   `wp`「取消全选」/`a5`「全选」）
/// - `ue()` 删除前先弹确认框（`Te()`：标题 `bb6`「确定删除浏览历史吗？」、
///   确认 `bil`「确认」、取消 `biu`「取消」，`setCancelable(false)`）
/// - 成功后 Toast「删除成功」（`:848`），失败「删除失败」（`:204`）
void main() {
  group('LibraryStore 精确删除', () {
    test('removes only the selected record', () async {
      SharedPreferences.setMockInitialValues({});
      final store = LibraryStore.instance;
      final dir = await _tempDir('fqapp-recent-delete');
      Hive.init(dir.path);
      await store.init();
      await store.clearHistory();
      await store.addHistory({
        'id': 'a',
        'kind': 'book',
        'source': 'fanqie',
        'title': 'A',
      });
      await store.addHistory({
        'id': 'b',
        'kind': 'manga',
        'source': 'fanqie',
        'title': 'B',
      });
      await store.addHistory({
        'id': 'c',
        'kind': 'audio',
        'source': 'fanqie',
        'title': 'C',
      });
      final removed = await store.removeHistoryEntries([
        (contentId: 'a', kind: 'book', source: 'fanqie'),
      ]);
      expect(removed, greaterThan(0));
      expect(store.historyEntry('a'), completion(isNull));
      // 未选中的记录必须原样保留。
      expect((await store.historyEntry('b'))?['title'], 'B');
      expect((await store.historyEntry('c'))?['title'], 'C');
    });

    test('kind and source are part of the identity', () async {
      SharedPreferences.setMockInitialValues({});
      final store = LibraryStore.instance;
      final dir = await _tempDir('fqapp-recent-delete-kind');
      Hive.init(dir.path);
      await store.init();
      await store.clearHistory();
      // 真实路径是作用域 store（同一条作品可能在不同媒体作用域各有一条记录）。
      await scopedHistoryStore(store, 'manga').addHistory({
        'id': 'x',
        'kind': 'manga',
        'source': 'fanqie',
        'title': 'V',
      });
      await scopedHistoryStore(store, 'audio').addHistory({
        'id': 'x',
        'kind': 'audio',
        'source': 'fanqie',
        'title': 'M',
      });
      await store.addHistory({
        'id': 'x',
        'kind': 'book',
        'source': 'fanqie',
        'title': 'F',
      });
      await store.addHistory({
        'id': 'shuqi:x',
        'bookId': 'shuqi:x',
        'contentId': 'x',
        'kind': 'book',
        'source': 'shuqi',
        'title': 'S',
      });
      await store.removeHistoryEntries([
        (contentId: 'x', kind: 'audio', source: 'fanqie'),
      ]);
      var remaining = store.historySnapshot();
      expect(remaining.length, 3);
      expect(
        remaining.map((entry) => entry['title']),
        containsAll(['V', 'F', 'S']),
      );

      await store.removeHistoryEntry('x', 'book', source: 'shuqi');
      remaining = store.historySnapshot();
      expect(remaining.length, 2);
      expect(remaining.map((entry) => entry['title']), containsAll(['V', 'F']));
    });

    test('a missing record reports zero removals', () async {
      SharedPreferences.setMockInitialValues({});
      final store = LibraryStore.instance;
      final dir = await _tempDir('fqapp-recent-delete-missing');
      Hive.init(dir.path);
      await store.init();
      await store.clearHistory();
      expect(await store.removeHistoryEntry('nope', 'book'), isFalse);
    });
  });
}

Future<Directory> _tempDir(String prefix) async {
  final root = Directory.systemTemp;
  return root.createTemp(prefix);
}
