import 'dart:convert';

import 'package:ahpu_campus_app/core/auth/portal_exceptions.dart';
import 'package:ahpu_campus_app/core/auth/webview_cookie_bridge.dart';
import 'package:ahpu_campus_app/core/logging/diagnostic_error.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_api.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_auth_page.dart';
import 'package:ahpu_campus_app/mini_apps/electricity/electricity_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AHPU Electricity API (Synjones TSM)', () {
    test('provides default campus and 43 verified dorm buildings', () async {
      final campuses = await ElectricityApi.listCampuses();
      expect(campuses, [ElectricityApi.ahpuDefaultArea]);

      final buildings = await ElectricityApi.listBuildings(campuses.first);
      expect(buildings.length, 43);
      expect(
        buildings,
        contains(const ElecOption(name: '男25#楼', value: '6')),
      );
      expect(
        buildings,
        contains(const ElecOption(name: '梦溪7-5栋', value: '69')),
      );

      final rooms = await ElectricityApi.listRooms(
        campuses.first,
        buildings.first,
      );
      expect(rooms, isEmpty);
    });

    test('builds Synjones query_elec_roominfo form payload', () {
      const room = ElecRoom(
        campus: ElectricityApi.ahpuDefaultArea,
        building: ElecOption(name: '梦溪7-5栋', value: '69'),
        room: ElecOption(name: '312', value: '312'),
      );
      final form = ElectricityApi.buildAhpuRoomInfoForm(
        room,
        account: '52885',
      );
      expect(form['funname'], 'synjones.onecard.query.elec.roominfo');
      expect(form['json'], 'true');

      final decoded = jsonDecode(form['jsondata']!) as Map<String, dynamic>;
      final inner = decoded['query_elec_roominfo'] as Map<String, dynamic>;
      expect(inner['aid'], ElectricityApi.ahpuAid);
      expect(inner['account'], '52885');
      expect((inner['building'] as Map)['buildingid'], '69');
      expect((inner['room'] as Map)['roomid'], '312');
    });

    test('parses normal, overdue, unauthenticated, and error responses', () {
      expect(
        ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {
              'retcode': '0',
              'errmsg': '剩余电量123.45度',
            },
          }),
        ),
        123.45,
      );

      expect(
        ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {
              'retcode': '0',
              'errmsg': '剩余电量-0.75度',
            },
          }),
        ),
        -0.75,
      );

      expect(
        ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {'retcode': '0', 'errmsg': '剩余电量50'},
          }),
        ),
        50.0,
      );

      expect(
        () => ElectricityApi.parseAhpuRoomInfoResponse('系统异常!'),
        throwsA(
          isA<PortalLoginError>().having(
            (e) => e.code,
            'code',
            'elec_session_required',
          ),
        ),
      );

      expect(
        () => ElectricityApi.parseAhpuRoomInfoResponse('', statusCode: 302),
        throwsA(isA<PortalLoginError>()),
      );

      expect(
        () => ElectricityApi.parseAhpuRoomInfoResponse(
          jsonEncode({
            'query_elec_roominfo': {'retcode': '100', 'errmsg': '房间不存在'},
          }),
        ),
        throwsA(
          isA<DiagnosticException>().having(
            (e) => e.code,
            'code',
            'elec_room_query_failed',
          ),
        ),
      );
    });
  });

  group('WebViewCookieBridge', () {
    test('parses multi-cookie header into Cookie instances', () {
      final cookies = WebViewCookieBridge.parseCookieHeader(
        'CASTGC=TGT-123-abc=; JSESSIONID=ABC123; route=xyz',
      );
      expect(cookies.length, 3);
      expect(cookies[0].name, 'CASTGC');
      expect(cookies[0].value, 'TGT-123-abc=');
      expect(cookies[1].name, 'JSESSIONID');
      expect(cookies[1].value, 'ABC123');
      expect(cookies[2].name, 'route');
      expect(cookies[2].value, 'xyz');
    });

    test('validates non-empty JSESSIONID for :8063 electricity auth', () {
      expect(ElectricityAuthPage.hasElecJsessionId(null), isFalse);
      expect(ElectricityAuthPage.hasElecJsessionId('ASP.NET_SessionId=abc'), isFalse);
      expect(ElectricityAuthPage.hasElecJsessionId('JSESSIONID= ; route=1'), isFalse);
      expect(
        ElectricityAuthPage.hasElecJsessionId('ASP.NET_SessionId=abc; JSESSIONID=xyz123'),
        isTrue,
      );
    });
  });
}
