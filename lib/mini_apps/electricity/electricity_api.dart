import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../../core/auth/portal_exceptions.dart';
import '../../core/auth/service_auth_spec.dart';
import '../../core/auth/session_executor.dart';
import '../../core/auth/portal_session.dart';
import '../../core/config/campus_config.dart';
import '../../core/logging/app_log.dart';
import '../../core/logging/diagnostic_error.dart';
import 'electricity_models.dart';
import 'electricity_store.dart';
import '../../core/auth/safe_message.dart';

/// 安徽工程大学一卡通宿舍电费接口（新中新 `/web/Common/Tsm.html`）。
///
/// 实测校内/公网通过 `tysf:8063` 协议查询，`JSESSIONID` 由「一卡通电控授权」
/// 页面在 `tysf:8053` 登录后自动同步到 [PortalSession]。
class ElectricityApi {
  ElectricityApi._();
  static final _log = AppLog.logger('electricity.api');

  static final Uri ahpuTsmApi = Uri.parse(
    'http://${CampusHosts.tysf}:8063/web/Common/Tsm.html',
  );
  static final Uri ahpuReferer = Uri.parse(
    'http://${CampusHosts.tysf}:8063/web/common/checkEle.html',
  );
  static final Uri ahpuCardPortalUri = Uri.parse(
    'http://${CampusHosts.tysf}:8053/',
  );
  /// 一卡通服务大厅（:8053）单点免登跳转至电控查询页（:8063）的入口。
  static final Uri ahpuCardToElecUri = Uri.parse(
    'http://${CampusHosts.tysf}:8053/PPage/ComePage?flowID=177',
  );
  static const ahpuAid = '0030000000002501';
  static const ahpuDefaultArea = ElecOption(name: '安徽工程大学', value: '安徽工程大学');

  /// 已实测核验的安工程全校宿舍楼宇清单（新中新 `buildingid`）。
  static const List<ElecOption> ahpuBuildings = [
    ElecOption(name: '男25#楼', value: '6'),
    ElecOption(name: '男22#楼', value: '4'),
    ElecOption(name: '男21#楼', value: '2'),
    ElecOption(name: '男20#楼', value: '8'),
    ElecOption(name: '男19#楼', value: '10'),
    ElecOption(name: '男18#楼', value: '12'),
    ElecOption(name: '男17#楼', value: '14'),
    ElecOption(name: '男16#楼', value: '52'),
    ElecOption(name: '男15#楼', value: '50'),
    ElecOption(name: '男14#楼', value: '49'),
    ElecOption(name: '男12#楼', value: '44'),
    ElecOption(name: '男11#楼', value: '42'),
    ElecOption(name: '男06#楼', value: '21'),
    ElecOption(name: '男05#楼', value: '25'),
    ElecOption(name: '女13#楼', value: '61'),
    ElecOption(name: '女12#楼', value: '60'),
    ElecOption(name: '女11#楼', value: '19'),
    ElecOption(name: '女10#楼', value: '38'),
    ElecOption(name: '女09#楼', value: '57'),
    ElecOption(name: '女08#楼', value: '17'),
    ElecOption(name: '女07#楼', value: '36'),
    ElecOption(name: '女06#楼', value: '56'),
    ElecOption(name: '女05#楼', value: '34'),
    ElecOption(name: '女04#楼', value: '32'),
    ElecOption(name: '女03#楼', value: '30'),
    ElecOption(name: '女02#楼', value: '28'),
    ElecOption(name: '女01#楼', value: '26'),
    ElecOption(name: '研05#楼', value: '63'),
    ElecOption(name: '研04#楼', value: '16'),
    ElecOption(name: '研03#楼', value: '15'),
    ElecOption(name: '研02#楼', value: '38'),
    ElecOption(name: '研01#楼', value: '37'),
    ElecOption(name: '梦溪7-1栋', value: '65'),
    ElecOption(name: '梦溪7-2栋', value: '66'),
    ElecOption(name: '梦溪7-3栋', value: '67'),
    ElecOption(name: '梦溪7-4栋', value: '68'),
    ElecOption(name: '梦溪7-5栋', value: '69'),
    ElecOption(name: '梦溪7-6栋', value: '70'),
    ElecOption(name: '梦溪7-7栋', value: '71'),
    ElecOption(name: '梦溪7-8栋', value: '72'),
    ElecOption(name: '梦溪7-9-A栋', value: '74'),
    ElecOption(name: '梦溪7-9-B栋', value: '73'),
    ElecOption(name: '梦溪7-9-C栋', value: '75'),
  ];

  static final Uri _api = Uri.parse(
    'https://${CampusHosts.icard}/charge/feeitem/getThirdData',
  );
  static const _feeItemId = '448';

  /// 测试时替换统一鉴权执行器或新中新 Dio 客户端。
  @visibleForTesting
  static SessionExecutor? debugExecutor;

  @visibleForTesting
  static Dio? debugAhpuDio;

  static Future<List<ElecOption>> listCampuses() => _log.operation(
    'campuses.query',
    () async {
      if (debugExecutor == null) {
        return const [ahpuDefaultArea];
      }
      final data = await _post({
        'type': 'select',
        'level': '0',
      }, endpoint: 'icard.campuses');
      return _options(data);
    },
    resultFields: (items) => {'count': items.length},
    successLevel: AppLogLevel.debug,
  );

  static Future<List<ElecOption>> listBuildings(ElecOption campus) =>
      _log.operation(
        'buildings.query',
        () async {
          if (debugExecutor == null) {
            return ahpuBuildings;
          }
          final data = await _post({
            'type': 'select',
            'level': '1',
            'xiaoqu_id': campus.value,
          }, endpoint: 'icard.buildings');
          return _options(data);
        },
        resultFields: (items) => {'count': items.length},
        successLevel: AppLogLevel.debug,
      );

  static Future<List<ElecOption>> listRooms(
    ElecOption campus,
    ElecOption building,
  ) => _log.operation(
    'rooms.query',
    () async {
      if (debugExecutor == null) {
        return const [];
      }
      final data = await _post({
        'type': 'select',
        'level': '2',
        'xiaoqu_id': campus.value,
        'loudong_id': building.value,
      }, endpoint: 'icard.rooms');
      return _options(data);
    },
    resultFields: (items) => {'count': items.length},
    successLevel: AppLogLevel.debug,
  );

  /// 构造安工程新中新 `synjones.onecard.query.elec.roominfo` 表单参数。
  @visibleForTesting
  static Map<String, String> buildAhpuRoomInfoForm(
    ElecRoom room, {
    String account = '',
  }) {
    final payload = {
      'query_elec_roominfo': {
        'aid': ahpuAid,
        'account': account,
        'room': {'roomid': room.room.value, 'room': room.room.name},
        'floor': {'floorid': '', 'floor': ''},
        'area': {'area': room.campus.value, 'areaname': room.campus.name},
        'building': {
          'buildingid': room.building.value,
          'building': room.building.name,
        },
      },
    };
    return {
      'jsondata': jsonEncode(payload),
      'funname': 'synjones.onecard.query.elec.roominfo',
      'json': 'true',
    };
  }

  /// 从 `Tsm.html` 请求/响应或已登录的 `checkEle.html` 源码中提取新中新内部 `account` 编号。
  @visibleForTesting
  static String? extractCardAccountFromText(String raw) {
    if (raw.trim().isEmpty) return null;
    final candidates = <String>[raw];
    if (raw.contains('%22') || raw.contains('%7B') || raw.contains('%7b')) {
      try {
        candidates.add(Uri.decodeQueryComponent(raw));
      } catch (_) {}
    }
    final patterns = <RegExp>[
      RegExp(r'"account"\s*:\s*"(\d{4,12})"'),
      RegExp(r"account\s*[:=]\s*['\x22](\d{4,12})['\x22]"),
      RegExp(
        r'''<(?:input|option)\b[^>]*(?:id|name)\s*=\s*["'][^"']*account[^"']*["'][^>]*value\s*=\s*["'](\d{4,12})["']''',
        caseSensitive: false,
      ),
      RegExp(
        r'''<(?:input|option)\b[^>]*value\s*=\s*["'](\d{4,12})["'][^>]*(?:id|name)\s*=\s*["'][^"']*account[^"']*["']''',
        caseSensitive: false,
      ),
    ];
    for (final text in candidates) {
      for (final pattern in patterns) {
        final match = pattern.firstMatch(text);
        final value = match?.group(1)?.trim();
        if (value != null && value.isNotEmpty) return value;
      }
    }
    return null;
  }

  /// 解析新中新 `query_elec_roominfo` 响应，未登录时抛出 [PortalLoginError]。
  @visibleForTesting
  static double parseAhpuRoomInfoResponse(Object? raw, {int? statusCode}) {
    if (statusCode != null &&
        (statusCode == 301 ||
            statusCode == 302 ||
            statusCode == 401 ||
            statusCode == 403)) {
      throw const PortalLoginError(
        '请先点击「一卡通电控授权」完成登录，再查询宿舍电费',
        code: 'elec_session_required',
        stage: 'tysf.balance',
      );
    }
    final text = raw?.toString().trim() ?? '';
    final lower = text.toLowerCase();
    if (text.isEmpty ||
        text.contains('系统异常') ||
        lower.startsWith('<!doctype') ||
        lower.startsWith('<html')) {
      throw const PortalLoginError(
        '请先点击「一卡通电控授权」完成登录，再查询宿舍电费',
        code: 'elec_session_required',
        stage: 'tysf.balance',
      );
    }

    final Object? decoded;
    try {
      decoded = raw is String ? jsonDecode(raw) : raw;
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DiagnosticException(
          '电费接口返回了无法解析的内容',
          code: 'tysf_json_invalid',
          stage: 'tysf.decode',
          cause: error,
          causeStackTrace: stackTrace,
          context: {'service': 'tysf', 'status_code': statusCode},
        ),
        stackTrace,
      );
    }
    if (decoded is! Map) {
      throw DiagnosticException(
        '电费接口返回了无法识别的内容',
        code: 'tysf_response_not_object',
        stage: 'tysf.decode',
        context: {'service': 'tysf', 'status_code': statusCode},
      );
    }

    final info = decoded['query_elec_roominfo'];
    if (info is! Map) {
      throw const PortalLoginError(
        '请先点击「一卡通电控授权」完成登录，再查询宿舍电费',
        code: 'elec_session_required',
        stage: 'tysf.balance',
      );
    }

    final retcode = '${info['retcode'] ?? ''}';
    final errmsg = '${info['errmsg'] ?? ''}'.trim();
    if (retcode != '0') {
      if (errmsg.contains('登录') ||
          errmsg.contains('会话') ||
          errmsg.contains('超时') ||
          errmsg.contains('未认证')) {
        throw const PortalLoginError(
          '一卡通会话已过期，请重新完成「一卡通电控授权」',
          code: 'elec_session_required',
          stage: 'tysf.balance',
        );
      }
      if (retcode == '60037' ||
          errmsg.contains('帐户不存在') ||
          errmsg.contains('账户不存在')) {
        throw const PortalLoginError(
          '一卡通电控账号未就绪或已失效，请重新点击「一卡通电控授权」并进入电控查询页后完成授权',
          code: 'elec_account_invalid',
          stage: 'tysf.balance',
        );
      }
      throw DiagnosticException(
        prefixedServerMessage(
          '电费查询失败：',
          errmsg,
          fallback: '无法获取该房间电费信息，请核对楼栋和房间号',
        ),
        code: 'elec_room_query_failed',
        stage: 'tysf.balance',
        context: {'service': 'tysf', 'retcode': retcode},
      );
    }

    final primary = RegExp(
      r'(?:剩余)?(?:电量|电费|金额|余额)\s*[:：]?\s*(-?\d+(?:\.\d+)?)',
    ).firstMatch(errmsg);
    final fallback =
        primary ?? RegExp(r'(-?\d+(?:\.\d+)?)').firstMatch(errmsg);
    final parsed = double.tryParse(fallback?.group(1) ?? '');
    if (parsed == null) {
      throw DiagnosticException(
        '电费接口未返回可识别的电费余额，请稍后重试',
        code: 'balance_field_unavailable',
        stage: 'tysf.balance',
        context: {'service': 'tysf', 'retcode': retcode},
      );
    }
    return parsed;
  }

  static Future<Response<dynamic>> _postAhpuTsm(
    Map<String, String> form, {
    PortalSession? session,
  }) {
    final headers = {
      'Accept': 'application/json, text/javascript, */*; q=0.01',
      'X-Requested-With': 'XMLHttpRequest',
      'Origin': 'http://${CampusHosts.tysf}:8063',
      'Referer': ahpuReferer.toString(),
    };
    if (debugAhpuDio case final client?) {
      return client.postUri<String>(
        ahpuTsmApi,
        data: form,
        options: Options(
          headers: headers,
          contentType: Headers.formUrlEncodedContentType,
          responseType: ResponseType.plain,
          followRedirects: false,
          validateStatus: (status) => status != null && status < 600,
        ),
      );
    }
    final portal = session ?? PortalSession.instance;
    return portal.http.post(
      ahpuTsmApi,
      data: form,
      headers: headers,
      contentType: Headers.formUrlEncodedContentType,
      responseType: ResponseType.plain,
    );
  }

  /// 利用已同步的 `:8063` 会话读取 `checkEle.html`，尝试恢复新中新内部 `account` 编号。
  static Future<String?> _discoverAhpuCardAccount({
    PortalSession? session,
  }) async {
    try {
      final Response<dynamic> response;
      if (debugAhpuDio case final client?) {
        response = await client.getUri<String>(
          ahpuReferer,
          options: Options(
            responseType: ResponseType.plain,
            followRedirects: false,
            validateStatus: (status) => status != null && status < 600,
          ),
        );
      } else {
        final portal = session ?? PortalSession.instance;
        response = await portal.http.get(
          ahpuReferer,
          responseType: ResponseType.plain,
        );
      }
      if ((response.statusCode ?? 0) >= 200 &&
          (response.statusCode ?? 0) < 300) {
        return extractCardAccountFromText('${response.data ?? ''}');
      }
    } catch (_) {
      // 探测失败时交由上层按原异常引导重新授权。
    }
    return null;
  }

  /// 查询宿舍电费余额（元）。
  static Future<double> queryBalance(
    ElecRoom room, {
    PortalSession? session,
    String? cardAccount,
  }) => _log.operation(
    'balance.query',
    () async {
      if (debugExecutor == null) {
        var account =
            cardAccount ?? (await ElectricityStore.readCardAccount()) ?? '';
        if (account.isEmpty) {
          final discovered = await _discoverAhpuCardAccount(session: session);
          if (discovered != null && discovered.isNotEmpty) {
            account = discovered;
            if (cardAccount == null) {
              await ElectricityStore.saveCardAccount(discovered);
            }
          }
        }
        final response = await _postAhpuTsm(
          buildAhpuRoomInfoForm(room, account: account),
          session: session,
        );
        try {
          return parseAhpuRoomInfoResponse(
            response.data,
            statusCode: response.statusCode,
          );
        } on PortalLoginError catch (error) {
          if (error.code != 'elec_account_invalid') rethrow;
          if (cardAccount == null) {
            await ElectricityStore.clearCardAccount();
          }
          final discovered = await _discoverAhpuCardAccount(session: session);
          if (discovered == null ||
              discovered.isEmpty ||
              discovered == account) {
            rethrow;
          }
          if (cardAccount == null) {
            await ElectricityStore.saveCardAccount(discovered);
          }
          final retried = await _postAhpuTsm(
            buildAhpuRoomInfoForm(room, account: discovered),
            session: session,
          );
          return parseAhpuRoomInfoResponse(
            retried.data,
            statusCode: retried.statusCode,
          );
        }
      }

      final data = await _post(
        {
          'type': 'IEC',
          'level': '3',
          'xiaoqu_id': room.campus.value,
          'loudong_id': room.building.value,
          'room_id': room.room.value,
        },
        endpoint: 'icard.balance',
        session: session,
      );
      final map = data['map'];
      final kwh = _extractSurplus(map);
      if (kwh == null) {
        throw DiagnosticException(
          '电费接口未返回可识别的电费余额，请稍后重试',
          code: 'balance_field_unavailable',
          stage: 'icard.balance',
          context: {
            'service': 'icard',
            'endpoint': 'icard.balance',
            'field_count': map is Map ? map.length : 0,
            'details': {
              'map_present': map != null,
              'map_type': map.runtimeType.toString(),
              'data_type': map is Map
                  ? map['data'].runtimeType.toString()
                  : null,
              'show_data_type': map is Map
                  ? map['showData'].runtimeType.toString()
                  : null,
              'surplus_present':
                  map is Map && map.containsKey('surplusCharge'),
            },
          },
        );
      }
      return kwh;
    },
    fields: const {'service': 'tysf', 'endpoint': 'tysf.balance'},
    successLevel: AppLogLevel.debug,
  );

  // ==================== 内部实现 ====================

  static List<ElecOption> _options(Map<String, dynamic> data) {
    final list = (data['map'] as Map<String, dynamic>?)?['data'];
    if (list is! List) {
      _log.warning(
        'options.unavailable',
        fields: {
          'service': 'icard',
          'reason_code': 'options_list_missing',
          'details': {'response_type': list.runtimeType.toString()},
        },
      );
      return const [];
    }
    return [
      for (final item in list)
        if (item is Map<String, dynamic>) ElecOption.fromJson(item),
    ];
  }

  static Future<Map<String, dynamic>> _post(
    Map<String, String> fields, {
    required String endpoint,
    PortalSession? session,
  }) async {
    final result = await _send(fields, endpoint: endpoint, session: session);
    if (result['code'] != 200) {
      throw DiagnosticException(
        prefixedServerMessage(
          '电费接口返回错误：',
          result['msg'],
          fallback: '电费接口返回错误，请稍后重试',
        ),
        code: 'icard_response_rejected',
        stage: 'icard.response',
        context: {
          'service': 'icard',
          'endpoint': endpoint,
          'response_code': result['code'],
        },
      );
    }
    return result;
  }

  static Future<Map<String, dynamic>> _send(
    Map<String, String> fields, {
    required String endpoint,
    PortalSession? session,
  }) async {
    final body = {
      'feeitemid': _feeItemId,
      ...fields,
    }.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&');
    final response =
        await (debugExecutor ?? (session ?? PortalSession.instance).executor)
            .execute(
              const IcardSpec(),
              () => RequestOptions(
                path: _api.toString(),
                method: 'POST',
                data: body,
                contentType: 'application/x-www-form-urlencoded',
                responseType: ResponseType.plain,
              ),
              idempotent: true,
            );
    requireServiceSuccess(response, endpoint: endpoint, service: 'icard');
    final raw = response.data;
    try {
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        DiagnosticException(
          '电费接口返回了无法解析的内容',
          code: 'icard_json_invalid',
          stage: 'icard.decode',
          cause: error,
          causeStackTrace: stackTrace,
          context: {
            'service': 'icard',
            'endpoint': endpoint,
            'status_code': response.statusCode,
          },
        ),
        stackTrace,
      );
    }
    throw DiagnosticException(
      '电费接口返回了无法识别的内容',
      code: 'icard_response_not_object',
      stage: 'icard.decode',
      context: {
        'service': 'icard',
        'endpoint': endpoint,
        'status_code': response.statusCode,
        'response_type': raw.runtimeType.toString(),
      },
    );
  }

  /// 实测响应：
  /// `{"map":{"showData":{"剩余电量":"-0.75"},"data":{"dianliang":"-0.75",...},
  ///   "surplusCharge":"-0.75"}}`，三处同一个值，按顺序取第一个能解析的。
  /// 欠费时为负数，照实返回。
  static double? _extractSurplus(Object? map) {
    if (map is! Map) return null;
    final data = map['data'];
    final showData = map['showData'];
    final candidates = [
      if (data is Map) data['dianliang'],
      map['surplusCharge'],
      if (showData is Map) showData['剩余电量'],
    ];
    for (final c in candidates) {
      final n = _toDouble(c);
      if (n != null) return n;
    }
    return null;
  }

  static double? _toDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value.trim());
    return null;
  }
}
