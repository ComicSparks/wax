import 'package:flutter/gestures.dart';
import 'dart:async' show Future;
import 'package:event/event.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:wax/basic/methods.dart';
import 'onnx_models.dart';

import '../basic/commons.dart';
import '../screens/components/badge.dart';

const _versionAssets = 'lib/assets/version.txt';
RegExp _versionExp = RegExp(r"^v\d+\.\d+.\d+$");

Future _openRelease() async {
  final url = _downloadUrl;
  if (url == null || url.isEmpty) {
    return;
  }
  openUrl(url);
}

late String _version;
String? _latestVersion;
String? _latestVersionInfo;
String? _downloadUrl;

Future initVersion() async {
  try {
    _version = (await rootBundle.loadString(_versionAssets)).trim();
  } catch (e) {
    _version = "dirty";
  }
}

var versionEvent = Event<EventArgs>();

String currentVersion() {
  return _version;
}

String? latestVersion() {
  return _latestVersion;
}

String? latestVersionInfo() {
  return _latestVersionInfo;
}

Future autoCheckNewVersion() {
  return _versionCheck();
}

bool dirtyVersion() {
  return !_versionExp.hasMatch(_version);
}

// maybe exception
Future _versionCheck() async {
  if (_versionExp.hasMatch(_version)) {
    final config = await methods.fetchWaxConfig();
    final latestVersion = (config["latestVersion"] ?? "").toString().trim();
    final changeLog = (config["changeLog"] ?? "").toString();
    final downloadUrl = (config["downloadUrl"] ?? "").toString().trim();
    _downloadUrl = downloadUrl.isEmpty ? null : downloadUrl;

    final compare = _compareSemVer(latestVersion, _version);
    if (compare > 0) {
      _latestVersion = latestVersion;
      _latestVersionInfo = changeLog;
    } else {
      _latestVersion = null;
      _latestVersionInfo = null;
    }
  } // else dirtyVersion
  versionEvent.broadcast();
}

String formatDateTimeToDateTime(DateTime c) {
  try {
    return "${add0(c.year, 4)}-${add0(c.month, 2)}-${add0(c.day, 2)} ${add0(c.hour, 2)}:${add0(c.minute, 2)}";
  } catch (e) {
    return "-";
  }
}

class VersionInfo extends StatefulWidget {
  const VersionInfo({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _VersionInfoState();
}

class _VersionInfoState extends State<VersionInfo> {
  @override
  void initState() {
    versionEvent.subscribe(_onVersion);
    super.initState();
  }

  @override
  void dispose() {
    versionEvent.unsubscribe(_onVersion);
    super.dispose();
  }

  void _onVersion(dynamic a) {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.only(left: 20, right: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '软件版本 : $_version',
            style: const TextStyle(
              height: 1.3,
            ),
          ),
          Row(
            children: [
              const Text(
                "检查更新 : ",
                style: TextStyle(
                  height: 1.3,
                ),
              ),
              "dirty" == _version
                  ? _buildDirty()
                  : _buildNewVersion(_latestVersion),
              Expanded(child: Container()),
            ],
          ),
          if (onnxNotice != null) Text(onnxNotice!, style: const TextStyle(height: 1.3)),
          _buildNewVersionInfo(_latestVersionInfo),
        ],
      ),
    );
  }

  Widget _buildNewVersion(String? latestVersion) {
    if (latestVersion != null) {
      return Text.rich(
        TextSpan(
          children: [
            WidgetSpan(
              child: VersionBadged(
                child: Container(
                  padding: const EdgeInsets.only(right: 12),
                  child: Text(
                    latestVersion,
                    style: const TextStyle(height: 1.3),
                  ),
                ),
              ),
            ),
            const TextSpan(text: "  "),
            TextSpan(
              text: "去下载",
              style: TextStyle(
                height: 1.3,
                color: Theme.of(context).colorScheme.primary,
              ),
              recognizer: TapGestureRecognizer()
                ..onTap = _openRelease,
            ),
          ],
        ),
      );
    }
    return Text.rich(
      TextSpan(
        children: [
          const TextSpan(text: "未检测到新版本", style: TextStyle(height: 1.3)),
        ],
      ),
    );
  }

  Widget _buildDirty() {
    return const VersionBadged(
      child: Text(
        "开发版本",
        style: TextStyle(height: 1.3),
      ),
    );
  }

  Widget _buildNewVersionInfo(String? latestVersionInfo) {
    if (latestVersionInfo != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Divider(
            thickness: 0.6,
            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
          ),
          const Text("更新内容:"),
          Container(
            padding: EdgeInsets.all(15),
            child: Text(
              latestVersionInfo,
              style: TextStyle(),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(
          thickness: 0.6,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.08),
        ),
        Container(padding: const EdgeInsets.all(15)),
      ],
    );
  }
}

var _display = true;

void versionPop(BuildContext context) {
  final latest = latestVersion();
  if (latest == null || !_display) {
    return;
  }

  final force = _isForceUpgrade(currentVersion(), latest);
  _display = false;
  TopConfirm.topConfirm(
    context,
    "发现新版本",
    force ? "发现新版本 $latest，请立即更新后继续使用" : "发现新版本 $latest，建议更新",
    force: force,
    primaryText: "去下载",
    onPrimary: _openRelease,
  );
}

class _SemVer {
  final int major;
  final int minor;
  final int patch;

  const _SemVer(this.major, this.minor, this.patch);

  static _SemVer? parse(String input) {
    if (input.startsWith('v')) {
      input = input.substring(1);
    }
    final regExp = RegExp(r'^(\d+)\.(\d+)\.(\d+)$');
    final m = regExp.firstMatch(input);
    if (m == null) return null;
    return _SemVer(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
    );
  }

  @override
  String toString() {
    return '$major.$minor.$patch';
  }
}

bool _isForceUpgrade(String current, String latest) {
  final c = _SemVer.parse(current);
  final l = _SemVer.parse(latest);
  if (c == null || l == null) return false;
  return l.minor > c.minor;
}

int _compareSemVer(String a, String b) {
  final va = _SemVer.parse(a);
  final vb = _SemVer.parse(b);
  if (va == null || vb == null) {
    return 0;
  }
  if (va.major != vb.major) {
    return va.major.compareTo(vb.major);
  }
  if (va.minor != vb.minor) {
    return va.minor.compareTo(vb.minor);
  }
  return va.patch.compareTo(vb.patch);
}

class TopConfirm {
  static topConfirm(BuildContext context, String title, String message,
      {bool force = false,
      String primaryText = "朕知道了",
      Future<void> Function()? onPrimary,
      Function()? afterIKnown}) {
    late OverlayEntry overlayEntry;
    overlayEntry = OverlayEntry(builder: (BuildContext context) {
      return LayoutBuilder(
        builder: (
            BuildContext context,
            BoxConstraints constraints,
            ) {
          var mq = MediaQuery.of(context).size.width - 30;
          return Material(
            color: Colors.transparent,
            child: Container(
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(.35),
              ),
              child: Column(
                children: [
                  Expanded(child: Container()),
                  Container(
                    width: mq,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      children: [
                        Container(height: 30),
                        Text(
                          title,
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 28,
                          ),
                        ),
                        Container(height: 15),
                        Text(
                          message,
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 16,
                          ),
                        ),
                        Container(height: 25),
                        MaterialButton(
                          elevation: 0,
                          color: Colors.black.withOpacity(.1),
                          onPressed: () {
                            if (onPrimary != null) {
                              onPrimary();
                            }
                            if (!force) {
                              overlayEntry.remove();
                            }
                            afterIKnown?.call();
                          },
                          child: Text(primaryText),
                        ),
                        Container(height: 30),
                      ],
                    ),
                  ),
                  Expanded(child: Container()),
                ],
              ),
            ),
          );
        },
      );
    });
    final OverlayState? overlay = Overlay.of(context);
    overlay?.insert(overlayEntry);
  }
}
