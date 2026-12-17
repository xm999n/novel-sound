import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:fqapp/services/api_client.dart';

/// 听书 feed 是两段接口：`bookapi/bookmall/tab` 只给出这个 tab 的 cell
/// （`cell_id_str`）和 session，卡片本体由 `bookapi/bookmall/cell/change` 返回。
/// 这里钉住调用形状，以及非听书 tab 只走第一段的约定。
void main() {
  late List<String> calls;

  ApiClient buildTabClient(String body) {
    calls = <String>[];
    return ApiClient(
      baseUrl: 'http://backend.invalid',
      client: MockClient((request) async {
        calls.add(request.url.toString());
        return http.Response.bytes(utf8.encode(body), 200);
      }),
    );
  }

  test('非听书 tab 只打第一段', () async {
    final client = buildTabClient(jsonEncode({'code': 0, 'data': {}}));

    await client.homepagePage(tabType: 2, offset: 0);

    expect(calls, hasLength(1));
    expect(calls.single, contains('/recommend/homepage'));
  });

  /// 听书 `cell/change` 的真实形状：337 爆款网文听听看 → 338 猜你喜欢 →
  /// 339 → book_data[]，每页 12 张（这里用 2 张缩小夹具）。
  String audioFeedBody(int offset, {bool hasMore = true}) => jsonEncode({
    'code': 0,
    'data': {
      'next_offset': offset + 2,
      'has_more': hasMore,
      'session_id': 'audio-session',
      'cell_view': {
        'cell_id': 6817992611702243336,
        'cell_id_str': '6817992611702243336',
        'show_type': 337,
        'cell_name': '爆款网文听听看',
        'cell_data': [
          {
            'show_type': 338,
            'cell_name': '猜你喜欢',
            'cell_data': [
              for (var index = 0; index < 2; index++)
                {
                  'show_type': 339,
                  'cell_name': '',
                  'book_data': [
                    {
                      'book_id': 'audio-${offset + index}',
                      'book_name': '听书 ${offset + index}',
                      'author': '作者${offset + index}',
                      'thumb_url': 'https://example.invalid/audio.jpg',
                      'category': '悬疑',
                      'serial_count': '100',
                    },
                  ],
                },
            ],
          },
        ],
      },
    },
  });

  String audioTabBody() => jsonEncode({
    'code': 0,
    'data': {
      'tab_index': 1,
      'tab_item': [
        {'tab_type': 2, 'title': '推荐', 'cell_id_str': 'wrong-cell-id'},
        {
          'tab_type': 5,
          'title': '听书',
          'session_id': 'tab-session',
          'cell_id_str': '6817992611702243336',
        },
      ],
    },
  });

  ApiClient buildAudioClient({
    bool feedWorks = true,
    bool hasMore = true,
    bool withCellId = true,
  }) {
    calls = <String>[];
    return ApiClient(
      baseUrl: 'http://backend.invalid',
      client: MockClient((request) async {
        calls.add(request.url.toString());
        if (request.url.path.endsWith('/recommend/homepage')) {
          final body = withCellId
              ? audioTabBody()
              : jsonEncode({
                  'code': 0,
                  'data': {
                    'tab_index': 1,
                    'tab_item': [
                      {'tab_type': 2, 'title': '推荐'},
                      {'tab_type': 5, 'title': '听书'},
                    ],
                  },
                });
          return http.Response.bytes(utf8.encode(body), 200);
        }
        if (!feedWorks) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({'code': 101116})),
            200,
          );
        }
        final offset =
            int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
        return http.Response.bytes(
          utf8.encode(audioFeedBody(offset, hasMore: hasMore)),
          200,
        );
      }),
    );
  }

  test('听书首屏走 series-feed，参数与 HAR 对齐并保留 337 区块', () async {
    final client = buildAudioClient();

    final page = await client.homepagePage(tabType: 5, offset: 0);

    expect(calls, hasLength(2));
    expect(calls.first, contains('/recommend/homepage'));
    expect(calls.first, contains('tab_type=5'));
    final series = Uri.parse(calls.last);
    expect(series.path, endsWith('/recommend/series-feed'));
    final query = series.queryParameters;
    expect(query['cell_id'], '6817992611702243336');
    expect(query['tab_type'], '5');
    expect(query['client_template'], '12');
    expect(query['client_req_type'], '2');
    expect(query['offset'], '0');
    expect(query['unlimited_selector_change_type'], '1');
    expect(query['change_type'], '0');
    expect(query['algo_type'], '167');
    expect(query['session_id'], 'tab-session');

    expect(page.items.map((item) => item.id), ['audio-0', 'audio-1']);
    expect(page.items.every((item) => item.kind == 'audio'), isTrue);
    expect(page.nextOffset, 2);
    expect(page.sessionId, 'audio-session');
    expect(page.cells, hasLength(1));
    expect(page.cells.single.showType, 337);
    expect(page.cells.single.name, '爆款网文听听看');
    expect(page.cells.single.flatten().map((item) => item.id), [
      'audio-0',
      'audio-1',
    ]);
  });

  test('听书翻页只打 series-feed，带 next_offset 与 session 游标', () async {
    final client = buildAudioClient();
    await client.homepagePage(tabType: 5, offset: 0);
    calls.clear();

    final page = await client.homepagePage(
      tabType: 5,
      offset: 2,
      sessionId: 'audio-session',
    );

    expect(calls, hasLength(1));
    expect(calls.single, contains('/recommend/series-feed'));
    final query = Uri.parse(calls.single).queryParameters;
    expect(query['cell_id'], '6817992611702243336');
    expect(query['tab_type'], '5');
    expect(query['client_template'], '12');
    expect(query['offset'], '2');
    expect(query['unlimited_selector_change_type'], '1');
    expect(query['session_id'], 'audio-session');
    expect(page.items.map((item) => item.id), ['audio-2', 'audio-3']);
    expect(page.nextOffset, 4);
    expect(page.sessionId, 'audio-session');
  });

  test('听书续页第二段失败直接抛错，不退回首屏数据', () async {
    var feedWorks = true;
    calls = <String>[];
    final client = ApiClient(
      baseUrl: 'http://backend.invalid',
      client: MockClient((request) async {
        calls.add(request.url.toString());
        if (request.url.path.endsWith('/recommend/homepage')) {
          return http.Response.bytes(utf8.encode(audioTabBody()), 200);
        }
        if (!feedWorks) {
          return http.Response.bytes(
            utf8.encode(jsonEncode({'code': 101116})),
            200,
          );
        }
        final offset =
            int.tryParse(request.url.queryParameters['offset'] ?? '0') ?? 0;
        return http.Response.bytes(utf8.encode(audioFeedBody(offset)), 200);
      }),
    );
    await client.homepagePage(tabType: 5, offset: 0);
    calls.clear();
    feedWorks = false;

    await expectLater(
      client.homepagePage(tabType: 5, offset: 2, sessionId: 'audio-session'),
      throwsA(isA<Exception>()),
    );

    expect(calls, hasLength(1));
    expect(calls.single, contains('/recommend/series-feed'));
    expect(calls.single, isNot(contains('/recommend/homepage')));
  });

  test('听书首屏第二段失败直接抛错，不退回首屏', () async {
    final client = buildAudioClient(feedWorks: false);

    await expectLater(
      client.homepagePage(tabType: 5, offset: 0),
      throwsA(isA<Exception>()),
    );

    expect(calls, hasLength(2));
    expect(calls.first, contains('/recommend/homepage'));
    expect(calls.last, contains('/recommend/series-feed'));
  });

  test('听书 has_more=false 时不返回下一页游标', () async {
    final page = await buildAudioClient(
      hasMore: false,
    ).homepagePage(tabType: 5, offset: 0);

    expect(page.items, hasLength(2));
    expect(page.nextOffset, isNull);
  });

  test('听书首屏缺少 cell_id 时直接报错', () async {
    final client = buildAudioClient(withCellId: false);

    await expectLater(
      client.homepagePage(tabType: 5, offset: 0),
      throwsA(isA<StateError>()),
    );
    expect(calls, hasLength(1));
    expect(calls.single, contains('/recommend/homepage'));
  });

  test('听书翻页缺少 cell_id 时直接报错，不退回第一段', () async {
    final client = buildAudioClient();

    await expectLater(
      client.homepagePage(tabType: 5, offset: 2, sessionId: 'audio-session'),
      throwsA(isA<StateError>()),
    );
    expect(calls, isEmpty);
  });
}
