import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../../engine/api.dart';
import '../../ui/badge.dart';
import '../../ui/button.dart';
import '../../ui/icon.dart';
import '../../ui/icon_button.dart';
import '../../ui/icons.dart';
import '../../ui/segmented.dart';
import '../../ui/surface.dart';
import '../../ui/toast.dart';
import '../../ui/tokens.dart';
import '../../utils/format.dart';
import '../../utils/share.dart';
import 's3_controller.dart';

/// S3 对象详情弹层初始页签（仅手机紧凑壳生效；平板宽屏双栏同时展示两区）。
enum S3ObjectDetailTab { info, share }

/// 视觉文件类型解析回调（与 [S3Page.visualTypeOf] 同源）。
typedef S3VisualTypeResolver = (String icon, Color color, Color bg) Function(
  S3Entry entry,
  AppTokens t,
);

/// S3 对象详情 + SigV4 预签名外链弹层（A+B 融合版）。
///
/// - 手机紧凑壳（`< 600dp`）：Hero 文件头 + 3 项指标条 + 「对象信息 / 临时分享」分段 +
///   详情页内置 1-Tap 快捷外链条 + 情境化固定底栏（全局唯一主操作）；
/// - 平板宽屏（`>= 600dp`）：640dp 居中双栏 Inspector（左栏指标/路径/元数据，
///   右栏完整 SigV4 临时分享 + 唯一实心下载主按钮，自动隐藏冗余快捷条）；
/// - 100% 经 [AppTokens] 与公共 ui 组件驱动，自动适配 HyperOS (Miuix) / 经典 / Forui。
class S3ObjectDetailSheet extends StatefulWidget {
  const S3ObjectDetailSheet({
    super.key,
    required this.controller,
    required this.entry,
    required this.visualTypeOf,
    required this.onDownload,
    required this.onRename,
    required this.onDelete,
    this.initialTab = S3ObjectDetailTab.info,
  });

  final S3Controller controller;
  final S3Entry entry;
  final S3VisualTypeResolver visualTypeOf;
  final VoidCallback onDownload;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final S3ObjectDetailTab initialTab;

  @override
  State<S3ObjectDetailSheet> createState() => _S3ObjectDetailSheetState();
}

class _S3ObjectDetailSheetState extends State<S3ObjectDetailSheet> {
  static const List<({Duration duration, String labelKey, String shortKey})>
  _expiries = [
    (
      duration: Duration(minutes: 15),
      labelKey: 's3.exp15m',
      shortKey: 's3.exp15mShort',
    ),
    (
      duration: Duration(hours: 1),
      labelKey: 's3.exp1h',
      shortKey: 's3.exp1hShort',
    ),
    (
      duration: Duration(hours: 24),
      labelKey: 's3.exp24h',
      shortKey: 's3.exp24hShort',
    ),
    (
      duration: Duration(days: 7),
      labelKey: 's3.exp7d',
      shortKey: 's3.exp7dShort',
    ),
  ];

  late S3ObjectDetailTab _tab = widget.initialTab;
  int _expiryIndex = 1; // 默认 1 小时
  S3ObjectDetail? _detail;
  bool _loadingDetail = true;
  String? _presignUrl;
  String? _presignError;
  bool _loadingPresign = true;
  DateTime? _expiresAt;
  bool _quickCopied = false;
  Timer? _quickCopyTimer;

  bool get _isAnonymous {
    final h = widget.controller.host;
    if (h == null) return true;
    return h.user.trim().isEmpty || h.password.trim().isEmpty;
  }

  @override
  void initState() {
    super.initState();
    _fetchDetail();
    if (_isAnonymous) {
      _loadingPresign = false;
    } else {
      _refreshPresign();
    }
  }

  @override
  void dispose() {
    _quickCopyTimer?.cancel();
    super.dispose();
  }

  Future<void> _fetchDetail() async {
    final detail = await widget.controller.loadDetail(widget.entry);
    if (!mounted) return;
    setState(() {
      _detail = detail;
      _loadingDetail = false;
    });
  }

  Future<void> _refreshPresign() async {
    if (_isAnonymous) {
      setState(() {
        _loadingPresign = false;
        _presignUrl = null;
        _presignError = null;
        _expiresAt = null;
      });
      return;
    }
    setState(() {
      _loadingPresign = true;
      _presignError = null;
    });
    final chosen = _expiries[_expiryIndex];
    try {
      final url = await widget.controller.presignUrl(
        widget.entry,
        chosen.duration,
      );
      if (!mounted) return;
      setState(() {
        _presignUrl = url;
        _expiresAt = DateTime.now().add(chosen.duration);
        _loadingPresign = false;
      });
    } on EngineException catch (e) {
      if (!mounted) return;
      setState(() {
        _presignUrl = null;
        _presignError = e.message;
        _expiresAt = null;
        _loadingPresign = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _presignUrl = null;
        _presignError = '$e';
        _expiresAt = null;
        _loadingPresign = false;
      });
    }
  }

  void _selectExpiry(int index) {
    if (_expiryIndex == index) return;
    setState(() {
      _expiryIndex = index;
      _quickCopied = false;
    });
    _refreshPresign();
  }

  void _copyPresignUrl({bool fromQuickStrip = false}) {
    final url = _presignUrl;
    if (url == null) return;
    Clipboard.setData(ClipboardData(text: url));
    AppToast.success(
      's3.presignCopied'.trParams({'exp': _expiries[_expiryIndex].labelKey.tr}),
    );
    if (fromQuickStrip) {
      _quickCopyTimer?.cancel();
      setState(() => _quickCopied = true);
      _quickCopyTimer = Timer(const Duration(milliseconds: 1500), () {
        if (mounted) setState(() => _quickCopied = false);
      });
    }
  }

  void _sharePresignUrl() {
    final url = _presignUrl;
    if (url == null) return;
    shareText(url, subject: widget.entry.name);
  }

  void _copyText(String value) {
    Clipboard.setData(ClipboardData(text: value));
    AppToast.success('common.copied'.tr);
  }

  // ── 视觉与格式化辅助 ─────────────────────────────────────

  Color _sectionBg(AppTokens t) {
    if (t.isMiuix) {
      return t.isDark ? t.surfaceContainerHigh : t.surfaceContainer;
    }
    if (t.isForui) return t.surfaceContainerLow;
    return t.isDark ? t.card : t.surfaceContainerLow;
  }

  Color _insetBg(AppTokens t) {
    if (t.isForui) return t.isDark ? t.background : t.secondary;
    return t.recessed;
  }

  double _cardRadius(AppTokens t) {
    if (t.isMiuix) return 16;
    if (t.isForui) return 10;
    return 14;
  }

  BoxDecoration _cardBox(AppTokens t, {Color? color, double? radius}) {
    final r = radius ?? _cardRadius(t);
    return BoxDecoration(
      color: color ?? _sectionBg(t),
      borderRadius: BorderRadius.circular(r),
      border: t.isMiuix ? null : Border.all(color: t.cardBorder),
    );
  }

  String _folderPathOf(S3Entry e) {
    final slash = e.key.lastIndexOf('/');
    if (slash < 0) return '/';
    return '/${e.key.substring(0, slash + 1)}';
  }

  String _formatExactBytes(int bytes) {
    final raw = bytes.toString();
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      final rem = raw.length - i;
      if (i > 0 && rem % 3 == 0) buf.write(',');
      buf.write(raw[i]);
    }
    return '$buf B';
  }

  String _formatShortTimestamp(DateTime dt) {
    final local = dt.toLocal();
    return '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  String _formatFullTimestamp(DateTime dt) {
    final local = dt.toLocal();
    return '${local.year.toString().padLeft(4, '0')}-'
        '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}:'
        '${local.second.toString().padLeft(2, '0')}';
  }

  String _shortTypeLabel(S3Entry e, String contentType) {
    final ext = e.extensionBadge;
    if (ext.isNotEmpty) return ext;
    final clean = contentType.split(';').first.trim();
    final slash = clean.indexOf('/');
    if (slash >= 0 && slash < clean.length - 1) {
      final sub = clean.substring(slash + 1);
      return sub.length > 14 ? sub.substring(0, 14) : sub;
    }
    return clean;
  }

  @override
  Widget build(BuildContext context) {
    final isRegular =
        MediaQuery.sizeOf(context).width >= AppBreakpoints.regular;
    final t = context.tokens;
    final e = widget.entry;
    final size = _detail?.size ?? e.size;
    final contentType =
        _detail?.contentType ??
        e.contentType ??
        (_loadingDetail ? '…' : 'application/octet-stream');
    final etag = _detail?.etag ?? e.etag;
    final modified = _detail?.modified ?? e.modified;
    final storageClass = (_detail?.storageClass?.trim().isNotEmpty ?? false)
        ? _detail!.storageClass!.trim()
        : ((e.storageClass?.trim().isNotEmpty ?? false)
              ? e.storageClass!.trim()
              : (_loadingDetail ? '…' : 'STANDARD'));
    final metadata = _detail?.metadata ?? const <String, String>{};

    if (isRegular) {
      return _buildRegularLayout(
        context,
        t: t,
        entry: e,
        size: size,
        contentType: contentType,
        etag: etag,
        modified: modified,
        storageClass: storageClass,
        metadata: metadata,
      );
    }

    return _buildCompactLayout(
      context,
      t: t,
      entry: e,
      size: size,
      contentType: contentType,
      etag: etag,
      modified: modified,
      storageClass: storageClass,
      metadata: metadata,
    );
  }

  // ── 手机紧凑壳：Hero + 3 指标 + 分段 + 1-Tap 快捷条 + 情境化固定底栏 ──

  Widget _buildCompactLayout(
    BuildContext context, {
    required AppTokens t,
    required S3Entry entry,
    required int size,
    required String contentType,
    required String? etag,
    required DateTime? modified,
    required String storageClass,
    required Map<String, String> metadata,
  }) {
    final hPad = t.isMiuix ? 20.0 : 16.0;
    final expShort = _expiries[_expiryIndex].shortKey.tr;
    final shareTabLabel = _isAnonymous
        ? 's3.tabShare'.tr
        : '${'s3.tabShare'.tr} · $expShort';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 6, hPad - 4, 10),
          child: _buildHeroHeader(context, t, entry, isRegular: false),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
          child: _buildMetricsStrip(
            t,
            entry: entry,
            size: size,
            modified: modified,
            storageClass: storageClass,
            contentType: contentType,
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 10),
          child: AppSegmentedControl<S3ObjectDetailTab>(
            value: _tab,
            height: 34,
            segments: [
              AppSegment(value: S3ObjectDetailTab.info, label: 's3.tabInfo'.tr),
              AppSegment(value: S3ObjectDetailTab.share, label: shareTabLabel),
            ],
            onChanged: (next) => setState(() => _tab = next),
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 12),
            child: _tab == S3ObjectDetailTab.info
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildQuickPresignStrip(t),
                      const SizedBox(height: 10),
                      _buildPathCard(t, entry),
                      const SizedBox(height: 10),
                      _buildSpecsCard(
                        t,
                        contentType: contentType,
                        etag: etag,
                        modified: modified,
                        metadata: metadata,
                      ),
                    ],
                  )
                : _buildPresignPanel(t, compact: true),
          ),
        ),
        Divider(height: 1, color: t.dividerHairline),
        Padding(
          padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 14),
          child: _tab == S3ObjectDetailTab.info
              ? _buildCompactInfoFooter(context, t)
              : _buildCompactShareFooter(),
        ),
      ],
    );
  }

  // ── 平板宽屏（>= 600dp）：统一顶栏 + 640dp 双栏 Inspector（免冗余快捷条）──

  Widget _buildRegularLayout(
    BuildContext context, {
    required AppTokens t,
    required S3Entry entry,
    required int size,
    required String contentType,
    required String? etag,
    required DateTime? modified,
    required String storageClass,
    required Map<String, String> metadata,
  }) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 14, 13),
          child: _buildHeroHeader(context, t, entry, isRegular: true),
        ),
        Divider(height: 1, color: t.dividerHairline),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 116,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildMetricsStrip(
                        t,
                        entry: entry,
                        size: size,
                        modified: modified,
                        storageClass: storageClass,
                        contentType: contentType,
                      ),
                      const SizedBox(height: 10),
                      _buildPathCard(t, entry),
                      const SizedBox(height: 10),
                      _buildSpecsCard(
                        t,
                        contentType: contentType,
                        etag: etag,
                        modified: modified,
                        metadata: metadata,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  flex: 96,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPresignPanel(t, compact: false),
                      const SizedBox(height: 10),
                      AppButton(
                        label: 'sftp.download'.tr,
                        icon: AppIcons.download,
                        size: AppButtonSize.md,
                        expanded: true,
                        onPressed: () {
                          Navigator.of(context).pop();
                          widget.onDownload();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ── 子模块构建 ───────────────────────────────────────────

  Widget _buildHeroHeader(
    BuildContext context,
    AppTokens t,
    S3Entry entry, {
    required bool isRegular,
  }) {
    final (icon, color, bg) = widget.visualTypeOf(entry, t);
    final ext = entry.extensionBadge;
    final folderPath = _folderPathOf(entry);

    return Row(
      crossAxisAlignment: isRegular
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(t.isForui ? 10 : 13),
              ),
              alignment: Alignment.center,
              child: AppIcon(icon, size: 20, color: color),
            ),
            if (ext.isNotEmpty)
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: t.menuSurface,
                    borderRadius: BorderRadius.circular(5),
                    border: Border.all(color: t.dividerHairline),
                  ),
                  child: Text(
                    ext,
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      color: t.foreground,
                      height: 1.05,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                entry.name,
                maxLines: isRegular ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  height: 1.26,
                  color: t.foreground,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Flexible(
                    flex: 0,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 160),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: t.warningSoft,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AppIcon(
                              AppIcons.hardDrive,
                              size: 10.5,
                              color: t.warning,
                            ),
                            const SizedBox(width: 3.5),
                            Flexible(
                              child: Text(
                                entry.bucket,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'JetBrains Mono',
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w600,
                                  color: t.warning,
                                  height: 1.1,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      folderPath,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'JetBrains Mono',
                        fontSize: 11,
                        color: t.mutedForeground,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        if (isRegular) ...[
          AppButton(
            label: 'sftp.rename'.tr,
            icon: AppIcons.pencil,
            variant: AppButtonVariant.secondary,
            size: AppButtonSize.sm,
            onPressed: () {
              Navigator.of(context).pop();
              widget.onRename();
            },
          ),
          const SizedBox(width: 6),
          AppButton(
            label: 'common.delete'.tr,
            icon: AppIcons.trash,
            variant: AppButtonVariant.danger,
            size: AppButtonSize.sm,
            onPressed: () {
              Navigator.of(context).pop();
              widget.onDelete();
            },
          ),
          const SizedBox(width: 4),
        ],
        AppIconButton(
          icon: AppIcons.x,
          size: 32,
          iconSize: AppIconSize.sm,
          subtle: true,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildMetricsStrip(
    AppTokens t, {
    required S3Entry entry,
    required int size,
    required DateTime? modified,
    required String storageClass,
    required String contentType,
  }) {
    final radius = _cardRadius(t) - 2;
    return Row(
      children: [
        Expanded(
          child: _MetricTile(
            decoration: _cardBox(t, radius: radius),
            label: 'sftp.size'.tr,
            value: Fmt.bytes(size),
            sub: _formatExactBytes(size),
            monospaceValue: true,
            monospaceSub: true,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _MetricTile(
            decoration: _cardBox(t, radius: radius),
            label: 'sftp.modified'.tr,
            value: modified != null ? Fmt.relativeTime(modified) : '—',
            sub: modified != null ? _formatShortTimestamp(modified) : '—',
            monospaceSub: true,
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: _MetricTile(
            decoration: _cardBox(t, radius: radius),
            label: 's3.storageClass'.tr,
            value: storageClass,
            sub: _shortTypeLabel(entry, contentType),
            monospaceValue: true,
          ),
        ),
      ],
    );
  }

  /// 手机详情页顶部的 1-Tap 快捷外链直通条（融合自方案 B）。
  Widget _buildQuickPresignStrip(AppTokens t) {
    final radius = _cardRadius(t);
    final expLabel = _expiries[_expiryIndex].labelKey.tr;

    if (_isAnonymous) {
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: () => setState(() => _tab = S3ObjectDetailTab.share),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: _cardBox(t),
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: t.well,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(
                    AppIcons.lock,
                    size: 14,
                    color: t.mutedForeground,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        's3.quickLinkAnonTitle'.tr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: t.mutedForeground,
                        ),
                      ),
                      const SizedBox(height: 1.5),
                      Text(
                        's3.quickLinkAnonSub'.tr,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: t.faintForeground,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                AppIcon(
                  AppIcons.chevronRight,
                  size: 14,
                  color: t.mutedForeground,
                ),
              ],
            ),
          ),
        ),
      );
    }

    final stripBg = t.warning.withValues(alpha: t.isDark ? 0.11 : 0.08);
    final stripBorder = t.warning.withValues(alpha: t.isDark ? 0.24 : 0.22);
    final canCopy = !_loadingPresign && _presignUrl != null;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: () => setState(() => _tab = S3ObjectDetailTab.share),
        child: Container(
          padding: const EdgeInsets.fromLTRB(11, 8.5, 9, 8.5),
          decoration: BoxDecoration(
            color: stripBg,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: stripBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: t.warningSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                alignment: Alignment.center,
                child: AppIcon(AppIcons.link, size: 14.5, color: t.warning),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      's3.quickLinkTitle'.trParams({'exp': expLabel}),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: t.foreground,
                      ),
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      _presignError ?? 's3.quickLinkSub'.tr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        color: _presignError != null
                            ? t.destructive
                            : t.mutedForeground,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: canCopy
                    ? () => _copyPresignUrl(fromQuickStrip: true)
                    : null,
                child: AnimatedContainer(
                  duration: AppMotion.of(context, AppMotion.fast),
                  height: 28,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    color: _quickCopied
                        ? t.successContainer
                        : (canCopy ? t.warningSoft : t.well),
                    borderRadius: BorderRadius.circular(8),
                    border: _quickCopied || !canCopy
                        ? null
                        : Border.all(color: stripBorder),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIcon(
                        _quickCopied ? AppIcons.check : AppIcons.copy,
                        size: 12,
                        color: _quickCopied
                            ? t.onSuccessContainer
                            : (canCopy ? t.warning : t.mutedForeground),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _quickCopied ? 'common.copied'.tr : 's3.quickCopy'.tr,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _quickCopied
                              ? t.onSuccessContainer
                              : (canCopy ? t.warning : t.mutedForeground),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              AppIcon(
                AppIcons.chevronRight,
                size: 13.5,
                color: t.warning.withValues(alpha: 0.78),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 左对齐路径定位卡（对象 Key + S3 URI，告别右对齐窄列折行）。
  Widget _buildPathCard(AppTokens t, S3Entry entry) {
    return AppSolidScope(
      child: Container(
        decoration: _cardBox(t),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PathBlockRow(
              label: 's3.objectKey'.tr,
              value: entry.key,
              onCopy: () => _copyText(entry.key),
            ),
            Divider(
              height: 1,
              indent: 12,
              endIndent: 12,
              color: t.dividerHairline,
            ),
            _PathBlockRow(
              label: 'S3 URI',
              value: entry.s3Uri,
              onCopy: () => _copyText(entry.s3Uri),
            ),
          ],
        ),
      ),
    );
  }

  /// 技术属性与自定义 Metadata 卡片。
  Widget _buildSpecsCard(
    AppTokens t, {
    required String contentType,
    required String? etag,
    required DateTime? modified,
    required Map<String, String> metadata,
  }) {
    final rows = <Widget>[
      _SpecRow(label: 's3.contentType'.tr, value: contentType),
      if (etag != null && etag.isNotEmpty)
        _SpecRow(label: 'ETag', value: etag, onCopy: () => _copyText(etag)),
      if (modified != null)
        _SpecRow(
          label: 's3.exactTime'.tr,
          value: _formatFullTimestamp(modified),
        ),
    ];

    return AppSolidScope(
      child: Container(
        decoration: _cardBox(t),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              rows[i],
              if (i < rows.length - 1)
                Divider(
                  height: 1,
                  indent: 12,
                  endIndent: 12,
                  color: t.dividerHairline,
                ),
            ],
            if (metadata.isNotEmpty) ...[
              Divider(
                height: 1,
                indent: 12,
                endIndent: 12,
                color: t.dividerHairline,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          's3.customMetadata'.tr,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: t.mutedForeground,
                          ),
                        ),
                        Text(
                          's3.metadataCount'.trParams({
                            'n': '${metadata.length}',
                          }),
                          style: TextStyle(
                            fontFamily: 'JetBrains Mono',
                            fontSize: 10,
                            color: t.faintForeground,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 5,
                      children: [
                        for (final item in metadata.entries)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: _insetBg(t),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: t.dividerHairline),
                            ),
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: '${item.key}: ',
                                    style: TextStyle(color: t.mutedForeground),
                                  ),
                                  TextSpan(
                                    text: item.value,
                                    style: TextStyle(color: t.foreground),
                                  ),
                                ],
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 10.5,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// SigV4 预签名分享工作区（手机外链页 + 平板右栏复用）。
  Widget _buildPresignPanel(AppTokens t, {required bool compact}) {
    if (_isAnonymous) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: t.warningSoft,
          borderRadius: BorderRadius.circular(_cardRadius(t)),
          border: Border.all(color: t.warningRing),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                AppIcon(AppIcons.lock, size: 16, color: t.warning),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    's3.presignAnonTitle'.tr,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: t.warning,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              's3.presignAnonDesc'.tr,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.45,
                color: t.foreground.withValues(alpha: 0.85),
              ),
            ),
          ],
        ),
      );
    }

    final chosen = _expiries[_expiryIndex];
    final expiresAtText = _expiresAt != null
        ? 's3.presignExpiresAt'.trParams({
            'time': _formatShortTimestamp(_expiresAt!),
          })
        : null;

    return AppSolidScope(
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: _cardBox(t),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 顶部标题与状态
            Row(
              children: [
                if (!compact) ...[
                  AppIcon(AppIcons.link, size: 15, color: t.warning),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      's3.presignTitle'.tr,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: t.foreground,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const AppBadge(
                    label: 'SigV4',
                    tone: AppBadgeTone.warning,
                    monospace: true,
                  ),
                ] else ...[
                  AppBadge(
                    label: 's3.sigV4Badge'.tr,
                    tone: AppBadgeTone.warning,
                    monospace: true,
                  ),
                  const SizedBox(width: 8),
                  if (expiresAtText != null)
                    Expanded(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          AppIcon(
                            AppIcons.clock,
                            size: 12,
                            color: t.mutedForeground,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              expiresAtText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'JetBrains Mono',
                                fontSize: 11,
                                color: t.mutedForeground,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
            const SizedBox(height: 11),

            // 有效期标签 + 独立整行 4 档分段选择器（绝不挤压截断）
            Row(
              children: [
                Expanded(
                  child: Text(
                    's3.presignExpiry'.tr,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: t.mutedForeground,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    !compact && expiresAtText != null
                        ? expiresAtText
                        : '${chosen.duration.inSeconds}s',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontFamily: 'JetBrains Mono',
                      fontSize: 10.5,
                      color: compact ? t.warning : t.mutedForeground,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            AppSegmentedControl<int>(
              value: _expiryIndex,
              height: 32,
              segments: [
                for (var i = 0; i < _expiries.length; i++)
                  AppSegment(
                    value: i,
                    label: compact
                        ? _expiries[i].labelKey.tr
                        : _expiries[i].shortKey.tr,
                  ),
              ],
              onChanged: _selectExpiry,
            ),
            const SizedBox(height: 11),

            // 签名 URL 预览槽（点击整块可复制）
            Text(
              's3.presignUrlTapHint'.tr,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: t.mutedForeground,
              ),
            ),
            const SizedBox(height: 5),
            if (compact)
              _buildUrlPreviewBox(t, maxLines: 4)
            else
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 88),
                child: _buildUrlPreviewBox(t, maxLines: 6),
              ),

            const SizedBox(height: 10),
            if (compact)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1.5),
                    child: AppIcon(
                      AppIcons.info,
                      size: 13,
                      color: t.mutedForeground,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      's3.presignSecurityNote'.tr,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.4,
                        color: t.mutedForeground,
                      ),
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  Expanded(
                    flex: 13,
                    child: _AmberTonalButton(
                      label: 's3.presignCopy'.tr,
                      icon: AppIcons.copy,
                      enabled: _presignUrl != null,
                      onPressed: () => _copyPresignUrl(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 10,
                    child: AppButton(
                      label: 's3.presignShare'.tr,
                      icon: AppIcons.share,
                      variant: AppButtonVariant.secondary,
                      size: AppButtonSize.sm,
                      expanded: true,
                      disabled: _presignUrl == null,
                      onPressed: _sharePresignUrl,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildUrlPreviewBox(AppTokens t, {required int maxLines}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _presignUrl != null ? () => _copyPresignUrl() : null,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: _insetBg(t),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: t.border),
        ),
        child: _loadingPresign
            ? Text(
                's3.presignGenerating'.tr,
                style: TextStyle(fontSize: 11.5, color: t.mutedForeground),
              )
            : _presignError != null
            ? Text(
                _presignError!,
                style: TextStyle(
                  fontSize: 11.5,
                  color: t.destructive,
                  height: 1.38,
                ),
              )
            : Text(
                _presignUrl ?? '',
                maxLines: maxLines,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'JetBrains Mono',
                  fontSize: 11,
                  color: t.foreground,
                  height: 1.4,
                ),
              ),
      ),
    );
  }

  Widget _buildCompactInfoFooter(BuildContext context, AppTokens t) {
    final radius = t.isMiuix ? 12.0 : (t.isForui ? 8.0 : 10.0);
    return Row(
      children: [
        Expanded(
          flex: 15,
          child: AppButton(
            label: 'sftp.download'.tr,
            icon: AppIcons.download,
            size: AppButtonSize.md,
            expanded: true,
            onPressed: () {
              Navigator.of(context).pop();
              widget.onDownload();
            },
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 10,
          child: AppButton(
            label: 'sftp.rename'.tr,
            icon: AppIcons.pencil,
            variant: AppButtonVariant.secondary,
            size: AppButtonSize.md,
            expanded: true,
            onPressed: () {
              Navigator.of(context).pop();
              widget.onRename();
            },
          ),
        ),
        const SizedBox(width: 8),
        Tooltip(
          message: 'common.delete'.tr,
          child: Semantics(
            button: true,
            label: 'common.delete'.tr,
            child: Material(
              color: t.destructiveContainer,
              borderRadius: BorderRadius.circular(radius),
              child: InkWell(
                borderRadius: BorderRadius.circular(radius),
                onTap: () {
                  Navigator.of(context).pop();
                  widget.onDelete();
                },
                child: Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(radius),
                    border: t.isMiuix
                        ? null
                        : Border.all(
                            color: t.destructive.withValues(alpha: 0.30),
                          ),
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(
                    AppIcons.trash,
                    size: 16,
                    color: t.onDestructiveContainer,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCompactShareFooter() {
    return Row(
      children: [
        Expanded(
          flex: 14,
          child: AppButton(
            label: 's3.presignCopy'.tr,
            icon: AppIcons.copy,
            size: AppButtonSize.md,
            expanded: true,
            disabled: _presignUrl == null,
            onPressed: () => _copyPresignUrl(),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 10,
          child: AppButton(
            label: 's3.presignShare'.tr,
            icon: AppIcons.share,
            variant: AppButtonVariant.secondary,
            size: AppButtonSize.md,
            expanded: true,
            disabled: _presignUrl == null,
            onPressed: _sharePresignUrl,
          ),
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.decoration,
    required this.label,
    required this.value,
    required this.sub,
    this.monospaceValue = false,
    this.monospaceSub = false,
  });

  final BoxDecoration decoration;
  final String label;
  final String value;
  final String sub;
  final bool monospaceValue;
  final bool monospaceSub;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: decoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: t.mutedForeground,
            ),
          ),
          const SizedBox(height: 2.5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: monospaceValue ? 'JetBrains Mono' : null,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: t.foreground,
            ),
          ),
          const SizedBox(height: 1.5),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: monospaceSub ? 'JetBrains Mono' : null,
              fontSize: 10,
              color: t.faintForeground,
            ),
          ),
        ],
      ),
    );
  }
}

class _PathBlockRow extends StatelessWidget {
  const _PathBlockRow({
    required this.label,
    required this.value,
    required this.onCopy,
  });

  final String label;
  final String value;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: t.mutedForeground,
                  ),
                ),
              ),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onCopy,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7.5,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: t.primaryContainer,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppIcon(
                        AppIcons.copy,
                        size: 11,
                        color: t.onPrimaryContainer,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'common.copy'.tr,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: t.onPrimaryContainer,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'JetBrains Mono',
              fontSize: 11.5,
              height: 1.4,
              color: t.foreground,
            ),
          ),
        ],
      ),
    );
  }
}

class _SpecRow extends StatelessWidget {
  const _SpecRow({required this.label, required this.value, this.onCopy});

  final String label;
  final String value;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 12,
        vertical: onCopy != null ? 5.5 : 8.5,
      ),
      child: Row(
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: t.mutedForeground)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'JetBrains Mono',
                fontSize: 11.5,
                color: t.foreground,
              ),
            ),
          ),
          if (onCopy != null) ...[
            const SizedBox(width: 6),
            AppIconButton(
              icon: AppIcons.copy,
              size: 26,
              iconSize: 13,
              subtle: true,
              color: t.primary,
              onPressed: onCopy,
            ),
          ],
        ],
      ),
    );
  }
}

/// 平板右栏专用的琥珀轻色「复制临时链接」按钮，避免与右下角实心主下载按钮争夺视觉重心。
class _AmberTonalButton extends StatelessWidget {
  const _AmberTonalButton({
    required this.label,
    required this.icon,
    required this.enabled,
    required this.onPressed,
  });

  final String label;
  final String icon;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.tokens;
    final radius = t.isMiuix ? 12.0 : (t.isForui ? 8.0 : 9.0);
    final fg = enabled ? t.warning : t.mutedForeground.withValues(alpha: 0.6);
    final bg = enabled ? t.warningSoft : t.well;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: enabled ? onPressed : null,
        child: Container(
          height: 34,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            border: !enabled || t.isMiuix
                ? null
                : Border.all(color: t.warningRing),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AppIcon(icon, size: 14, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
