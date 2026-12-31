import 'package:flutter/material.dart';

import '../basic/methods.dart';
import 'package:wax/src/rust/api/types.dart';
import 'components/comic_pager.dart';
import 'components/text_tabs.dart';

class RankScreen extends StatefulWidget {
  const RankScreen({Key? key}) : super(key: key);

  @override
  State<RankScreen> createState() => _RankScreenState();
}

class _RankScreenState extends State<RankScreen> {
  int _idx = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('排行'),
      ),
      body: Column(children: [
        TextTabs(
          labels: const ['日榜', '周榜', '月榜'],
          index: _idx,
          onChanged: (index) {
            setState(() {
              _idx = index;
            });
          },
        ),
        Expanded(
          child: ComicPager(
            key: Key("rank:$_idx"),
            onPage: _onPage,
          ),
        ),
      ]),
    );
  }

  Future<FetchComicResult> _onPage(int page) {
    var rankType = "";
    switch (_idx) {
      case 0:
        rankType = "day";
        break;
      case 1:
        rankType = "week";
        break;
      case 2:
        rankType = "month";
        break;
    }
    return methods.rankComic(rankType, page);
  }
}
