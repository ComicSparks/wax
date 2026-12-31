import 'package:flutter/material.dart';
import 'package:wax/screens/browser_screen.dart';
import 'package:wax/screens/components/badge.dart';
import 'package:wax/screens/components/floating_tab_bar.dart';
import 'package:wax/screens/settings_screen.dart';
import 'package:wax/screens/shelf_screen.dart';

class AppScreen extends StatefulWidget {
  const AppScreen({Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _AppScreenState();
}

class _AppScreenState extends State<AppScreen> {
  int _index = 0;
  final _loaded = <int>{0};

  @override
  Widget build(BuildContext context) {
    return floatingTabShell(
      context: context,
      body: IndexedStack(
        index: _index,
        children: [
          const BrowserScreen(),
          _loaded.contains(1) ? const ShelfScreen() : const SizedBox.shrink(),
          _loaded.contains(2)
              ? const SettingsScreen(embedded: true)
              : const SizedBox.shrink(),
        ],
      ),
      index: _index,
      onChanged: (i) => setState(() {
        _index = i;
        _loaded.add(i);
      }),
      items: const [
        FloatingTabItem(
          label: "首页",
          icon: Icon(Icons.home_outlined),
          activeIcon: Icon(Icons.home),
        ),
        FloatingTabItem(
          label: "书架",
          icon: Icon(Icons.collections_bookmark_outlined),
          activeIcon: Icon(Icons.collections_bookmark),
        ),
        FloatingTabItem(
          label: "我的",
          icon: VersionBadged(child: Icon(Icons.person_outline)),
          activeIcon: VersionBadged(child: Icon(Icons.person)),
        ),
      ],
    );
  }
}
