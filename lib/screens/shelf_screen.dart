import 'package:flutter/material.dart';
import 'package:wax/basic/commons.dart';

import 'comic_histories_screen.dart';
import 'components/shelf_tabs.dart';
import 'downloads_screen.dart';
import 'favourite_screen.dart';
import 'online_histories_screen.dart';

class ShelfScreen extends StatefulWidget {
  const ShelfScreen({Key? key}) : super(key: key);

  @override
  State<ShelfScreen> createState() => _ShelfScreenState();
}

class _ShelfScreenState extends State<ShelfScreen> with RouteAware {
  int _tab = 0;
  bool _visible = false;
  bool _visibilityReady = false;
  final _loaded = <int>{0};
  final _favouriteKey = GlobalKey<FavouriteScreenState>();
  final _downloadKey = GlobalKey<DownloadsScreenState>();
  final _historyKey = GlobalKey<ComicHistoriesScreenState>();
  final _onlineHistoryKey = GlobalKey<OnlineHistoriesScreenState>();

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) {
      routeObserver.subscribe(this, route);
    }
    // IndexedStack keeps offstage tabs alive with Visibility.maintain,
    // so TickerMode stays enabled. Visibility.of tracks the selected tab.
    // Skip the first callback: tabs already load in initState, and treating
    // the initial hidden→visible transition as a return would fetch twice.
    final visible = Visibility.of(context);
    if (!_visibilityReady) {
      _visibilityReady = true;
      _visible = visible;
      return;
    }
    if (visible && !_visible) {
      _reloadLoadedTabs();
    }
    _visible = visible;
  }

  @override
  void didPopNext() {
    if (_visible) {
      _reloadLoadedTabs();
    }
  }

  void _reloadTab(int tab) {
    switch (tab) {
      case 0:
        _favouriteKey.currentState?.reload();
        break;
      case 1:
        _downloadKey.currentState?.reload();
        break;
      case 2:
        _historyKey.currentState?.reload();
        break;
      case 3:
        _onlineHistoryKey.currentState?.reload();
        break;
    }
  }

  void _reloadLoadedTabs() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final tab in _loaded) {
        _reloadTab(tab);
      }
    });
  }

  void _onTabChanged(int i) {
    final alreadyLoaded = _loaded.contains(i);
    setState(() {
      _tab = i;
      _loaded.add(i);
    });
    if (!alreadyLoaded) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _reloadTab(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          SizedBox(height: MediaQuery.paddingOf(context).top),
          SizedBox(
            height: 50,
            child: Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(top: 4, bottom: 10),
                child: ShelfTextTabs(
                  labels: const ["在线收藏", "离线下载", "浏览记录", "在线记录"],
                  index: _tab,
                  onChanged: _onTabChanged,
                ),
              ),
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: _tab,
              children: [
                FavouriteScreen(key: _favouriteKey, embedded: true),
                _loaded.contains(1)
                    ? DownloadsScreen(key: _downloadKey, embedded: true)
                    : const SizedBox.shrink(),
                _loaded.contains(2)
                    ? ComicHistoriesScreen(key: _historyKey, embedded: true)
                    : const SizedBox.shrink(),
                _loaded.contains(3)
                    ? OnlineHistoriesScreen(key: _onlineHistoryKey, embedded: true)
                    : const SizedBox.shrink(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
