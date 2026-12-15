import 'dart:io';

import 'package:flutter/material.dart';
import 'package:wax/configs/host.dart';
import 'package:wax/configs/themes.dart';
import 'package:wax/configs/versions.dart';
import 'package:wax/screens/comic_histories_screen.dart';
import 'package:wax/screens/components/recommend_links_panel.dart';
import 'package:wax/screens/pro_screen.dart';

import '../configs/app_orientation.dart';
import '../configs/content_convert.dart';
import '../configs/image_upscale.dart';
import '../configs/onnx_models.dart';
import '../configs/auto_clean.dart';
import '../configs/download_foreground_notice.dart';
import '../configs/full_screen_page_number.dart';
import '../configs/is_pro.dart';
import '../configs/login_state.dart';
import '../configs/no_reader_anime.dart';
import '../configs/show_viewed_mark.dart';
import '../configs/view_log_clean.dart';
import '../configs/volume_controller.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("设置"),
        actions: const [
          ProAction(),
        ],
      ),
      body: ListView(
        children: [
          const Divider(),
          const VersionInfo(),
          const RecommendLinksPanel(),
          const Divider(),
          const LoginStateSetting(),
          hostSetting(),
          const Divider(),
          ListTile(
            title: const Text("历史记录"),
            onTap: () {
              Navigator.of(context)
                  .push(MaterialPageRoute(builder: (BuildContext context) {
                return const ComicHistoriesScreen();
              }));
            },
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
              final count = onnxModels.length;
              final selected = selectedOnnxModel;
              return Column(
                children: [
                  ...imageUpscaleTiles(context, setState, reader: false),
                  ListTile(
                    leading: const Icon(Icons.model_training_outlined),
                    title: const Text('ONNX 模型'),
                    subtitle: Text(
                      selected != null
                          ? '已选用 ${selected.name}（共 $count 个）'
                          : (count == 0 ? '导入 / 删除自备 .onnx' : '已导入 $count 个，未选用'),
                    ),
                    onTap: () async {
                      await openOnnxModelsScreen(context);
                      setState(() {});
                    },
                  ),
                ],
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
          const Divider(),
        ],
      ),
    );
  }
}

class ProAction extends StatefulWidget {
  const ProAction({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _ProActionState();
}

class _ProActionState extends State<ProAction> {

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

  _setState(_) {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return proAction();
  }

  Widget proAction() {
    return IconButton(
      onPressed: () {
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (BuildContext context) {
          return const ProScreen();
        }));
      },
      icon: Icon(
        isPro ? Icons.offline_bolt : Icons.offline_bolt_outlined,
      ),
    );
  }
}
