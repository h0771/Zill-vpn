import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:zill_vpn/update_check.dart';

void main() {
  test('version compare', () {
    expect(compareVersions('v1.0.1', '1.0.0') > 0, true);
    expect(compareVersions('v1.10.0', '1.9.9') > 0, true);
    expect(compareVersions('1.0.0', '1.0.0'), 0);
    expect(compareVersions('v0.9.0', '1.0.0') < 0, true);
  });

  test('kAppVersion matches pubspec', () {
    final m = RegExp(r'^version:\s*([0-9.]+)', multiLine: true)
        .firstMatch(File('pubspec.yaml').readAsStringSync())!;
    expect(kAppVersion, m.group(1));
  });
}
