import 'dart:io';

import 'package:flutter/material.dart';
import 'package:wax/configs/host.dart';
import 'package:wax/configs/themes.dart';
import 'package:wax/configs/versions.dart';
import 'package:wax/screens/comic_histories_screen.dart';
import 'package:wax/screens/components/floating_tab_bar.dart';
import 'package:wax/screens/components/me_style.dart';
import 'package:wax/screens/components/recommend_links_panel.dart';
import 'package:wax/screens/pro_screen.dart';

import '../configs/app_orientation.dart';
import '../configs/content_convert.dart';
import '../configs/image_upscale.dart';
import '../configs/auto_clean.dart';
import '../configs/download_foreground_notice.dart';
import '../configs/full_screen_page_number.dart';
import '../configs/is_pro.dart';
import '../configs/login_state.dart';
import '../configs/no_reader_anime.dart';
import '../configs/show_viewed_mark.dart';
import '../configs/view_log_clean.dart';
import '../configs/volume_controller.dart';

class SettingsScreen extends StatefulWidget {
  final bool embedded;

  const SettingsScreen({this.embedded = false, Key? key}) : super(key: key);

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  @override
  void initState() {
    proEvent.subscribe(_setState);
    super.initState();
  }

  @override
  void dispose() {
    proEvent.unsubscribe(_setState);
    super.dispose();
  }

  void _setState(_) {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final accent = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: widget.embedded
          ? null
          : AppBar(
              title: const Text("设置"),
            ),
      body: ListView(
        padding: EdgeInsets.only(
          top: widget.embedded ? MediaQuery.paddingOf(context).top + 8 : 0,
          bottom: FloatingTabScope.of(context),
        ),
        children: [
          const RecommendLinksPanel(),
          const MeGroupLabel("账号"),
          const VersionInfo(),
          const LoginStateSetting(),
          hostSetting(),
          const SizedBox(height: 8),
          MeCardGroup(
            children: [
              MeRow(
                icon: Icons.history,
                color: accent,
                label: "历史记录",
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (BuildContext context) {
                      return const ComicHistoriesScreen();
                    }),
                  );
                },
              ),
            ],
          ),
          const Divider(),
          lightThemeSetting(),
          darkThemeSetting(),
          contentConvertSetting(),
          const Divider(),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('阅读'),
            ),
          ),
          StatefulBuilder(
            builder: (context, setState) {
              return Column(
                children: imageUpscaleTiles(context, setState, reader: false),
              );
            },
          ),
          noReaderAnimeSetting(),
          volumeControllerSetting(),
          fullScreenPageNumberSetting(),
          showViewedMarkSetting(),
          appOrientationWidget(),
          const Divider(),
          viewLogCleanSetting(),
          autoCleanSetting(),
          if (Platform.isAndroid) downloadForegroundNoticeSetting(),
          const MeGroupLabel("系统"),
          MeCardGroup(
            children: [
              MeRow(
                icon: isPro ? Icons.offline_bolt : Icons.offline_bolt_outlined,
                color: Colors.orange.shade700,
                label: "发电",
                subtitle: isPro ? "发电中" : null,
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (BuildContext context) {
                      return const ProScreen();
                    }),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
