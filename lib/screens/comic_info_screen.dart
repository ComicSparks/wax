import 'package:flutter/material.dart';
import 'package:wax/basic/methods.dart';
import 'package:wax/src/rust/api/types.dart';

import '../basic/commons.dart';
import '../configs/content_convert.dart';
import 'browser_screen.dart';
import 'comic_reader_screen.dart';
import 'components/content_builder.dart';
import 'components/expanding_detail_bar.dart';
import 'components/images.dart';

class ComicInfoScreen extends StatefulWidget {
  final ComicSimple comicSimple;

  const ComicInfoScreen(this.comicSimple, {Key? key}) : super(key: key);

  @override
  State<StatefulWidget> createState() => _ComicInfoScreenState();
}

class _ComicInfoScreenState extends State<ComicInfoScreen> with RouteAware {
  late Future<ComicInfoResult> _future;
  late Future<FetchComicResult> _chaptersFuture;
  late Future<int> _postionFuture;
  late Future<bool> _hasDownloadFuture;
  final _scroll = ScrollController();
  var _titleExpanded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void didPopNext() {
    Future.delayed(Duration.zero, () async {
      setState(() {
        _postionFuture = methods.loadViewLog(widget.comicSimple.id);
      });
    });
  }

  Future<ComicInfoResult> _loadComic() async {
    var info = await methods.comicInfo(widget.comicSimple.id);
    var _ = methods.saveViewInfo(widget.comicSimple); // 在后台线程保存浏览记录
    return info;
  }

  @override
  void initState() {
    _future = _loadComic();
    _chaptersFuture = methods.comicChapters(widget.comicSimple.id);
    _postionFuture = methods.loadViewLog(widget.comicSimple.id);
    _hasDownloadFuture = methods.hasDownload(widget.comicSimple.id);
    _scroll.addListener(_onScroll);
    super.initState();
  }

  void _onScroll() {
    final expanded = _scroll.offset > detailTitleRevealOffset;
    if (expanded != _titleExpanded) {
      setState(() => _titleExpanded = expanded);
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    routeObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            top: detailBarCollapsedHeight(context),
            child: Stack(
              children: [
                _body(),
                _readContinueButton(),
                SafeArea(
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        right: 30,
                        bottom: 30,
                      ),
                      child: _readButton(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ExpandingDetailBar(
            expanded: _titleExpanded,
            title: CcText(widget.comicSimple.title),
            actions: [
              FutureBuilder(
                future: _future,
                builder: (BuildContext context,
                    AsyncSnapshot<ComicInfoResult> snapshot1) {
                  if (snapshot1.hasError ||
                      snapshot1.connectionState != ConnectionState.done) {
                    return Container();
                  }
                  return FutureBuilder(
                    future: _hasDownloadFuture,
                    builder:
                        (BuildContext context, AsyncSnapshot<bool> snapshot2) {
                      if (snapshot2.hasError ||
                          snapshot2.connectionState != ConnectionState.done) {
                        return Container();
                      }
                      if (snapshot2.requireData) {
                        return IconButton(
                          onPressed: () {},
                          icon: const Icon(Icons.download_done),
                        );
                      } else {
                        return IconButton(
                          onPressed: () async {
                            var targets = <ComicSimple>[widget.comicSimple];
                            var tip = "下载这个漫画吗？";
                            try {
                              final chapters = await _chaptersFuture;
                              if (chapters.comics.isNotEmpty) {
                                targets =
                                    chapters.comics.map(_chapterComic).toList();
                                tip = "这是合集，下载全部 ${targets.length} 话吗？";
                              }
                            } catch (_) {}
                            var confirm =
                                await confirmDialog(context, "下载", tip);
                            if (confirm) {
                              await methods.pushToDownloads(targets);
                              setState(() {
                                _hasDownloadFuture = methods
                                    .hasDownload(widget.comicSimple.id);
                              });
                              defaultToast(context, "已加入下载队列");
                            }
                          },
                          icon: const Icon(Icons.download),
                        );
                      }
                    },
                  );
                },
              ),
              _favouriteAction(),
            ],
          ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    return ContentBuilder(
      future: _future,
      onRefresh: () async {
        setState(() {
          _future = _loadComic();
          _chaptersFuture = methods.comicChapters(widget.comicSimple.id);
          _postionFuture = methods.loadViewLog(widget.comicSimple.id);
        });
      },
      successBuilder:
          (BuildContext context, AsyncSnapshot<ComicInfoResult> snapshot) {
        var item = snapshot.data!;
        var mq = MediaQuery.of(context);
        var imageWidth =
            (mq.size.width < mq.size.height) ? mq.size.width : mq.size.height;
        imageWidth = imageWidth / 2;
        var subColor = Color.alphaBlend(
          Colors.grey.shade500.withAlpha(80),
          (Theme.of(context).textTheme.bodyLarge?.color ?? Colors.black),
        );
        return ListView(
          controller: _scroll,
          children: [
            Container(height: 20),
            Align(
              alignment: Alignment.center,
              child: SizedBox(
                width: imageWidth,
                child: HorizontalStretchComicImage(
                    url: widget.comicSimple.cover,
                    originSize: Size(
                      coverWidth.toDouble(),
                      coverHeight.toDouble(),
                    ),
                  ),
                ),
              ),
            Container(height: 20),
            Container(
              margin: const EdgeInsets.only(left: 20, right: 20),
              child: GestureDetector(
                onLongPress: () {
                  confirmCopy(context, widget.comicSimple.title);
                },
                child: CcText(
                  widget.comicSimple.title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
            Container(height: 10),
            Align(
              alignment: Alignment.center,
              child: Text.rich(TextSpan(
                style: TextStyle(
                  fontSize: 12,
                  color: subColor,
                ),
                children: [
                  WidgetSpan(
                    child: Icon(
                      Icons.calendar_today_outlined,
                      size: 12,
                      color: subColor,
                    ),
                  ),
                  const TextSpan(text: " "),
                  const TextSpan(text: "  "),
                ],
              )),
            ),
            Container(height: 10),
            Container(
              margin: const EdgeInsets.only(left: 20, right: 20),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: (item.comicInfo.labels.map(_buildLabel)).toList(),
              ),
            ),
            Container(height: 10),
            Container(
              margin: const EdgeInsets.only(left: 20, right: 20),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: (item.comicInfo.tags.map(_buildTag)).toList(),
              ),
            ),
            _chapterList(),
          ],
        );
      },
    );
  }

  Widget _readContinueButton() {
    return FutureBuilder<FetchComicResult>(
      future: _chaptersFuture,
      builder: (context, chapterSnap) {
        final isSeries = chapterSnap.connectionState == ConnectionState.done &&
            (chapterSnap.data?.comics.isNotEmpty ?? false);
        if (isSeries) {
          return Container();
        }
        return FutureBuilder(
          key: const Key("CONTINUE_READ_BUTTON"),
          future: _postionFuture,
          builder: (BuildContext context, AsyncSnapshot<int> snapshot) {
            if (snapshot.connectionState == ConnectionState.done &&
                !snapshot.hasError) {
              final position = snapshot.requireData;
              if (position > 0) {
                return SafeArea(
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: Padding(
                      padding: const EdgeInsets.only(
                        right: 100,
                        bottom: 30,
                      ),
                      child: FloatingActionButton(
                        heroTag: "comic_info_continue_read",
                        onPressed: () {
                          _openReader(widget.comicSimple, initRank: position);
                        },
                        child: const Icon(Icons.auto_stories),
                      ),
                    ),
                  ),
                );
              }
            }
            return Container();
          },
        );
      },
    );
  }

  Widget _readButton() {
    return FutureBuilder(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<ComicInfoResult> snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError) {
          return FloatingActionButton(
            key: const Key("READ_BUTTON"),
            heroTag: "comic_info_read",
            onPressed: () async {
              var target = widget.comicSimple;
              var initRank = 0;
              try {
                final chapters = await _chaptersFuture;
                if (chapters.comics.isNotEmpty) {
                  final series = chapters.comics.map(_chapterComic).toList();
                  target = series.first;
                  initRank = await methods.loadViewLog(target.id);
                  _openReader(
                    target,
                    initRank: initRank,
                    chapters: series,
                    chapterIndex: 0,
                    series: widget.comicSimple,
                  );
                  return;
                }
              } catch (_) {}
              _openReader(target, initRank: initRank);
            },
            child: const Icon(Icons.menu_book),
          );
        }
        return Container();
      },
    );
  }

  Widget _favouriteAction() {
    return FutureBuilder(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<ComicInfoResult> snapshot) {
        if (snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError) {
          return IconButton(
            tooltip: "收藏",
            onPressed: () {
              () async {
                try {
                  // 获取所有收藏夹
                  var result = await methods.favoritesPartitions();
                  var partitions = result.partitionList;
                  // 如果服务端还没有任何收藏夹，先创建一个默认分类
                  if (partitions.isEmpty) {
                    await methods.createFavoritesPartition("默认分类");
                    result = await methods.favoritesPartitions();
                    partitions = result.partitionList;
                  }
                  if (partitions.isEmpty) {
                    defaultToast(context, "没有可用收藏夹");
                    return;
                  }

                  FavoritesPartitionDto target;
                  if (partitions.length > 1) {
                    final chosen = await chooseEntity<FavoritesPartitionDto>(
                      context,
                      "选择收藏夹",
                      partitions.map((e) => Entity(ccConvert(e.name), e)).toList(),
                    );
                    if (chosen == null) {
                      return;
                    }
                    target = chosen.value;
                  } else {
                    target = partitions.first;
                  }

                  // 加入收藏夹
                  await methods.favoriteComic(
                    widget.comicSimple.id,
                    target.id,
                  );
                  //
                  defaultToast(context, "收藏成功");
                } catch (e) {
                  print("$e");
                  defaultToast(context, "收藏失败");
                }
              }();
            },
            icon: const Icon(Icons.favorite),
          );
        }
        return Container();
      },
    );
  }

  ComicSimple _chapterComic(ComicSimple chapter) {
    return ComicSimple(
      id: chapter.id,
      title: chapter.title,
      cover: chapter.cover.isNotEmpty ? chapter.cover : widget.comicSimple.cover,
      favouriteId: chapter.favouriteId,
    );
  }

  void _openReader(
    ComicSimple comic, {
    int initRank = 0,
    List<ComicSimple> chapters = const [],
    int chapterIndex = 0,
    ComicSimple? series,
  }) {
    Navigator.of(context).push(MaterialPageRoute(builder: (BuildContext context) {
      return ComicReaderScreen(
        comic: comic,
        chapters: chapters,
        chapterIndex: chapterIndex,
        series: series,
        initRank: initRank,
        loadResult: () {
          return methods.comicPages(comic.id);
        },
      );
    }));
  }

  Widget _chapterList() {
    return FutureBuilder<FetchComicResult>(
      future: _chaptersFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done || snapshot.hasError) {
          return const SizedBox.shrink();
        }
        final chapters = snapshot.data?.comics ?? [];
        if (chapters.isEmpty) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(height: 10),
            const Padding(
              padding: EdgeInsets.only(left: 20, right: 20),
              child: Text(
                "章节",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            ...chapters.asMap().entries.map((entry) {
              final chapter = entry.value;
              return ListTile(
                title: CcText(chapter.title),
                trailing: const Icon(Icons.menu_book_outlined),
                onTap: () async {
                  final series = chapters.map(_chapterComic).toList();
                  final comic = series[entry.key];
                  var pos = 0;
                  try {
                    pos = await methods.loadViewLog(comic.id);
                  } catch (_) {}
                  _openReader(
                    comic,
                    initRank: pos,
                    chapters: series,
                    chapterIndex: entry.key,
                    series: widget.comicSimple,
                  );
                },
              );
            }),
          ],
        );
      },
    );
  }

  Widget _chip(String tag) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(999),
      ),
      child: CcText(
        tag,
        style: TextStyle(
          fontSize: 12.5,
          color: scheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildLabel(String tag) {
    return _chip(tag);
  }

  Widget _buildTag(String tag) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (BuildContext context) {
          return BrowserScreen(tag: tag);
        }));
      },
      child: _chip(tag),
    );
  }
}
