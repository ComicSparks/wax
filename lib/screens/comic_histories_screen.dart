import 'package:flutter/material.dart';
import 'package:wax/basic/commons.dart';
import 'package:wax/screens/components/comic_list.dart';

import '../basic/methods.dart';
import 'package:wax/src/rust/api/types.dart';
import 'components/comic_pager.dart';

class ComicHistoriesScreen extends StatefulWidget {
  final bool embedded;

  const ComicHistoriesScreen({this.embedded = false, Key? key}) : super(key: key);

  @override
  State<ComicHistoriesScreen> createState() => ComicHistoriesScreenState();
}

class ComicHistoriesScreenState extends State<ComicHistoriesScreen> {
  var key = UniqueKey();

  Future<void> reload() async {
    setState(() {
      key = UniqueKey();
    });
  }

  Future<void> _clearAll() async {
    var a = await confirmDialog(context, "清空所有历史记录", "确定吗?");
    if (a == true) {
      try {
        await methods.clearHistory();
        setState(() {
          key = UniqueKey(); // Reset the pager
        });
      } catch (e) {
        print("清空历史记录失败: $e");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pager = ComicPager(
      key: key,
      onPage: _onPage,
      menus: [
        PagerMenu(
          name: "删除此条历史记录",
          callback: (data) async {
            await methods.clearHistoryById(data.id);
            setState(() {
              key = UniqueKey(); // Reset the pager
            });
          },
        )
      ],
    );
    if (widget.embedded) {
      final fg = Theme.of(context).appBarTheme.foregroundColor ?? Colors.white;
      return Column(
        children: [
          Material(
            color: Theme.of(context).appBarTheme.backgroundColor ??
                Theme.of(context).primaryColor,
            child: IconTheme(
              data: IconThemeData(color: fg),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.delete_forever),
                      onPressed: _clearAll,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(child: pager),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text("历史记录"),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_forever),
            onPressed: _clearAll,
          ),
        ],
      ),
      body: pager,
    );
  }

  Future<FetchComicResult> _onPage(int page) async {
    return await methods.fetchHistory(page);
  }
}
