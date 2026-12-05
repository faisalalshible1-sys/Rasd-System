import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dc_app/services/pwned.dart';

void main() {
  test('شروط القوة: 12 حرفاً وحروف وأرقام', () {
    expect(strongPassword('abc12345678'), false); // 11
    expect(strongPassword('abcd12345678'), true);
    expect(strongPassword('مكتبالهندسة2026'), true);
    expect(strongPassword('123456789012'), false);
    expect(strongPassword('abcdefghijkl'), false);
  });

  test('بصمة SHA-1 تنقسم إلى خمسة أحرف تُرسل والبقية تبقى', () {
    // SHA-1("password") = 5BAA61E4C9B93F3F0682250B6CF8331B7EE68FD8
    final (prefix, suffix) = pwnedParts('password');
    expect(prefix, '5BAA6');
    expect(suffix, '1E4C9B93F3F0682250B6CF8331B7EE68FD8');
  });

  test('قراءة ردّ الخدمة', () {
    const body = '003D68EB55068C33ACE09247EE4C639306B:3\r\n1E4C9B93F3F0682250B6CF8331B7EE68FD8:9659365\r\n0000000000000000000000000000000000A:0';
    expect(pwnedCountIn(body, '1E4C9B93F3F0682250B6CF8331B7EE68FD8'), 9659365);
    expect(pwnedCountIn(body, 'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF'), 0);
  });

  test('لا تُرسل إلا البادئة، والمسرَّبة تُرفض والخدمة المعطلة لا تمنع', () async {
    late Uri seen;
    final leaked = MockClient((req) async {
      seen = req.url;
      return http.Response('1E4C9B93F3F0682250B6CF8331B7EE68FD8:5\r\n', 200);
    });
    expect(await pwnedCount('password', client: leaked), 5);
    expect(seen.path, '/range/5BAA6');
    expect(await passwordProblem('password12345', client: MockClient((_) async => http.Response('', 200))), isNull);
    final down = MockClient((_) async => http.Response('', 503));
    expect(await pwnedCount('abcd12345678', client: down), isNull);
    expect(await passwordProblem('abcd12345678', client: down), isNull);
    expect(await passwordProblem('short1', client: down), contains('12'));
    final hit = MockClient((req) async {
      final (_, suffix) = pwnedParts('abcd12345678');
      return http.Response('$suffix:2', 200);
    });
    expect(await passwordProblem('abcd12345678', client: hit), contains('تسريبات'));
  });
}
