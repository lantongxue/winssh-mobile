import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:winssh/native/api.dart';
import 'package:winssh/native/mock/mock_files_memory.dart';
import 'package:winssh/native/mock/mock_native.dart';
import 'package:winssh/state/hosts_controller.dart';
import 'package:winssh/state/settings_controller.dart';
import 'package:winssh/state/transfers_controller.dart';

/// 主机列表状态：CRUD / 搜索过滤 / 「每次询问」标记镜像到 settings（§6.2）。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Native.register(MockNativeApi(fileStore: MemoryFileStore()));
    Get.testMode = true;
    Get.put(TransfersController());
  });

  tearDown(Get.reset);

  Future<HostsController> loaded() async {
    final c = Get.put(HostsController());
    await c.load();
    return c;
  }

  test('create / updateHost / remove round-trip', () async {
    final c = await loaded();
    expect(c.hosts, isEmpty);

    final row = await c.create(const HostRow(
      id: '',
      name: 'Prod',
      user: 'deploy',
      hostname: 'prod.example.com',
    ));
    expect(c.hosts, hasLength(1));
    expect(c.byId(row.id)!.displayName, 'Prod');

    await c.updateHost(row.copyWith(name: 'Prod EU'));
    expect(c.byId(row.id)!.displayName, 'Prod EU');

    await c.remove(row.id);
    expect(c.hosts, isEmpty);
    expect(c.byId(row.id), isNull);
  });

  test('search filters by name / hostname / user', () async {
    final c = await loaded();
    await c.create(const HostRow(
      id: '',
      name: 'Prod',
      user: 'deploy',
      hostname: 'prod.example.com',
    ));
    await c.create(const HostRow(
      id: '',
      name: 'Staging',
      user: 'root',
      hostname: 'staging.internal',
    ));

    c.query.value = 'prod';
    expect(c.filtered.map((h) => h.name), ['Prod']);
    c.query.value = 'ROOT';
    expect(c.filtered.map((h) => h.name), ['Staging']);
    c.query.value = 'internal';
    expect(c.filtered.map((h) => h.name), ['Staging']);
    c.query.value = '';
    expect(c.filtered, hasLength(2));
  });

  test('promptEveryTime mirrors to app.prompt_hosts and survives reload',
      () async {
    final c = await loaded();
    final row = await c.create(const HostRow(
      id: '',
      user: 'deploy',
      hostname: 'a.example.com',
      promptEveryTime: true,
    ));
    final raw =
        await Native.instance.settings.get(SettingsController.kPromptHosts);
    expect(raw, contains(row.id));

    // 重新 load：标记以 settings 为准（§6.2）。
    await c.load();
    expect(c.byId(row.id)!.promptEveryTime, isTrue);

    await c.updateHost(row.copyWith(promptEveryTime: false));
    final raw2 =
        await Native.instance.settings.get(SettingsController.kPromptHosts);
    expect(raw2, isNot(contains(row.id)));

    // 删除主机后标记一并清理。
    await c.updateHost(row.copyWith(promptEveryTime: true));
    await c.remove(row.id);
    final raw3 =
        await Native.instance.settings.get(SettingsController.kPromptHosts);
    expect(raw3, isNot(contains(row.id)));
  });

  test('passthrough columns survive edits verbatim (§6.2)', () async {
    final c = await loaded();
    final row = await c.create(const HostRow(
      id: '',
      user: 'deploy',
      hostname: 'a.example.com',
      passthrough: {'forwards': '[{"local":8080}]', 'proxy': 'jump'},
    ));
    await c.updateHost(row.copyWith(name: 'Renamed'));
    expect(c.byId(row.id)!.passthrough, row.passthrough);
  });

  test('recordConnect orders recently connected first', () async {
    final c = await loaded();
    final a = await c.create(const HostRow(
      id: '',
      name: 'Aaa',
      user: 'u',
      hostname: 'a.example.com',
    ));
    final b = await c.create(const HostRow(
      id: '',
      name: 'Bbb',
      user: 'u',
      hostname: 'b.example.com',
    ));
    expect(c.filtered.map((h) => h.name), ['Aaa', 'Bbb']);
    await c.recordConnect(b.id);
    expect(c.filtered.first.id, b.id);
    expect(c.lastConnectedMs(a.id), isNull);
  });
}