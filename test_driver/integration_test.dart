import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

/// 截图落盘 `build/m0-shots/<name>.png`；失败时也写（gate 取证需要）。
Future<void> main() => integrationDriver(
      timeout: const Duration(minutes: 5),
      writeResponseOnFailure: true,
      responseDataCallback: (data) async {
        await writeResponseData(data);
        final shots = (data?['screenshots'] as List<dynamic>?) ?? [];
        final dir = Directory('build/m0-shots')..createSync(recursive: true);
        for (final s in shots) {
          final m = s as Map<String, dynamic>;
          final bytes = (m['bytes'] as List<dynamic>).cast<int>();
          File('${dir.path}/${m['screenshotName']}.png')
              .writeAsBytesSync(bytes);
        }
      },
    );