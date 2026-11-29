import 'package:flutter_test/flutter_test.dart';
import 'package:meeting_sheduler_v2/config/app_config.dart';

void main() {
  test('AppConfig exposes neutral open-source defaults', () {
    expect(AppConfig.appName, 'Meeting Scheduler');
    expect(AppConfig.organizationName, 'Your Organization');
    expect(AppConfig.apiTimeoutSeconds, 30);
    expect(AppConfig.microsoftTenant, 'common');
    expect(
      AppConfig.microsoftRedirectUri,
      'msauth.com.example.meeting_scheduler://auth',
    );
  });
}
