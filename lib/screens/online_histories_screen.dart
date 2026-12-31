import 'package:flutter/material.dart';
import 'package:wax/basic/commons.dart';
import 'package:wax/configs/login_state.dart';
import 'package:wax/screens/components/comic_list.dart';

import '../basic/methods.dart';
import 'package:wax/src/rust/api/types.dart';
import 'components/comic_pager.dart';

class OnlineHistoriesScreen extends StatefulWidget {
  final bool embedded;

  const OnlineHistoriesScreen({this.embedded = false, Key? key})
      : super(key: key);

  @override
  State<OnlineHistoriesScreen> createState() => OnlineHistoriesScreenState();
}

class OnlineHistoriesScreenState extends State<OnlineHistoriesScreen> {
  var key = UniqueKey();

  @override
  void initState() {
    loginEvent.subscribe(_onLogin);
    super.initState();
  }

  @override
  void dispose() {
    loginEvent.unsubscribe(_onLogin);
    super.dispose();
  }

  void _onLogin(_) {
    if (mounted) {
      setState(() {
        key = UniqueKey();
      });
    }
  }

  Future<void> reload() async {
    setState(() {
      key = UniqueKey();
    });
  }

  Future<void> _clearAll() async {
    var a = await confirmDialog(context, "清空所有在线记录", "确定吗?");
    if (a == true) {
      try {
        await methods.clearOnlineHistory();
        setState(() {
          key = UniqueKey();
        });
      } catch (e) {
        print("清空在线记录失败: $e");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loginState != LoginState.success) {
      return _loginHint();
    }
    final pager = ComicPager(
      key: key,
      onPage: _onPage,
      menus: [
        PagerMenu(
          name: "删除此条在线记录",
          callback: (data) async {
            await methods.deleteOnlineHistory(data.id);
            setState(() {
              key = UniqueKey();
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
        title: const Text("在线记录"),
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

  Widget _loginHint() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text("登录后可查看账号在线记录"),
          const SizedBox(height: 12),
          TextButton(
            onPressed: () async {
              await loginDialog(context);
            },
            child: const Text("去登录"),
          ),
        ],
      ),
    );
  }

  Future<FetchComicResult> _onPage(int page) async {
    return await methods.fetchOnlineHistory(page);
  }
}
