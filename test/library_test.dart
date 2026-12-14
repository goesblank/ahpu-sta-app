import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ahpu_campus_app/core/config/campus_config.dart';
import 'package:ahpu_campus_app/core/logging/app_log.dart';
import 'package:ahpu_campus_app/core/theme.dart';
import 'package:ahpu_campus_app/mini_apps/library/library_api.dart';
import 'package:ahpu_campus_app/mini_apps/library/library_book_cover.dart';
import 'package:ahpu_campus_app/mini_apps/library/library_book_info_card.dart';
import 'package:ahpu_campus_app/mini_apps/library/library_models.dart';
import 'package:ahpu_campus_app/mini_apps/library/library_page.dart';

class _CatalogueAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(options, requestStream, cancelFuture) async {
    requests.add(options);
    await requestStream?.drain<void>();
    return ResponseBody.fromString(
      responseJson(options.uri.path),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  static String responseJson(String path) {
    final data = switch (path) {
      '/meta-local/opac/search/' => {
        'total': 2,
        'dataList': [
          {
            'bibId': 'mock-book',
            'title': '测试馆藏',
            'publisher': '测试出版社',
            'callno': ['P4/24'],
            'itemCount': 2,
            'circCount': 1,
          },
        ],
      },
      '/meta-local/opac/bibs/mock-book/holdings' => {
        'holdings': jsonEncode([
          {
            'library': '测试总馆',
            'locationName': '三楼北',
            'status': '可借',
            'callNo': 'P4/24',
          },
          {
            'library': '测试总馆',
            'locationName': '二楼南',
            'status': '借出',
            'callNo': 'P4/24',
            'shelfMark': 'A12',
          },
        ]),
      },
      '/meta-local/opac/bibs/mock-book/infos' => {
        'map': {
          'baseInfo': {
            'map': {
              'isbn': '978-7-03-022595-5',
              'title': '测试馆藏',
              'author': '甲作者, 乙作者, 丙作者编著',
            },
          },
          'detailInfo': {
            'map': {
              '出版发行项': "北京:<a style='color:#006fcc' href='{meta}/#/search?query=publisher'>测试出版社</a>,2021",
              '题名/责任者': '测试馆藏/甲作者, 乙作者, 丙作者编著',
              '个人责任者': '<a href="/author">甲作者</a> 乙作者 丙作者 编著 编著 编著',
              'ISBN及定价': '978-7-03-022595-5/CNY89.00',
              '中图法分类号': 'TP301.6',
              '载体形态项': 'xii, 318页:图，表; 26cm',
              '学科主题': ['<a href="/subject">程序设计</a>', '算法&nbsp;基础'],
              '并列正题名': 'Sample title',
              '其他题名': '隐藏的其他题名',
              '提要文摘附注': '第一&#x7AE0;<br>第二章',
              '版本说明': '三人编著，测试版',
            },
          },
        },
      },
      '/meta-local/opac/search/extend3' => {
        'mock-book': [
          {'imageUrl': 'https://example.invalid/other.jpg'},
          {'imageUrl': '//img3m2.ddimg.cn/missing.jpg'},
          {'imageUrl': '//img.hwlsp.cn/available.jpg'},
        ],
      },
      _ => throw StateError('意外的馆藏请求'),
    };
    return jsonEncode({'code': 0, 'data': data});
  }

  @override
  void close({bool force = false}) {}
}

class _LibraryApi extends LibraryApi {
  _LibraryApi({super.catalogue, super.coverImages, this.loanPage});

  final Future<LibraryResultPage<LibraryLoan>>? loanPage;

  @override
  Future<bool> hasPortalBinding() async => loanPage != null;

  @override
  Future<LibraryResultPage<LibraryLoan>> fetchLoans(
    int page, {
    CancelToken? cancelToken,
  }) => loanPage ?? super.fetchLoans(page, cancelToken: cancelToken);
}

final _fakeCover = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAAWgmWQ0AAAAASUVORK5CYII=',
);

void _mockImages(Dio dio, List<RequestOptions> requests) {
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        requests.add(options);
        if (options.path.endsWith('missing.jpg')) {
          handler.reject(
            DioException.badResponse(
              statusCode: 404,
              requestOptions: options,
              response: Response<void>(
                requestOptions: options,
                statusCode: 404,
              ),
            ),
          );
          return;
        }
        handler.resolve(
          Response<ResponseBody>(
            requestOptions: options,
            statusCode: 200,
            data: ResponseBody.fromBytes(_fakeCover, 200),
            headers: Headers.fromMap({
              Headers.contentTypeHeader: ['image/png'],
            }),
          ),
        );
      },
    ),
  );
}

void main() {
  late Dio dio;
  late Dio images;
  late _CatalogueAdapter adapter;
  setUp(() {
    adapter = _CatalogueAdapter();
    dio = Dio()..httpClientAdapter = adapter;
    images = Dio();
  });
  tearDown(() {
    AppLog.recordListenerForTesting = null;
    dio.close(force: true);
    images.close(force: true);
  });

  test('公开检索传递字段和页码，日志遮蔽检索词', () async {
    final records = <Map<String, Object?>>[];
    AppLog.recordListenerForTesting = records.add;
    final result = await LibraryApi(catalogue: dio)
        .search('私人检索测试词', LibrarySearchField.isbn, 2);
    final request = adapter.requests.single;
    expect(request.uri.host, CampusHosts.library);
    expect(request.method, 'POST');
    expect(request.headers.containsKey('cookie'), isFalse);
    expect(request.data['page'], 2);
    expect(request.data['queryFieldList'], [
      {
        'logic': 0,
        'field': 'isbns',
        'values': ['私人检索测试词'],
        'operator': '=',
      },
    ]);
    expect(result.items.single.availableCount, 1);
    final diagnostics = jsonEncode(records);
    expect(diagnostics, contains('REDACTED_PERSONAL'));
    expect(diagnostics, contains('测试馆藏'));
    expect(diagnostics, isNot(contains('私人检索测试词')));
  });

  test('借阅接口报错或缺失列表时不会展示为无借阅', () {
    expect(
      () => libraryResponseData({'code': 410, 'data': {}}),
      throwsFormatException,
    );
    expect(
      () => libraryResultPage({'total': 0}, 'items', LibraryLoan.fromJson),
      throwsFormatException,
    );
    final empty = libraryResultPage(
      {'total': 0, 'items': []},
      'items',
      LibraryLoan.fromJson,
    );
    expect(empty.items, isEmpty);
  });

  test('从编目字段提取纯文本，并按 ISBN 查询安全的可用封面', () async {
    final imageRequests = <RequestOptions>[];
    _mockImages(images, imageRequests);
    final api = LibraryApi(catalogue: dio, coverImages: images);
    final token = CancelToken();
    final book = await api.fetchBookInfo('mock-book', token);
    expect(book.fields['出版发行项'], '北京:测试出版社,2021');
    expect(book.fields['学科主题'], '程序设计、算法 基础');
    expect(book.fields['提要文摘附注'], '第一章\n第二章');
    expect(book.author, '甲作者, 乙作者, 丙作者');
    expect(book.fields.values, everyElement(isNot(contains('编著'))));
    expect(book.price, '¥ 89.00');
    expect(book.pageCount, '318页');
    final cover = await api.fetchCover('mock-book', book.isbns, token);
    expect(adapter.requests.last.uri.queryParameters, {'coversOnly': 'true'});
    expect(adapter.requests.last.data, {
      'isbns': ['978-7-03-022595-5'],
      'bibIds': ['mock-book'],
    });
    expect(imageRequests.map((request) => request.uri.host), [
      'img3m2.ddimg.cn',
      'img.hwlsp.cn',
    ]);
    for (final request in imageRequests) {
      expect(request.uri.scheme, 'https');
      expect(request.followRedirects, isFalse);
      expect(request.headers['Cookie'], isNull);
    }
    expect(cover, _fakeCover);
  });

  test('页数只取明确的页码标注，略过没有页数的载体描述', () {
    for (final (fields, expected) in [
      ({'载体形态项': '1册:彩色插图; 26cm'}, null),
      ({'载体形态项': '12页图版'}, null),
      ({'载体形态项': 'xii, 380 p. : ill. ; 24 cm'}, '380页'),
      ({'载体形态': '１０４５ 頁'}, '1045页'),
      ({'载体形态项': '1册', '页数': '230'}, '230页'),
    ]) {
      final book = LibraryBookInfo.fromJson({
        'map': {
          'detailInfo': {'map': fields},
        },
      });
      expect(book.pageCount, expected);
    }
  });

  test('校方返回空封面时不请求图片', () async {
    final imageRequests = <RequestOptions>[];
    _mockImages(images, imageRequests);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) => handler.resolve(
          Response<String>(
            requestOptions: options,
            statusCode: 200,
            data: '{"code":0,"data":null}',
          ),
        ),
      ),
    );
    final cover = await LibraryApi(
      catalogue: dio,
      coverImages: images,
    ).fetchCover('mock-book', ['978-7-03-022595-5'], CancelToken());
    expect(cover, isNull);
    expect(imageRequests, isEmpty);
  });

  test('方形封面只裁对称的左右白边，保留完整上下边缘', () {
    const side = 100;
    final pixels = ByteData(side * side * 4);
    void fill({required bool fullHeight, int rightMargin = 20}) {
      for (var y = 0; y < side; y++) {
        for (var x = 0; x < side; x++) {
          final inside =
              x >= 20 &&
              x < side - rightMargin &&
              (fullHeight || (y >= 10 && y < 90));
          pixels.setUint32(
            (y * side + x) * 4,
            inside ? 0x203040ff : 0xffffffff,
          );
        }
      }
    }

    fill(fullHeight: true);
    expect(
      paddedCoverSourceRect(pixels, side),
      const Rect.fromLTRB(18, 0, 82, 100),
    );
    fill(fullHeight: false);
    expect(paddedCoverSourceRect(pixels, side), isNull);
    fill(fullHeight: true, rightMargin: 5);
    expect(paddedCoverSourceRect(pixels, side), isNull);
  });

  testWidgets('能打开馆藏详情，未绑定时只请求公开馆藏且复制原始 ISBN', (tester) async {
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final paths = <String>[];
    final detailReady = Completer<void>();
    final copiedIsbns = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copiedIsbns.add(call.arguments);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    _mockImages(images, []);
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          paths.add(options.uri.path);
          if (options.uri.path.contains('/bibs/')) {
            await detailReady.future;
          }
          handler.resolve(
            Response<String>(
              requestOptions: options,
              statusCode: 200,
              data: _CatalogueAdapter.responseJson(options.uri.path),
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryPage(
          api: _LibraryApi(catalogue: dio, coverImages: images),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '测试');
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('共 2 条书目'), findsOneWidget);
    expect(find.text('可借 1 册'), findsOneWidget);

    await tester.tap(find.text('测试馆藏'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
    detailReady.complete();
    await tester.pumpAndSettle();
    expect(find.text('馆藏详情'), findsOneWidget);
    expect(find.text('测试馆藏'), findsOneWidget);
    expect(find.text('测试总馆 · 三楼北'), findsOneWidget);
    expect(find.text('可借'), findsOneWidget);

    await tester.tap(find.byTooltip('复制 ISBN'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('ISBN 已复制'), findsOneWidget);
    expect(copiedIsbns, [
      {'text': '978-7-03-022595-5'},
    ]);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的借阅'));
    await tester.pumpAndSettle();
    expect(find.text('前往门户绑定'), findsOneWidget);
    expect(paths, hasLength(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏大字与深色模式下正常渲染借阅卡片并复制多段 ISBN', (tester) async {
    tester.view.physicalSize = const Size(350, 690);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final copiedIsbns = <String>[];
    const firstIsbn = '978-7-03-083819-3';
    const secondIsbn = '9787030225955';
    final book = LibraryBookInfo.fromJson({
      'map': {
        'baseInfo': {
          'map': {
            'title': '测试书目',
            'author': '甲作者、乙作者编著',
            'isbn': [firstIsbn, secondIsbn],
          },
        },
        'detailInfo': {
          'map': {
            '中图法分类号': 'TP301.6',
            'ISBN及定价': '$firstIsbn 精装/CNY78.00',
            '载体形态项': '318页',
          },
        },
      },
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: appDarkTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              LibraryBookInfoCard(
                book: book,
                cover: _fakeCover,
                onCopyIsbn: copiedIsbns.add,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('复制 ISBN'));
    await tester.pumpAndSettle();
    expect(copiedIsbns.single, '$firstIsbn\n$secondIsbn');
    expect(tester.takeException(), isNull);

    final loans = Completer<LibraryResultPage<LibraryLoan>>();
    await tester.pumpWidget(
      MaterialApp(
        theme: appDarkTheme(),
        home: LibraryPage(
          api: _LibraryApi(catalogue: dio, loanPage: loans.future),
        ),
      ),
    );
    await tester.tap(find.text('我的借阅'));
    await tester.pump();
    loans.complete(
      LibraryResultPage(
        items: [
          LibraryLoan.fromJson({
            'bibId': 'mock-book',
            'bibAttrs': {'title': '测试借阅书目', 'author': '测试作者'},
            'loanDate': '2026-10-20',
            'dueDate': '2026-11-20',
            'loanStatus': 'soon',
            'location': '测试总馆三楼',
          }),
        ],
        total: 1,
      ),
    );
    await tester.pumpAndSettle();
    for (final text in [
      '测试借阅书目',
      '测试作者',
      '测试总馆三楼',
      '借出 2026-10-20',
      '应还 2026-11-20',
      '即将到期',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  test('解析安工程图书馆超星图星 OPAC 检索响应', () {
    final page = LibraryApi.parseChaoxingSearchResponse(
      jsonEncode({
        'success': true,
        'errCode': 200,
        'data': {
          'numFound': 53,
          'searchResult': [
            {
              'recordId': 685189,
              'title': 'Flutter入门经典',
              'author': '测试作者',
              'publisher': '清华大学出版社',
              'publishYear': '2021',
              'callNoOne': 'TN929.5/654',
              'physicalCount': 5,
              'onShelfCountI': 3,
            },
          ],
        },
      }),
    );

    expect(page.total, 53);
    expect(page.items, hasLength(1));
    final book = page.items.single;
    expect(book.id, '685189');
    expect(book.title, 'Flutter入门经典');
    expect(book.author, '测试作者');
    expect(book.publisher, '清华大学出版社');
    expect(book.publicationYear, '2021');
    expect(book.callNumber, 'TN929.5/654');
    expect(book.copyCount, 5);
    expect(book.availableCount, 3);
  });

  test('安工程超星 OPAC 检索、详情与馆藏请求头/字段完整解析', () async {
    final opacRequests = <RequestOptions>[];
    final opacDio = Dio();
    addTearDown(() => opacDio.close(force: true));
    opacDio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          opacRequests.add(options);
          if (options.uri.path == '/find/unify/search') {
            handler.resolve(
              Response<String>(
                requestOptions: options,
                statusCode: 200,
                data: jsonEncode({
                  'success': true,
                  'data': {
                    'numFound': 1,
                    'searchResult': [
                      {
                        'recordId': 582950,
                        'title': 'Python编程实战',
                        'author': '示例作者著',
                        'publisher': '电子工业出版社',
                        'publishYear': '2024',
                        'callNoOne': 'TP311.56/380',
                        'physicalCount': 2,
                        'onShelfCountI': 2,
                      },
                    ],
                  },
                }),
              ),
            );
            return;
          }
          if (options.uri.path == '/find/searchResultDetail/getDetail') {
            handler.resolve(
              Response<String>(
                requestOptions: options,
                statusCode: 200,
                data: jsonEncode({
                  'success': true,
                  'data': {
                    'clearTitle': 'Python编程实战',
                    'authorOther': '示例作者著',
                    'bean2List': [
                      {
                        'description': '出版发行项',
                        'fieldVal': '北京:<a href="#/p">电子工业出版社</a>,2024',
                      },
                      {
                        'description': 'ISBN及定价',
                        'fieldVal': '978-7-121-32292-1 CNY59.00',
                      },
                      {
                        'description': '载体形态项',
                        'fieldVal': 'x, 190页:图;24cm',
                      },
                      {
                        'description': '中图法分类号',
                        'fieldVal': 'TP311.56-49',
                      },
                    ],
                  },
                }),
              ),
            );
            return;
          }
          if (options.uri.path == '/find/physical/groupitems') {
            handler.resolve(
              Response<String>(
                requestOptions: options,
                statusCode: 200,
                data: jsonEncode({
                  'success': true,
                  'data': [
                    {
                      'itemId': 851341,
                      'callNo': 'TP311.56/380',
                      'barcode': 'B0837131',
                      'libName': '安徽工程大学',
                      'locationName': '本部自科图书 （1）',
                      'curLocationName': '本部自科图书 （1）',
                      'processType': '在架',
                      'shelfNo': '0/0/0',
                    },
                  ],
                }),
              ),
            );
            return;
          }
          handler.reject(DioException(requestOptions: options));
        },
      ),
    );

    final api = LibraryApi(catalogue: opacDio, useChaoxingOpac: true);
    final token = CancelToken();

    final searchPage = await api.search('Python', LibrarySearchField.keyword, 1);
    expect(searchPage.total, 1);
    expect(searchPage.items.single.id, '582950');

    final searchReq = opacRequests.first;
    expect(searchReq.uri.host, CampusHosts.opac);
    expect(searchReq.headers['groupcode'], '800604');
    expect(searchReq.headers['Referer'], 'https://${CampusHosts.opac}/');
    final body = searchReq.data as Map<String, dynamic>;
    expect(body.containsKey('keyWord'), isFalse);
    expect(body['resourceType'], isEmpty);
    expect(body['searchFieldContent'], 'Python');

    final detail = await api.fetchBookInfo('582950', token);
    expect(detail.title, 'Python编程实战');
    expect(detail.author, '示例作者');
    expect(detail.isbns, ['978-7-121-32292-1']);
    expect(detail.price, '¥ 59.00');
    expect(detail.pageCount, '190页');
    expect(detail.fields['中图法分类号'], 'TP311.56-49');

    final holdings = await api.fetchHoldings('582950', token);
    expect(holdings, hasLength(1));
    expect(holdings.single.library, '安徽工程大学');
    expect(holdings.single.location, '本部自科图书 （1）');
    expect(holdings.single.status, '在架');
    expect(holdings.single.barcode, 'B0837131');
    expect(holdings.single.shelfMark, isEmpty);

    // 超星 OPAC 模式下不请求旧校封面接口。
    final cover = await api.fetchCover('582950', detail.isbns, token);
    expect(cover, isNull);
    expect(opacRequests, hasLength(3));
  });

  testWidgets('超星 OPAC 模式下我的借阅页签展示读者个人中心入口', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LibraryPage(
          api: LibraryApi(catalogue: dio, useChaoxingOpac: true),
        ),
      ),
    );
    await tester.tap(find.text('我的借阅'));
    await tester.pumpAndSettle();
    expect(find.text('打开读者个人中心'), findsOneWidget);
    expect(adapter.requests, isEmpty);
  });
}
