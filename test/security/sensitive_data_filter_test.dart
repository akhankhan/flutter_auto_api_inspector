import 'package:flutter_auto_api_inspector/flutter_auto_api_inspector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SensitiveDataFilter', () {
    const config = ApiInspectorConfig(
      maxBodyBytes: 1024,
    );
    final filter = SensitiveDataFilter(config);

    test('masks sensitive headers case-insensitively', () {
      final masked = filter.maskHeaders(<String, dynamic>{
        'Authorization': 'Bearer abc123',
        'Cookie': 'session=xyz',
        'Set-Cookie': 'sid=987',
        'X-Api-Key': 'key_secret',
        'Content-Type': 'application/json',
      });

      expect(masked['Authorization'], '***MASKED***');
      expect(masked['Cookie'], '***MASKED***');
      expect(masked['Set-Cookie'], '***MASKED***');
      expect(masked['X-Api-Key'], '***MASKED***');
      expect(masked['Content-Type'], 'application/json');
    });

    test('masks sensitive keys recursively in JSON maps, lists, and URLs', () {
      final result = filter.sanitizeBody(<String, dynamic>{
        'user': <String, dynamic>{
          'email': 'test@example.com',
          'password': 'super_secret_password',
          'tokens': <String, dynamic>{
            'access_token': 'jwt_access',
            'refreshToken': 'jwt_refresh',
          },
        },
        'safe': true,
      });

      expect(result.isTruncated, isFalse);
      final body = result.body as Map<String, dynamic>;
      final user = body['user'] as Map<String, dynamic>;
      final tokens = user['tokens'] as Map<String, dynamic>;

      expect(user['email'], 'test@example.com');
      expect(user['password'], '***MASKED***');
      expect(tokens['access_token'], '***MASKED***');
      expect(tokens['refreshToken'], '***MASKED***');

      final maskedUrl = filter.maskUrl(
        'https://api.example.com/auth?token=abc&page=2',
      );
      expect(maskedUrl, isNot(contains('abc')));
      expect(maskedUrl, contains('page=2'));
    });

    test('truncates payloads exceeding maxBodyBytes safely', () {
      final smallLimitFilter = SensitiveDataFilter(
        const ApiInspectorConfig(maxBodyBytes: 120),
      );
      final oversized = List<String>.filled(300, 'A').join();
      final result = smallLimitFilter.sanitizeBody(oversized);

      expect(result.isTruncated, isTrue);
      expect(result.sizeBytes, greaterThan(120));
      expect(result.body.toString(), contains('TRUNCATED'));
    });
  });
}
