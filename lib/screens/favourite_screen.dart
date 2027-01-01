import 'package:flutter/material.dart';
import 'package:wax/basic/commons.dart';
import 'package:wax/configs/content_convert.dart';
import 'package:wax/basic/methods.dart';

import 'package:wax/src/rust/api/types.dart';
import '../configs/is_pro.dart';
import '../configs/login_state.dart';
import '../configs/pager_view_mode.dart';
import 'components/actions.dart';
import 'components/browser_bottom_sheet.dart';
import 'components/comic_pager.dart';

class FavouriteScreen extends StatefulWidget {
  final bool embedded;

  const FavouriteScreen({this.embedded = false, Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => FavouriteScreenState();
}

class FavouriteScreenState extends State<FavouriteScreen> {
  final List<FavoritesPartitionDto> _partitions = [];
  int _partitionId = 0;
  Key _pagerKey = UniqueKey();
  String _sort = "default";
  bool _searching = false;
  String _query = "";
  List<ComicSimple>? _selected;

  @override
  void initState() {
    loginEvent.subscribe(_onLogin);
    if (loginState == LoginState.success) {
      _refreshPartitions();
    }
    super.initState();
  }

  @override
  void dispose() {
    loginEvent.unsubscribe(_onLogin);
    super.dispose();
  }

  void _onLogin(_) {
    if (!mounted) return;
    if (loginState == LoginState.success) {
      reload();
    } else {
      setState(() {});
    }
  }

  String get _currentPartitionName {
    if (_partitionId == 0) {
      return "全部";
    }
    for (final p in _partitions) {
      if (p.id == _partitionId) {
        return p.name;
      }
    }
    return "全部";
  }

  Future<void> reload() async {
    if (loginState != LoginState.success) {
      if (mounted) setState(() {});
      return;
    }
    await _refreshPartitions();
    if (!mounted) return;
    setState(() {
      _pagerKey = UniqueKey();
    });
  }

  Future<void> _refreshPartitions() async {
    if (loginState != LoginState.success) {
      return;
    }
    try {
      final res = await methods.favoritesPartitions();
      _partitions
        ..clear()
        ..addAll(res.partitionList);
      if (_partitionId != 0 &&
          !_partitions.any((e) => e.id == _partitionId)) {
        _partitionId = 0;
        _pagerKey = UniqueKey();
      }
      setState(() {});
    } catch (e) {
      // 不打断收藏列表展示（仍可用“全部”）
      print("$e");
    }
  }

  Future<void> _choosePartition() async {
    if (_partitions.isEmpty) {
      await _refreshPartitions();
    }
    final items = <Entity<int>>[
      Entity("全部", 0),
      ..._partitions.map((e) => Entity(ccConvert(e.name), e.id)),
    ];
    final chosen = await chooseEntity<int>(
      context,
      "选择收藏夹",
      items,
    );
    if (chosen == null) {
      return;
    }
    if (_partitionId != chosen.value) {
      setState(() {
        _partitionId = chosen.value;
        _pagerKey = UniqueKey();
      });
    }
  }

  Future<void> _openPartitionManager() async {
    final selectedId = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _FavoritesPartitionManageSheet(
        currentPartitionId: _partitionId,
      ),
    );
    await _refreshPartitions();
    if (selectedId != null && selectedId != _partitionId) {
      setState(() {
        _partitionId = selectedId;
        _pagerKey = UniqueKey();
      });
    }
  }

  Widget _partitionTitle() {
    return InkWell(
      onTap: _choosePartition,
      child: Row(
        children: [
          const Text("收藏"),
          const SizedBox(width: 8),
          Expanded(
            child: _partitionId == 0
                ? Text(
                    _currentPartitionName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  )
                : CcText(
                    _currentPartitionName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    );
  }

  List<Widget> _actions() {
    return [
      if (!widget.embedded) ...alwaysInActions(),
      IconButton(
        onPressed: _openPartitionManager,
        icon: const Icon(Icons.folder_open),
        tooltip: "收藏夹管理",
      ),
      const BrowserBottomSheetAction(),
    ];
  }

  List<ComicSimple> _transform(List<ComicSimple> data) {
    var list = data;
    if (_query.trim().isNotEmpty) {
      final words = _query
          .toLowerCase()
          .split(RegExp(r'\s+'))
          .where((e) => e.isNotEmpty);
      list = list
          .where((c) => words.every((w) => c.title.toLowerCase().contains(w)))
          .toList();
    } else {
      list = List<ComicSimple>.of(list);
    }
    if (_sort == "title") {
      list.sort((a, b) => a.title.compareTo(b.title));
    } else if (_sort == "title_desc") {
      list.sort((a, b) => b.title.compareTo(a.title));
    } else if (_sort == "fav") {
      list.sort((a, b) => b.favouriteId.compareTo(a.favouriteId));
    }
    return list;
  }

  Future<void> _chooseSort() async {
    final chosen = await chooseMapDialog(
      context,
      title: "排序",
      values: const {
        "默认": "default",
        "标题": "title",
        "标题倒序": "title_desc",
        "收藏顺序": "fav",
      },
    );
    if (chosen == null) return;
    setState(() {
      _sort = chosen;
    });
  }

  Future<void> _toggleGrid() async {
    final next = currentPagerViewMode == PagerViewMode.cover
        ? PagerViewMode.info
        : PagerViewMode.cover;
    await setPagerViewMode(next);
    if (mounted) setState(() {});
  }

  void _toggleSelect() {
    if (_selected == null && !isPro) {
      defaultToast(context, "发电才能批量下载");
      return;
    }
    setState(() {
      _selected = _selected == null ? <ComicSimple>[] : null;
    });
  }

  Future<void> _downloadSelected() async {
    final selected = _selected;
    if (selected == null) return;
    if (!isPro) {
      defaultToast(context, "发电才能批量下载");
      return;
    }
    if (selected.isEmpty) {
      defaultToast(context, "请先选择漫画");
      return;
    }
    await methods.pushToDownloads(selected);
    if (!mounted) return;
    defaultToast(context, "已经加入下载队列");
    setState(() {
      _selected = null;
    });
  }

  Widget _tool(IconData icon, VoidCallback onTap, {String? tooltip}) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      onPressed: onTap,
      icon: Icon(icon, size: 20),
    );
  }

  Widget _favoriteToolbar() {
    final scheme = Theme.of(context).colorScheme;
    if (_selected != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Text("已选 ${_selected!.length}"),
            const Spacer(),
            TextButton(
              onPressed: _downloadSelected,
              child: const Text("下载"),
            ),
            TextButton(
              onPressed: () => setState(() => _selected = null),
              child: const Text("完成"),
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Flexible(
                child: InkWell(
                  onTap: _choosePartition,
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    height: 32,
                    padding: const EdgeInsets.symmetric(horizontal: 11),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.filter_alt_outlined,
                            size: 14, color: scheme.primary),
                        const SizedBox(width: 4),
                        Flexible(
                          child: _partitionId == 0
                              ? Text(
                                  _currentPartitionName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.primary,
                                  ),
                                )
                              : CcText(
                                  _currentPartitionName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.primary,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const Spacer(),
              _tool(Icons.swap_vert, _chooseSort, tooltip: "排序"),
              _tool(
                _searching ? Icons.close : Icons.search,
                () => setState(() {
                  _searching = !_searching;
                  if (!_searching) _query = "";
                }),
                tooltip: "搜索",
              ),
              _tool(
                currentPagerViewMode == PagerViewMode.cover
                    ? Icons.view_list
                    : Icons.grid_view,
                _toggleGrid,
                tooltip: "列表或网格",
              ),
              _tool(Icons.library_add_check_outlined, _toggleSelect,
                  tooltip: "多选"),
              _tool(Icons.folder_open, _openPartitionManager, tooltip: "收藏夹管理"),
            ],
          ),
        ),
        if (_searching)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                isDense: true,
                hintText: "搜索已加载的收藏",
                border: OutlineInputBorder(),
              ),
            ),
          ),
      ],
    );
  }

  Widget _loginHint() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text("登录后可查看账号收藏"),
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

  @override
  Widget build(BuildContext context) {
    if (loginState != LoginState.success) {
      final hint = _loginHint();
      if (widget.embedded) {
        return hint;
      }
      return Scaffold(
        appBar: AppBar(title: const Text("收藏")),
        body: hint,
      );
    }
    final pager = ComicPager(
      key: _pagerKey,
      onPage: _fetch,
      transform: widget.embedded ? _transform : null,
      externalSelected: widget.embedded ? _selected : null,
      hideSelectionActions: widget.embedded,
      onSelectionChanged: widget.embedded ? () => setState(() {}) : null,
    );
    if (widget.embedded) {
      return Column(
        children: [
          _favoriteToolbar(),
          Expanded(child: pager),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: _partitionTitle(),
        actions: _actions(),
      ),
      body: pager,
    );
  }

  Future<FetchComicResult> _fetch(int page) async {
    return methods.favoriteList(_partitionId, page);
  }
}

class _FavoritesPartitionManageSheet extends StatefulWidget {
  final int currentPartitionId;

  const _FavoritesPartitionManageSheet({
    required this.currentPartitionId,
  });

  @override
  State<_FavoritesPartitionManageSheet> createState() =>
      _FavoritesPartitionManageSheetState();
}

class _FavoritesPartitionManageSheetState
    extends State<_FavoritesPartitionManageSheet> {
  bool _loading = true;
  List<FavoritesPartitionDto> _partitions = [];

  @override
  void initState() {
    _load();
    super.initState();
  }

  Future<void> _load() async {
    try {
      setState(() {
        _loading = true;
      });
      final res = await methods.favoritesPartitions();
      setState(() {
        _partitions = res.partitionList;
        _loading = false;
      });
    } catch (e) {
      print("$e");
      if (mounted) {
        defaultToast(context, "加载收藏夹失败: $e");
      }
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _create() async {
    final name = await displayTextInputDialog(
      context,
      title: "新建收藏夹",
      hint: "输入收藏夹名称",
    );
    if (name == null || name.trim().isEmpty) {
      return;
    }
    try {
      await methods.createFavoritesPartition(name.trim());
      await _load();
      defaultToast(context, "创建成功");
    } catch (e) {
      defaultToast(context, "创建失败: $e");
    }
  }

  Future<void> _rename(FavoritesPartitionDto dto) async {
    final name = await displayTextInputDialog(
      context,
      title: "重命名收藏夹",
      src: dto.name,
      hint: "输入新名称",
    );
    if (name == null || name.trim().isEmpty || name.trim() == dto.name) {
      return;
    }
    try {
      await methods.renameFavoritesPartition(dto.id, name.trim());
      await _load();
      defaultToast(context, "修改成功");
    } catch (e) {
      defaultToast(context, "修改失败: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.7;
    return SafeArea(
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            ListTile(
              title: const Text("收藏夹管理"),
              trailing: IconButton(
                icon: Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            const Divider(height: 1),
            if (_loading)
              const Expanded(
                child: Center(child: CircularProgressIndicator()),
              )
            else
              Expanded(
                child: ListView(
                  children: [
                    ListTile(
                      leading: Icon(Icons.add),
                      title: const Text("新建收藏夹"),
                      onTap: _create,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: Icon(Icons.all_inbox),
                      title: const Text("全部"),
                      subtitle: const Text("所有收藏的漫画"),
                      selected: widget.currentPartitionId == 0,
                      onTap: () => Navigator.of(context).pop(0),
                    ),
                    ..._partitions.map(
                      (p) => ListTile(
                        leading: Icon(Icons.folder),
                        title: CcText(p.name),
                        subtitle: Text("ID: ${p.id}"),
                        selected: widget.currentPartitionId == p.id,
                        onTap: () => Navigator.of(context).pop(p.id),
                        trailing: PopupMenuButton<String>(
                          icon: Icon(Icons.more_vert),
                          onSelected: (value) async {
                            if (value == "rename") {
                              await _rename(p);
                              return;
                            }
                            if (value == "delete") {
                              final choose = await chooseListDialog<String>(
                                context,
                                title: "删除收藏夹 ${ccConvert(p.name)} ?",
                                values: ["删除", "取消"],
                              );
                              if (choose != "删除") {
                                return;
                              }
                              try {
                                await methods.deleteFavoritesPartition(
                                  p.id,
                                );
                                defaultToast(context, "删除成功");
                                if (widget.currentPartitionId ==
                                    p.id) {
                                  Navigator.of(context).pop(0);
                                  return;
                                }
                                await _load();
                              } catch (e) {
                                defaultToast(context, "删除失败: $e");
                              }
                            }
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: "rename",
                              child: Text("编辑名称"),
                            ),
                            PopupMenuItem(
                              value: "delete",
                              child: Text("删除收藏夹"),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
