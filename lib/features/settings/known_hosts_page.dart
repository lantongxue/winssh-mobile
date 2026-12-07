import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../ui/dialog.dart';
import '../../ui/feedback.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/list_item.dart';
import '../../ui/page.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';

/// 已知主机管理（§5.8 安全组）：查看 / 删除 TOFU 记录。
class KnownHostsPage extends StatefulWidget {
  const KnownHostsPage({super.key});

  @override
  State<KnownHostsPage> createState() => _KnownHostsPageState();
}

class _KnownHostsPageState extends State<KnownHostsPage> {
  List<TrustedHostEntry> _entries = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final list = await Engine.instance.trustedHosts.list();
    if (!mounted) return;
    setState(() {
      _entries = list;
      _loading = false;
    });
  }

  Future<void> _delete(TrustedHostEntry e) async {
    final ok = await showAppConfirm(
      context,
      title: 'knownHosts.deleteTitle'.tr,
      message: 'knownHosts.deleteMessage'.trParams({
        'endpoint': '${e.hostname}:${e.port}',
      }),
      confirmLabel: 'common.delete'.tr,
      destructive: true,
    );
    if (!ok) return;
    await Engine.instance.trustedHosts.remove(e.hostname, e.port);
    AppToast.success('knownHosts.deleted'.tr);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return AppPage(
      title: 'knownHosts.title'.tr,
      showBack: true,
      bordered: true,
      body: _loading
          ? const Center(child: AppSpinner())
          : _entries.isEmpty
          ? AppEmpty(icon: AppIcons.shieldCheck, title: 'knownHosts.empty'.tr)
          : ListView(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              children: [
                AppGroup(
                  children: [
                    for (final e in _entries)
                      AppListItem(
                        leading: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: t.tealSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          alignment: Alignment.center,
                          child: AppIcon(
                            AppIcons.shieldCheck,
                            size: 15,
                            color: t.teal,
                          ),
                        ),
                        title: '${e.hostname}:${e.port}',
                        subtitleWidget: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${e.keyType} · ${e.fingerprint}',
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: AppFontSize.caption,
                                  ),
                            ),
                            Text(
                              '${'knownHosts.trustedAt'.tr} ${e.createdAt}',
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(color: t.mutedForeground),
                            ),
                          ],
                        ),
                        trailing: AppIconButton(
                          icon: AppIcons.trash,
                          size: 34,
                          iconSize: AppIconSize.sm,
                          color: t.destructive,
                          onPressed: () => _delete(e),
                        ),
                      ),
                  ],
                ),
              ],
            ),
    );
  }
}
