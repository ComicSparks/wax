import 'dart:async';
import 'dart:io';

import 'package:another_xlider/another_xlider.dart';
import 'package:another_xlider/models/slider_step.dart';
import 'package:another_xlider/models/tooltip/tooltip.dart';
import 'package:another_xlider/models/trackbar.dart';
import 'package:event/event.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wax/src/rust/api/types.dart';
import '../../basic/methods.dart';
import '../../configs/login_state.dart';
import 'package:wax/configs/content_convert.dart';
import 'package:wax/configs/image_upscale.dart';
import 'package:wax/configs/onnx_models.dart';
import '../../configs/reader_controller_type.dart';
import '../../configs/reader_direction.dart';
import '../../configs/reader_scroll_by_screen_percentage.dart';
import '../../configs/reader_slider_position.dart';
import '../../configs/reader_two_page_direction.dart';
import '../../configs/reader_type.dart';
import '../../configs/reader_side_inset.dart';
import '../../configs/reader_image_gap.dart';
import '../../configs/reader_wheel.dart';
import '../../configs/reader_zoom_scale.dart';
import '../../configs/two_page_direction.dart';
import '../configs/full_screen_page_number.dart';
import '../configs/drag_region_lock.dart';
import '../configs/gesture_speed.dart';
import '../configs/no_reader_anime.dart';
import '../configs/volume_controller.dart';
import './components/content_error.dart';
import './components/content_loading.dart';
import 'package:modal_bottom_sheet/modal_bottom_sheet.dart' as mbs;
import 'package:photo_view/photo_view.dart';
import 'package:photo_view/photo_view_gallery.dart';
import 'package:zoomable_positioned_list/zoomable_positioned_list.dart' as zoomable;

import 'components/images.dart';
import 'components/reader_wheel.dart';
import 'components/translate_overlay.dart';
import '../configs/webtoon_scroll_mode.dart';

class _OnlineReadReporter {
  static int? _aid;
  static int _page = 0;
  static int _t = 0;
  static int currentPage = 0;

  static void open(int aid) {
    if (loginState != LoginState.success) {
      return;
    }
    _aid = aid;
    _page = 0;
    _t = 0;
    currentPage = 0;
    _send(aid, 0);
  }

  static void onPage(int aid, int page) {
    currentPage = page;
    if (loginState != LoginState.success || _aid != aid || page <= 0) {
      return;
    }
    final delta = (page - _page).abs();
    final elapsed = DateTime.now().millisecondsSinceEpoch - _t;
    if (delta >= 10 || elapsed >= 30000) {
      _page = page;
      _t = DateTime.now().millisecondsSinceEpoch;
      _send(aid, page);
    }
  }

  static void flush(int aid, int page) {
    if (loginState != LoginState.success || _aid != aid || page <= 0) {
      return;
    }
    if (page == _page) {
      return;
    }
    _page = page;
    _t = DateTime.now().millisecondsSinceEpoch;
    _send(aid, page);
  }

  static void _send(int aid, int page) {
    methods.reportReadMark(aid, page).catchError((e) {
      print("上报在线记录失败: $e");
    });
  }
}

class ComicReaderScreen extends StatefulWidget {
  final ComicSimple comic;
  final int initRank;
  final bool fullScreenOnInit;
  final Future<ComicPagesResult> Function() loadResult;
  final List<ComicSimple> chapters;
  final int chapterIndex;
  final ComicSimple? series;

  const ComicReaderScreen({
    Key? key,
    required this.comic,
    required this.loadResult,
    this.initRank = 0,
    this.fullScreenOnInit = false,
    this.chapters = const [],
    this.chapterIndex = 0,
    this.series,
  }) : super(key: key);

  @override
  State<StatefulWidget> createState() => _ComicReaderScreenState();
}

class _ComicReaderScreenState extends State<ComicReaderScreen>
    with WidgetsBindingObserver {
  late ReaderType _readerType;
  late ReaderDirection _readerDirection;
  late Future<ComicPagesResult> _resultFuture;

  bool get _hasNextChapter =>
      widget.chapterIndex >= 0 &&
      widget.chapterIndex + 1 < widget.chapters.length;

  void _openChapter(int index, bool fullScreen) {
    final chapter = widget.chapters[index];
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (BuildContext context) {
        return ComicReaderScreen(
          comic: chapter,
          chapters: widget.chapters,
          chapterIndex: index,
          series: widget.series,
          fullScreenOnInit: fullScreen,
          loadResult: () => methods.comicPages(chapter.id),
        );
      }),
    );
  }

  void _load() {
    setState(() {
      _readerType = currentReaderType;
      _readerDirection = currentReaderDirection;
      _resultFuture = widget.loadResult();
    });
  }

  @override
  void initState() {
    final series = widget.series;
    if (series != null) {
      methods.saveViewInfo(series);
      methods.saveChapterProgress(widget.comic.id, widget.initRank);
    } else {
      methods.updateViewLog(widget.comic.id, widget.initRank);
    }
    _OnlineReadReporter.open(widget.comic.id);
    WidgetsBinding.instance.addObserver(this);
    _load();
    super.initState();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _OnlineReadReporter.flush(widget.comic.id, _OnlineReadReporter.currentPage);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _OnlineReadReporter.flush(widget.comic.id, _OnlineReadReporter.currentPage);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _resultFuture,
      builder:
          (BuildContext context, AsyncSnapshot<ComicPagesResult> snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            appBar: AppBar(),
            body: ContentError(
              onRefresh: () async {
                setState(() {
                  _resultFuture = widget.loadResult();
                });
              },
              error: snapshot.error,
              stackTrace: snapshot.stackTrace,
            ),
          );
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return Scaffold(
            appBar: AppBar(),
            body: const ContentLoading(),
          );
        }
        final screen = Scaffold(
          backgroundColor: Colors.black,
          body: _ComicReader(
            comic: widget.comic,
            pagesResult: snapshot.requireData,
            startIndex: widget.initRank,
            reload: (int index, bool fullScreen) async {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (BuildContext context) {
                  return ComicReaderScreen(
                    loadResult: widget.loadResult,
                    comic: widget.comic,
                    chapters: widget.chapters,
                    chapterIndex: widget.chapterIndex,
                    series: widget.series,
                    initRank: index,
                    fullScreenOnInit: fullScreen,
                  );
                }),
              );
            },
            onNextChapter: _hasNextChapter
                ? (fullScreen) => _openChapter(widget.chapterIndex + 1, fullScreen)
                : null,
            recordChapterProgress: widget.series != null,
            readerType: _readerType,
            readerDirection: _readerDirection,
            fullScreenOnInit: widget.fullScreenOnInit,
          ),
        );
        return readerKeyboardHolder(screen);
      },
    );
  }
}

////////////////////////////////

// 仅支持安卓
// 监听后会拦截安卓手机音量键
// 仅最后一次监听生效
// event可能为DOWN/UP

var _volumeListenCount = 0;

void _onVolumeEvent(dynamic args) {
  _readerControllerEvent.broadcast(_ReaderControllerEventArgs("$args"));
}

EventChannel volumeButtonChannel = const EventChannel("volume_button");
StreamSubscription? volumeS;

void addVolumeListen() {
  _volumeListenCount++;
  if (_volumeListenCount == 1) {
    volumeS =
        volumeButtonChannel.receiveBroadcastStream().listen(_onVolumeEvent);
  }
}

void delVolumeListen() {
  _volumeListenCount--;
  if (_volumeListenCount == 0) {
    volumeS?.cancel();
  }
}

Widget readerKeyboardHolder(Widget widget) {
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    widget = RawKeyboardListener(
      focusNode: FocusNode(),
      child: widget,
      autofocus: true,
      onKey: (event) {
        if (event is RawKeyDownEvent) {
          if (event.isKeyPressed(LogicalKeyboardKey.arrowUp)) {
            _readerControllerEvent.broadcast(_ReaderControllerEventArgs("UP"));
          }
          if (event.isKeyPressed(LogicalKeyboardKey.arrowDown)) {
            _readerControllerEvent
                .broadcast(_ReaderControllerEventArgs("DOWN"));
          }
        }
      },
    );
  }
  return widget;
}

////////////////////////////////

bool noAnimation() => noReaderAnime;

Event<_ReaderControllerEventArgs> _readerControllerEvent =
    Event<_ReaderControllerEventArgs>();

class _ReaderControllerEventArgs extends EventArgs {
  final String key;

  _ReaderControllerEventArgs(this.key);
}

class _ComicReader extends StatefulWidget {
  final ComicSimple comic;
  final ComicPagesResult pagesResult;
  final FutureOr Function(int, bool) reload;
  final void Function(bool fullScreen)? onNextChapter;
  final bool recordChapterProgress;
  final int startIndex;
  final ReaderType readerType;
  final ReaderDirection readerDirection;
  final bool fullScreenOnInit;

  const _ComicReader({
    required this.comic,
    required this.pagesResult,
    required this.reload,
    required this.startIndex,
    required this.readerType,
    required this.readerDirection,
    required this.fullScreenOnInit,
    this.onNextChapter,
    this.recordChapterProgress = false,
    Key? key,
  }) : super(key: key);

  @override
  // ignore: no_logic_in_create_state
  State<StatefulWidget> createState() {
    switch (readerType) {
      case ReaderType.webtoon:
        return _ComicReaderWebToonState();
      case ReaderType.gallery:
        return _ComicReaderGalleryState();
      case ReaderType.webToonFreeZoom:
        return _ListViewReaderState();
      case ReaderType.twoPageGallery:
        return _ComicReaderTwoPageGalleryState();
    }
  }
}

abstract class _ComicReaderState extends State<_ComicReader> {
  Widget _buildViewer();

  _needJumpTo(int pageIndex, bool animation);

  void _needScrollForward() {
    if (_current < widget.pagesResult.pages.length - 1) {
      _needJumpTo(_current + 1, !noAnimation());
    }
  }

  void _needScrollBackward() {
    if (_current > 0) {
      _needJumpTo(_current - 1, !noAnimation());
    }
  }

  late final bool _listVolume = volumeController;
  late bool _fullScreen;
  late int _current;
  late int _slider;
  late final _reading = ReadingSession(
    [for (final page in widget.pagesResult.pages) page.url],
    current: widget.startIndex,
  );

  Future _onFullScreenChange(bool fullScreen) async {
    setState(() {
      SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual, overlays: fullScreen ? [] : SystemUiOverlay.values);
      _fullScreen = fullScreen;
    });
  }

  void _onCurrentChange(int index) {
    if (index != _current) {
      _reading.current = index;
      setState(() {
        _current = index;
        _slider = index;
        var _ = widget.recordChapterProgress
            ? methods.saveChapterProgress(widget.comic.id, index)
            : methods.updateViewLog(
                widget.comic.id,
                index,
              ); // 在后台线程入库
        _OnlineReadReporter.onPage(widget.comic.id, index);
      });
    }
  }

  @override
  void initState() {
    _fullScreen = widget.fullScreenOnInit;
    if (_fullScreen) {
      if (Platform.isAndroid || Platform.isIOS) {
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual, overlays: []);
      }
    }
    _current = widget.startIndex;
    _slider = widget.startIndex;
    _readerControllerEvent.subscribe(_onPageControl);
    if (_listVolume) {
      addVolumeListen();
    }
    readerSideInsetListenable.addListener(_onSideInsetChanged);
    readerImageGapListenable.addListener(_onSideInsetChanged);
    super.initState();
  }

  void _onSideInsetChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _OnlineReadReporter.flush(widget.comic.id, _current);
    _reading.close();
    readerSideInsetListenable.removeListener(_onSideInsetChanged);
    readerImageGapListenable.removeListener(_onSideInsetChanged);
    _readerControllerEvent.unsubscribe(_onPageControl);
    if (_listVolume) {
      delVolumeListen();
    }
    if (Platform.isAndroid || Platform.isIOS) {
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      );
    }
    super.dispose();
  }

  void _onPageControl(_ReaderControllerEventArgs? args) {
    if (args != null) {
      var event = args.key;
      final isWebToonReader =
          currentReaderType == ReaderType.webtoon ||
              currentReaderType == ReaderType.webToonFreeZoom;
      final step = currentReaderType == ReaderType.twoPageGallery ? 2 : 1;
      switch (event) {
        case "UP":
          if (isWebToonReader &&
              currentWebToonScrollMode == WebToonScrollMode.screen) {
            _needScrollBackward();
            break;
          }
          if (_current > 0) {
            var target = _current - step;
            if (target < 0) target = 0;
            _needJumpTo(target, !noAnimation());
          }
          break;
        case "DOWN":
          if (isWebToonReader &&
              currentWebToonScrollMode == WebToonScrollMode.screen) {
            _needScrollForward();
            break;
          }
          if (_current < widget.pagesResult.pages.length - 1) {
            var target = _current + step;
            final max = widget.pagesResult.pages.length - 1;
            if (target > max) target = max;
            _needJumpTo(target, !noAnimation());
          }
          break;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    noteUpscaleView(context);
    return ReadingScope(
      session: _reading,
      child: Stack(
        children: [
          _buildControllerBody(),
          IgnorePointer(child: _buildFullScreenPageFloating()),
        ],
      ),
    );
  }

  Widget _buildControllerBody() {
    switch (currentReaderControllerType) {
      // 按钮
      case ReaderControllerType.controller:
        return Stack(
          children: [
            _buildViewer(),
            _buildBar(_buildFullScreenControllerStackItem()),
          ],
        );
      case ReaderControllerType.touchOnce:
        return Stack(
          children: [
            _buildTouchOnceControllerAction(_buildViewer()),
            _buildBar(Container()),
          ],
        );
      case ReaderControllerType.touchDouble:
        return Stack(
          children: [
            _buildTouchDoubleControllerAction(_buildViewer()),
            _buildBar(Container()),
          ],
        );
      case ReaderControllerType.touchDoubleOnceNext:
        return Stack(
          children: [
            _buildTouchDoubleOnceNextControllerAction(_buildViewer()),
            _buildBar(Container()),
          ],
        );
      case ReaderControllerType.threeArea:
        return Stack(
          children: [
             _buildViewer(),
            _buildBar(_buildThreeAreaControllerAction()),
          ],
        );
    }
  }

  Widget _buildFullScreenPageFloating() {
    if (!_fullScreen || !fullScreenShowPageNumber) {
      return Container();
    }

    Alignment alignment;
    EdgeInsets margin;
    switch (fullScreenPageNumberPosition) {
      case FullScreenPageNumberPosition.topLeft:
        alignment = Alignment.topLeft;
        margin = const EdgeInsets.only(top: 14, left: 10);
        break;
      case FullScreenPageNumberPosition.bottomLeft:
        alignment = Alignment.bottomLeft;
        margin = const EdgeInsets.only(bottom: 14, left: 10);
        break;
      case FullScreenPageNumberPosition.topRight:
        alignment = Alignment.topRight;
        margin = const EdgeInsets.only(top: 14, right: 10);
        break;
      case FullScreenPageNumberPosition.bottomRight:
        alignment = Alignment.bottomRight;
        margin = const EdgeInsets.only(bottom: 14, right: 10);
        break;
    }

    return SafeArea(
      child: Align(
        alignment: alignment,
        child: Container(
          margin: margin,
          padding: const EdgeInsets.only(left: 6, right: 6, top: 2, bottom: 2),
          decoration: BoxDecoration(
            color: const Color(0x66000000),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            "${_current + 1} / ${widget.pagesResult.pages.length}",
            style: const TextStyle(
              color: Colors.white,
              fontSize: 10,
              height: 1.1,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFullScreenControllerStackItem() {
    if (currentReaderSliderPosition == ReaderSliderPosition.bottom &&
        !_fullScreen) {
      return Container();
    }
    if (currentReaderSliderPosition == ReaderSliderPosition.right) {
      return SafeArea(child: Align(
        alignment: Alignment.bottomRight,
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding:
            const EdgeInsets.only(left: 10, right: 10, top: 4, bottom: 4),
            margin: const EdgeInsets.only(bottom: 10),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(10),
                bottomLeft: Radius.circular(10),
              ),
              color: Color(0x88000000),
            ),
            child: GestureDetector(
              onTap: () {
                _onFullScreenChange(!_fullScreen);
              },
              child: Icon(
                _fullScreen ? Icons.fullscreen_exit : Icons.fullscreen_outlined,
                size: 30,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ));
    }
    return SafeArea(child: Align(
      alignment: Alignment.bottomLeft,
      child: Material(
        color: Colors.transparent,
        child: Container(
          padding:
          const EdgeInsets.only(left: 10, right: 10, top: 4, bottom: 4),
          margin: const EdgeInsets.only(bottom: 10),
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.only(
              topRight: Radius.circular(10),
              bottomRight: Radius.circular(10),
            ),
            color: Color(0x88000000),
          ),
          child: GestureDetector(
            onTap: () {
              _onFullScreenChange(!_fullScreen);
            },
            child: Icon(
              _fullScreen ? Icons.fullscreen_exit : Icons.fullscreen_outlined,
              size: 30,
              color: Colors.white,
            ),
          ),
        ),
      ),
    ));
  }

  Widget _buildTouchOnceControllerAction(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        _onFullScreenChange(!_fullScreen);
      },
      child: child,
    );
  }

  Widget _buildTouchDoubleControllerAction(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: () {
        _onFullScreenChange(!_fullScreen);
      },
      child: child,
    );
  }

  Widget _buildTouchDoubleOnceNextControllerAction(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () {
        _readerControllerEvent.broadcast(_ReaderControllerEventArgs("DOWN"));
      },
      onDoubleTap: () {
        _onFullScreenChange(!_fullScreen);
      },
      child: child,
    );
  }

  Widget _buildThreeAreaControllerAction() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        var up = Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              _readerControllerEvent
                  .broadcast(_ReaderControllerEventArgs("UP"));
            },
            child: Container(),
          ),
        );
        var down = Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () {
              _readerControllerEvent
                  .broadcast(_ReaderControllerEventArgs("DOWN"));
            },
            child: Container(),
          ),
        );
        var fullScreen = Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => _onFullScreenChange(!_fullScreen),
            child: Container(),
          ),
        );
        late Widget child;
        switch (currentReaderDirection) {
          case ReaderDirection.topToBottom:
            child = Column(children: [
              up,
              fullScreen,
              down,
            ]);
            break;
          case ReaderDirection.leftToRight:
            child = Row(children: [
              up,
              fullScreen,
              down,
            ]);
            break;
          case ReaderDirection.rightToLeft:
            child = Row(children: [
              down,
              fullScreen,
              up,
            ]);
            break;
        }
        return SizedBox(
          width: constraints.maxWidth,
          height: constraints.maxHeight,
          child: child,
        );
      },
    );
  }

  Widget _buildBar(Widget child) {
    switch (currentReaderSliderPosition) {
      case ReaderSliderPosition.bottom:
        return Column(
          children: [
            _buildAppBar(),
            Expanded(child: child),
            _fullScreen
                ? Container()
                : Container(
                    height: 45,
                    color: const Color(0x88000000),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(width: 15),
                        IconButton(
                          icon: const Icon(Icons.fullscreen),
                          color: Colors.white,
                          onPressed: () {
                            _onFullScreenChange(!_fullScreen);
                          },
                        ),
                        Container(width: 10),
                        Expanded(
                          child: widget.readerType != ReaderType.webToonFreeZoom
                              ? _buildSliderBottom()
                              : Container(),
                        ),
                        Container(width: 10),
                        IconButton(
                          icon: const Icon(Icons.skip_next_outlined),
                          color: Colors.white,
                          onPressed: _onNextOrClose,
                        ),
                        Container(width: 15),
                      ],
                    ),
                  ),
            _fullScreen
                ? Container()
                : Container(
              color: const Color(0x88000000),
              child: SafeArea(
                top: false,
                child: Container(),
              ),
            ),
          ],
        );
      case ReaderSliderPosition.right:
        return Column(
          children: [
            _buildAppBar(),
            Expanded(
              child: Stack(
                children: [
                  child,
                  _buildSliderRight(),
                ],
              ),
            ),
          ],
        );
      case ReaderSliderPosition.left:
        return Column(
          children: [
            _buildAppBar(),
            Expanded(
              child: Stack(
                children: [
                  child,
                  _buildSliderLeft(),
                ],
              ),
            ),
          ],
        );
    }
  }

  Widget _buildAppBar() => _fullScreen
      ? Container()
      : AppBar(
          title: CcText(widget.comic.title),
          actions: [
            IconButton(
              onPressed: _onMoreSetting,
              icon: const Icon(Icons.more_horiz),
            ),
          ],
        );

  Widget _buildSliderBottom() {
    return Column(
      children: [
        Expanded(child: Container()),
        SizedBox(
          height: 25,
          child: _buildSliderWidget(Axis.horizontal),
        ),
        Expanded(child: Container()),
      ],
    );
  }

  Widget _buildSliderLeft() => _fullScreen
      ? Container()
      : Align(
          alignment: Alignment.centerLeft,
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 35,
              height: 300,
              decoration: const BoxDecoration(
                color: Color(0x66000000),
                borderRadius: BorderRadius.only(
                  topRight: Radius.circular(10),
                  bottomRight: Radius.circular(10),
                ),
              ),
              padding:
                  const EdgeInsets.only(top: 10, bottom: 10, left: 6, right: 5),
              child: Center(
                child: _buildSliderWidget(Axis.vertical),
              ),
            ),
          ),
        );

  Widget _buildSliderRight() => _fullScreen
      ? Container()
      : Align(
          alignment: Alignment.centerRight,
          child: Material(
            color: Colors.transparent,
            child: Container(
              width: 35,
              height: 300,
              decoration: const BoxDecoration(
                color: Color(0x66000000),
                borderRadius: BorderRadius.only(
                  topLeft: Radius.circular(10),
                  bottomLeft: Radius.circular(10),
                ),
              ),
              padding:
                  const EdgeInsets.only(top: 10, bottom: 10, left: 5, right: 6),
              child: Center(
                child: _buildSliderWidget(Axis.vertical),
              ),
            ),
          ),
        );

  Widget _buildSliderWidget(Axis axis) {
    return FlutterSlider(
      axis: axis,
      values: [_slider.toDouble()],
      min: 0,
      max: (widget.pagesResult.pages.length - 1).toDouble(),
      onDragging: (handlerIndex, lowerValue, upperValue) {
        _slider = (lowerValue.toInt());
      },
      onDragCompleted: (handlerIndex, lowerValue, upperValue) {
        _slider = (lowerValue.toInt());
        if (_slider != _current) {
          _needJumpTo(_slider, false);
        }
      },
      trackBar: FlutterSliderTrackBar(
        inactiveTrackBar: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: Colors.grey.shade300,
        ),
        activeTrackBar: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          color: Theme.of(context).colorScheme.secondary,
        ),
      ),
      step: const FlutterSliderStep(
        step: 1,
        isPercentRange: false,
      ),
      tooltip: FlutterSliderTooltip(custom: (value) {
        double a = value + 1;
        return Container(
          padding: const EdgeInsets.all(8),
          decoration: ShapeDecoration(
            color: Colors.black.withAlpha(0xCC),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadiusDirectional.circular(3)),
          ),
          child: Text(
            '${a.toInt()}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
            ),
          ),
        );
      }),
    );
  }

  //
  _onMoreSetting() async {
    final openedDirection = currentReaderDirection;
    final openedType = currentReaderType;
    final openedProcess = imageProcessEpoch;
    await mbs.showMaterialModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xAA000000),
      builder: (context) {
        return SizedBox(
          height: MediaQuery.of(context).size.height * .45,
          child: _SettingPanel(),
        );
      },
    );
    if (!mounted) return;
    if (openedDirection != currentReaderDirection ||
        openedType != currentReaderType ||
        openedProcess != imageProcessEpoch) {
      widget.reload(_current, _fullScreen);
      return;
    }
    setState(() {});
  }

  void _onCloseAction() {
    Navigator.of(context).pop();
  }

  void _onNextOrClose() {
    final next = widget.onNextChapter;
    if (next != null) {
      next(_fullScreen);
    } else {
      _onCloseAction();
    }
  }

  String get _nextEpText => widget.onNextChapter != null ? '下一章' : '结束阅读';

  //
  double _appBarHeight() {
    return Scaffold.of(context).appBarMaxHeight ?? 0;
  }

  double _bottomBarHeight() {
    return 45;
  }

  /// WebToon 列表间距：竖向保留原有首尾留白，横向铺满整个容器。
  EdgeInsets _webToonPadding(bool vertical) => vertical
      ? EdgeInsets.only(top: _appBarHeight(), bottom: 130)
      : EdgeInsets.zero;

  /// 横向 WebToon 的图片高度，只扣除用户设置的两侧留白。
  double _webToonHorizontalHeight(BoxConstraints constraints) =>
      readerSideFrame(
        verticalReader: false,
        viewport: Size(constraints.maxWidth, constraints.maxHeight),
      ).fit(constraints.maxHeight);

  bool _fullscreenController() {
    switch (currentReaderControllerType) {
      case ReaderControllerType.touchOnce:
        return false;
      case ReaderControllerType.controller:
        return false;
      case ReaderControllerType.touchDouble:
        return false;
      case ReaderControllerType.touchDoubleOnceNext:
        return false;
      case ReaderControllerType.threeArea:
        return true;
    }
  }

  double _wheelViewport() {
    final size = MediaQuery.sizeOf(context);
    if (widget.readerDirection == ReaderDirection.topToBottom) {
      return size.height;
    }
    return size.width;
  }

  ReaderWheel _newListWheel({
    required zoomable.ItemScrollController itemScrollController,
    required zoomable.ScrollOffsetController scrollOffsetController,
    required int lastIndex,
  }) {
    return ReaderWheel(
      turnPage: (direction) {
        if (!itemScrollController.isAttached) return Future.value();
        final index = (_current + direction).clamp(0, lastIndex);
        if (index == _current) return Future.value();
        if (readerWheelNoAnimation()) {
          itemScrollController.jumpTo(index: index);
          return Future.value();
        }
        return itemScrollController.scrollTo(
          index: index,
          duration: const Duration(milliseconds: 400),
        );
      },
      readOffset: () => scrollOffsetController.pixels,
      jumpOffset: scrollOffsetController.jumpTo,
      viewport: _wheelViewport,
      limits: () {
        if (!scrollOffsetController.hasClients) return null;
        final min = scrollOffsetController.minScrollExtent;
        if (min == null) return null;
        return ReaderWheelRange(min, scrollOffsetController.maxScrollExtent);
      },
      pageMode: () => readerWheelMode == ReaderWheelMode.page,
      eventsPerPage: () => readerWheelEventsPerPage,
      stepFraction: () => readerWheelStepFraction,
      noAnimation: readerWheelNoAnimation,
    );
  }

  ReaderWheel _newPageWheel(Future<void> Function(int direction) turnPage) {
    return ReaderWheel(
      turnPage: turnPage,
      readOffset: () => null,
      jumpOffset: (_) {},
      viewport: () => 0,
      limits: () => null,
      pageMode: () => true,
      eventsPerPage: () => readerWheelEventsPerPage,
      stepFraction: () => readerWheelStepFraction,
      noAnimation: readerWheelNoAnimation,
    );
  }
}

class _SettingPanel extends StatefulWidget {
  @override
  State<StatefulWidget> createState() => _SettingPanelState();
}

class _SettingPanelState extends State<_SettingPanel> {
  @override
  Widget build(BuildContext context) {
    final webtoonLike = currentReaderType == ReaderType.webtoon ||
        currentReaderType == ReaderType.webToonFreeZoom;
    final insetMax =
        readerSideInsetMode == ReaderSideInsetMode.percent ? 30.0 : 160.0;
    final insetDivisions =
        readerSideInsetMode == ReaderSideInsetMode.percent ? 30 : 160;
    return ListView(
      padding: const EdgeInsets.all(15),
      children: [
        _chooseTile(
          icon: Icons.crop_sharp,
          title: "阅读方向",
          value: readerDirectionName(currentReaderDirection, context),
          onTap: () async {
            await chooseReaderDirection(context);
            setState(() {});
          },
        ),
        _chooseTile(
          icon: Icons.view_day_outlined,
          title: "阅读模式",
          value: readerTypeName(currentReaderType, context),
          onTap: () async {
            await chooseReaderType(context);
            setState(() {});
          },
        ),
        _chooseTile(
          icon: Icons.control_camera_outlined,
          title: "控制器",
          value: currentReaderControllerTypeName(),
          onTap: () async {
            await chooseReaderControllerType(context);
            setState(() {});
          },
        ),
        ...imageUpscaleTiles(context, setState, reader: true),
        _chooseTile(
          icon: Icons.straighten_sharp,
          title: "进度条位置",
          value: currentReaderSliderPositionName,
          onTap: () async {
            await chooseReaderSliderPosition(context);
            setState(() {});
          },
        ),
        _switchTile(
          icon: Icons.access_time_filled_outlined,
          title: "阅读器无翻页动画",
          value: noReaderAnime,
          onChanged: (v) async {
            await setNoReaderAnime(v);
            setState(() {});
          },
        ),
        if (currentReaderType == ReaderType.twoPageGallery) ...[
          _chooseTile(
            icon: Icons.chrome_reader_mode,
            title: "双页方向",
            value: twoPageDirectionName(currentTwoPageDirection),
            onTap: () async {
              await chooseTwoPageDirection(context);
              setState(() {});
            },
          ),
          _chooseTile(
            icon: Icons.view_column_outlined,
            title: "双页排列",
            value: readerTwoPageDirectionName(currentReaderTwoPageDirection),
            onTap: () async {
              await chooseReaderTwoPageDirection(context);
              setState(() {});
            },
          ),
        ],
        if (webtoonLike) ...[
          const Divider(color: Colors.white24),
          _chooseTile(
            icon: Icons.swap_vert,
            title: "WebToon 滚动方式",
            value: webToonScrollModeName(currentWebToonScrollMode),
            onTap: () async {
              await chooseWebToonScrollMode(context);
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.straighten,
            title: "按距离翻页长度",
            valueLabel: "$currentReaderScrollByScreenPercentage%屏幕",
            min: 5,
            max: 110,
            divisions: 105,
            value: currentReaderScrollByScreenPercentage.toDouble(),
            onChanged: (value) async {
              await setReaderScrollByScreenPercentage(value.toInt());
              setState(() {});
            },
          ),
          _chooseTile(
            icon: Icons.mouse,
            title: "滚轮翻页方式",
            value: readerWheelModeName(),
            onTap: () async {
              await chooseReaderWheelMode(context);
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.unfold_more,
            title: "滚轮翻一页所需次数",
            valueLabel: "$readerWheelEventsPerPage",
            min: 1,
            max: 4,
            divisions: 3,
            value: readerWheelEventsPerPage.toDouble(),
            onChanged: (value) async {
              await setReaderWheelEventsPerPage(value.round());
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.swap_vert,
            title: "滚轮每次滚动距离",
            valueLabel: "$readerWheelStepPercent%",
            min: 10,
            max: 100,
            divisions: 90,
            value: readerWheelStepPercent.toDouble(),
            onChanged: (value) async {
              await setReaderWheelStepPercent(value.round());
              setState(() {});
            },
          ),
          _switchTile(
            icon: Icons.animation,
            title: "取消滚轮翻页动画",
            value: readerWheelNoAnimation(),
            onChanged: (value) async {
              await setReaderWheelNoAnimation(value);
              setState(() {});
            },
          ),
          const Divider(color: Colors.white24),
          _chooseTile(
            icon: Icons.space_bar,
            title: "两侧留白方式",
            value: readerSideInsetModeName(),
            onTap: () async {
              await chooseReaderSideInsetMode(context);
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.stay_current_portrait,
            title: "竖屏留白",
            valueLabel: readerSideInsetValueLabel(readerSideInsetPortrait),
            min: 0,
            max: insetMax,
            divisions: insetDivisions,
            value: readerSideInsetPortrait.clamp(0, insetMax).toDouble(),
            onChanged: (value) async {
              await setReaderSideInsetPortrait(value.roundToDouble());
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.stay_current_landscape,
            title: "横屏留白",
            valueLabel: readerSideInsetValueLabel(readerSideInsetLandscape),
            min: 0,
            max: insetMax,
            divisions: insetDivisions,
            value: readerSideInsetLandscape.clamp(0, insetMax).toDouble(),
            onChanged: (value) async {
              await setReaderSideInsetLandscape(value.roundToDouble());
              setState(() {});
            },
          ),
          _chooseTile(
            icon: Icons.format_line_spacing,
            title: "图片间距方式",
            value: readerImageGapModeName(),
            onTap: () async {
              await chooseReaderImageGapMode(context);
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.expand,
            title: "图片间距",
            valueLabel: readerImageGapValueLabel(readerImageGap),
            min: 0,
            max: readerImageGapMax,
            divisions: readerImageGapMax.toInt(),
            value: readerImageGap.clamp(0, readerImageGapMax).toDouble(),
            onChanged: (value) async {
              await setReaderImageGap(value.roundToDouble());
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.zoom_out_map,
            title: "缩小倍数",
            valueLabel: "${readerZoomMinScale.toStringAsFixed(1)}x",
            min: 0.1,
            max: 1.0,
            divisions: 9,
            value: readerZoomMinScale.clamp(0.1, 1.0).toDouble(),
            onChanged: (value) async {
              final newValue = (value * 10).roundToDouble() / 10;
              await setReaderZoomMinScale(newValue);
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.zoom_in,
            title: "放大倍数",
            valueLabel: "${readerZoomMaxScale.toStringAsFixed(1)}x",
            min: 1.0,
            max: 30.0,
            divisions: 29,
            value: readerZoomMaxScale.clamp(1.0, 30.0).toDouble(),
            onChanged: (value) async {
              await setReaderZoomMaxScale(value.roundToDouble());
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.touch_app,
            title: "双击缩放倍数",
            valueLabel: "${readerZoomDoubleTapScale.toStringAsFixed(1)}x",
            min: 1.5,
            max: 5.0,
            divisions: 7,
            value: readerZoomDoubleTapScale.clamp(1.5, 5.0).toDouble(),
            onChanged: (value) async {
              final newValue = (value * 2).roundToDouble() / 2;
              await setReaderZoomDoubleTapScale(newValue);
              setState(() {});
            },
          ),
          _switchTile(
            icon: Icons.border_inner,
            title: "锁定拖动边界",
            value: dragRegionLock,
            onChanged: (target) async {
              await setDragRegionLock(target);
              setState(() {});
            },
          ),
          _sliderTile(
            icon: Icons.speed,
            title: "手势速度倍率",
            valueLabel: "${currentGestureSpeed.toStringAsFixed(1)}x",
            min: 0.1,
            max: 5.0,
            divisions: 49,
            value: currentGestureSpeed.clamp(0.1, 5.0).toDouble(),
            onChanged: (value) async {
              final newValue = (value * 10).roundToDouble() / 10;
              await setGestureSpeed(newValue);
              setState(() {});
            },
          ),
        ],
      ],
    );
  }

  Widget _chooseTile({
    required IconData icon,
    required String title,
    required String value,
    required FutureOr<void> Function() onTap,
  }) {
    return ListTile(
      leading: Icon(icon, color: Colors.white),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 100),
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70),
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right, color: Colors.white70),
        ],
      ),
      onTap: () async => await onTap(),
    );
  }

  Widget _switchTile({
    required IconData icon,
    required String title,
    required bool value,
    required FutureOr<void> Function(bool) onChanged,
  }) {
    return ListTile(
      leading: Icon(icon, color: Colors.white),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      trailing: Switch(
        value: value,
        onChanged: (v) async => await onChanged(v),
        activeThumbColor: Theme.of(context).colorScheme.secondary,
      ),
    );
  }

  Widget _sliderTile({
    required IconData icon,
    required String title,
    required String valueLabel,
    required double min,
    required double max,
    required int divisions,
    required double value,
    required FutureOr<void> Function(double) onChanged,
  }) {
    return ListTile(
      leading: Icon(icon, color: Colors.white),
      title: Text(title, style: const TextStyle(color: Colors.white)),
      subtitle: Row(
        children: [
          Expanded(
            child: Slider(
              min: min,
              max: max,
              divisions: divisions,
              value: value,
              onChanged: (v) async => await onChanged(v),
            ),
          ),
          SizedBox(
            width: 72,
            child: Text(
              valueLabel,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _ComicReaderWebToonState extends _ComicReaderState {
  var _controllerTime = DateTime.now().millisecondsSinceEpoch + 400;
  late final List<Size?> _trueSizes = [];
  late final zoomable.ItemScrollController _itemScrollController;
  late final zoomable.ItemPositionsListener _itemPositionsListener;
  late final zoomable.ScrollOffsetController _scrollOffsetController;
  late final zoomable.ScrollOffsetListener _scrollOffsetListener;
  StreamSubscription<double>? _scrollOffsetSubscription;
  late final ReaderWheel _wheel;

  @override
  void initState() {
    for (var e in widget.pagesResult.pages) {
      _trueSizes.add(null);
    }
    _itemScrollController = zoomable.ItemScrollController();
    _itemPositionsListener = zoomable.ItemPositionsListener.create();
    _itemPositionsListener.itemPositions.addListener(_onListCurrentChange);
    _scrollOffsetController = zoomable.ScrollOffsetController();
    _scrollOffsetListener = zoomable.ScrollOffsetListener.create();
    _scrollOffsetSubscription = _scrollOffsetListener.changes.listen((_) {});
    _wheel = _newListWheel(
      itemScrollController: _itemScrollController,
      scrollOffsetController: _scrollOffsetController,
      lastIndex: widget.pagesResult.pages.length - 1,
    );
    super.initState();
  }

  @override
  void dispose() {
    _wheel.dispose();
    _itemPositionsListener.itemPositions.removeListener(_onListCurrentChange);
    _scrollOffsetSubscription?.cancel();
    super.dispose();
  }

  void _onListCurrentChange() {
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty) {
      return;
    }
    var to = positions.first.index;
    // 包含一个下一章, 假设5张图片 0,1,2,3,4 length=5, 下一章=5
    if (to >= 0 && to < widget.pagesResult.pages.length) {
      super._onCurrentChange(to);
    }
  }

  double _screenStepSize() {
    if (widget.readerDirection == ReaderDirection.topToBottom) {
      return MediaQuery.of(context).size.height * readerScrollByScreenPercentage;
    }
    return MediaQuery.of(context).size.width * readerScrollByScreenPercentage;
  }

  @override
  void _needJumpTo(int index, bool animation) {
    if (noAnimation() || animation == false) {
      _itemScrollController.jumpTo(
        index: index,
      );
    } else {
      if (DateTime.now().millisecondsSinceEpoch < _controllerTime) {
        return;
      }
      _controllerTime = DateTime.now().millisecondsSinceEpoch + 400;
      _itemScrollController.scrollTo(
        index: index, // 减1 当前position 再减少1 前一个
        duration: const Duration(milliseconds: 400),
      );
    }
  }

  @override
  void _needScrollForward() {
    _scrollOffsetController.animateScroll(
      offset: _screenStepSize(),
      duration: noAnimation() ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  void _needScrollBackward() {
    _scrollOffsetController.animateScroll(
      offset: -_screenStepSize(),
      duration: noAnimation() ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget _buildViewer() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.black,
      ),
      child: _buildList(),
    );
  }

  Widget _buildList() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // reload _images size
        List<Widget> _images = [];
        for (var index = 0; index < widget.pagesResult.pages.length; index++) {
          late Size renderSize;
          if (_trueSizes[index] != null) {
            if (widget.readerDirection == ReaderDirection.topToBottom) {
              final contentWidth = readerSideFrame(
                verticalReader: true,
                viewport: Size(constraints.maxWidth, constraints.maxHeight),
              ).fit(constraints.maxWidth);
              renderSize = Size(
                contentWidth,
                contentWidth *
                    _trueSizes[index]!.height /
                    _trueSizes[index]!.width,
              );
            } else {
              final maxHeight = _webToonHorizontalHeight(constraints);
              renderSize = Size(
                maxHeight *
                    _trueSizes[index]!.width /
                    _trueSizes[index]!.height,
                maxHeight,
              );
            }
          } else {
            if (widget.readerDirection == ReaderDirection.topToBottom) {
              final contentWidth = readerSideFrame(
                verticalReader: true,
                viewport: Size(constraints.maxWidth, constraints.maxHeight),
              ).fit(constraints.maxWidth);
              renderSize = Size(contentWidth, contentWidth / 2);
            } else {
              // ReaderDirection.LEFT_TO_RIGHT
              // ReaderDirection.RIGHT_TO_LEFT
              renderSize = Size(
                constraints.maxWidth / 2,
                _webToonHorizontalHeight(constraints),
              );
            }
          }
          var currentIndex = index;
          onTrueSize(Size size) {
            if (_trueSizes[currentIndex] == size) return;
            setState(() {
              _trueSizes[currentIndex] = size;
            });
          }

          final pageUrl = widget.pagesResult.pages[index].url;
          _images.add(
            ComicImage(
              key: ValueKey(pageUrl),
              url: pageUrl,
              width: renderSize.width,
              height: renderSize.height,
              onTrueSize: onTrueSize,
              process: true,
            ),
          );
        }
        return zoomable.ZoomablePositionedList.separated(
          enableZoom: false,
          onPointerScroll: _wheel.onScroll,
          gestureSpeed: currentGestureSpeed,
          dragRegionLock: dragRegionLock,
          scrollOffsetController: _scrollOffsetController,
          scrollOffsetListener: _scrollOffsetListener,
          initialScrollIndex: widget.startIndex,
          scrollDirection: widget.readerDirection == ReaderDirection.topToBottom
              ? Axis.vertical
              : Axis.horizontal,
          reverse: widget.readerDirection == ReaderDirection.rightToLeft,
          padding: _webToonPadding(
              widget.readerDirection == ReaderDirection.topToBottom),
          separatorBuilder: (context, index) => readerImageGapSeparator(
            index: index,
            imageCount: _images.length,
            gap: readerImageGapOf(constraints, verticalReader: widget.readerDirection == ReaderDirection.topToBottom),
            verticalReader: widget.readerDirection == ReaderDirection.topToBottom,
          ),
          itemScrollController: _itemScrollController,
          itemPositionsListener: _itemPositionsListener,
          itemCount: widget.pagesResult.pages.length + 1,
          itemBuilder: (BuildContext context, int index) {
            if (widget.pagesResult.pages.length == index) {
              return _buildNextEp();
            }
            return readerSideFrame(
              verticalReader:
                  widget.readerDirection == ReaderDirection.topToBottom,
              viewport: Size(constraints.maxWidth, constraints.maxHeight),
            ).place(_images[index]);
          },
        );
      },
    );
  }

  Widget _buildNextEp() {
    if (super._fullscreenController()) {
      return Container();
    }
    return Container(
      color: Colors.transparent,
      padding: const EdgeInsets.all(20),
      child: MaterialButton(
        onPressed: super._onNextOrClose,
        textColor: Colors.white,
        child: Container(
          padding: const EdgeInsets.only(top: 40, bottom: 40),
          child: Text(super._nextEpText),
        ),
      ),
    );
  }
}

class _ComicReaderGalleryState extends _ComicReaderState {
  late PageController _pageController;
  late PhotoViewGallery _gallery;
  late final ReaderWheel _wheel;
  PhotoViewScaleState _wheelScale = PhotoViewScaleState.initial;

  bool get _wheelPageEnabled =>
      _wheelScale == PhotoViewScaleState.initial ||
      _wheelScale == PhotoViewScaleState.zoomedOut;

  bool get _disableGalleryGestures =>
      currentReaderControllerType == ReaderControllerType.touchDouble ||
      currentReaderControllerType == ReaderControllerType.touchDoubleOnceNext;

  @override
  void initState() {
    _pageController = PageController(initialPage: widget.startIndex);
    _wheel = _newPageWheel(_wheelTurn);
    super.initState();
  }

  int? _galleryStamp;

  Widget _syncedGallery() {
    final stamp = Object.hash(
      readerSideInsetListenable.value,
      currentReaderControllerType,
    );
    if (_galleryStamp != stamp) {
      _galleryStamp = stamp;
      _gallery = _createGallery();
    }
    return _gallery;
  }

  PhotoViewGallery _createGallery() {
    return PhotoViewGallery.builder(
      scrollDirection: widget.readerDirection == ReaderDirection.topToBottom
          ? Axis.vertical
          : Axis.horizontal,
      reverse: widget.readerDirection == ReaderDirection.rightToLeft,
      backgroundDecoration: const BoxDecoration(color: Colors.black),
      loadingBuilder: (context, event) => LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          return buildLoading(constraints.maxWidth, constraints.maxHeight);
        },
      ),
      pageController: _pageController,
      onPageChanged: _onGalleryPageChange,
      scaleStateChangedCallback: (state) => _wheelScale = state,
      itemCount: widget.pagesResult.pages.length,
      allowImplicitScrolling: true,
      builder: (BuildContext context, int index) {
        final vertical =
            widget.readerDirection == ReaderDirection.topToBottom;
        return PhotoViewGalleryPageOptions.customChild(
          disableGestures: _disableGalleryGestures,
          child: readerMouseWheel(
            enabled: () => _wheelPageEnabled,
            onScroll: _wheel.onScroll,
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                return Padding(
                  padding: readerSidePaddingOf(
                    context,
                    constraints,
                    verticalReader: vertical,
                  ),
                  child: ReaderPageImage(url: widget.pagesResult.pages[index].url),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Future<void> _wheelTurn(int direction) {
    if (!_pageController.hasClients) return Future.value();
    final current = _pageController.page?.round() ?? _current;
    final last = widget.pagesResult.pages.length - 1;
    if (last < 0) return Future.value();
    final index = (current + direction).clamp(0, last);
    if (index == current) return Future.value();
    if (readerWheelNoAnimation()) {
      _pageController.jumpToPage(index);
      return Future.value();
    }
    return _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 400),
      curve: Curves.ease,
    );
  }

  @override
  void dispose() {
    _wheel.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget _buildViewer() {
    return Column(
      children: [
        Container(height: _fullScreen ? 0 : super._appBarHeight()),
        Expanded(
          child: Stack(
            children: [
              _syncedGallery(),
              _buildNextEpController(),
            ],
          ),
        ),
        Container(height: _fullScreen ? 0 : super._bottomBarHeight()),
      ],
    );
  }

  @override
  _needJumpTo(int pageIndex, bool animation) {
    if (!noAnimation() && animation) {
      _pageController.animateToPage(
        pageIndex,
        duration: const Duration(milliseconds: 400),
        curve: Curves.ease,
      );
    } else {
      _pageController.jumpToPage(pageIndex);
    }
  }

  void _onGalleryPageChange(int to) {
    super._onCurrentChange(to);
  }

  Widget _buildNextEpController() {
    if (super._fullscreenController()) {
      return Container();
    }
    if (_current < widget.pagesResult.pages.length - 1) return Container();
    return Align(
      alignment: Alignment.bottomRight,
      child: Material(
        color: Colors.transparent,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding:
              const EdgeInsets.only(left: 10, right: 10, top: 4, bottom: 4),
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(10),
              bottomLeft: Radius.circular(10),
            ),
            color: Color(0x88000000),
          ),
          child: GestureDetector(
            onTap: super._onNextOrClose,
            child: Text(
              super._nextEpText,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}

class _ListViewReaderState extends _ComicReaderState
    with SingleTickerProviderStateMixin {
  final List<Size?> _trueSizes = [];
  var _controllerTime = DateTime.now().millisecondsSinceEpoch + 400;
  late final zoomable.ItemScrollController _itemScrollController;
  late final zoomable.ItemPositionsListener _itemPositionsListener;
  late final zoomable.ScrollOffsetController _scrollOffsetController;
  late final zoomable.ScrollOffsetListener _scrollOffsetListener;
  StreamSubscription<double>? _scrollOffsetSubscription;
  late final ReaderWheel _wheel;

  @override
  void initState() {
    for (var e in widget.pagesResult.pages) {
      _trueSizes.add(null);
    }
    _itemScrollController = zoomable.ItemScrollController();
    _itemPositionsListener = zoomable.ItemPositionsListener.create();
    _itemPositionsListener.itemPositions.addListener(_onListCurrentChange);
    _scrollOffsetController = zoomable.ScrollOffsetController();
    _scrollOffsetListener = zoomable.ScrollOffsetListener.create();
    _scrollOffsetSubscription = _scrollOffsetListener.changes.listen((_) {});
    _wheel = _newListWheel(
      itemScrollController: _itemScrollController,
      scrollOffsetController: _scrollOffsetController,
      lastIndex: widget.pagesResult.pages.length - 1,
    );
    super.initState();
  }

  @override
  void dispose() {
    _wheel.dispose();
    _itemPositionsListener.itemPositions.removeListener(_onListCurrentChange);
    _scrollOffsetSubscription?.cancel();
    super.dispose();
  }

  @override
  void _needJumpTo(int index, bool animation) {
    if (noAnimation() || animation == false) {
      _itemScrollController.jumpTo(index: index);
    } else {
      if (DateTime.now().millisecondsSinceEpoch < _controllerTime) {
        return;
      }
      _controllerTime = DateTime.now().millisecondsSinceEpoch + 400;
      _itemScrollController.scrollTo(
        index: index,
        duration: const Duration(milliseconds: 400),
      );
    }
  }

  double _screenStepSize() {
    if (currentReaderDirection == ReaderDirection.topToBottom) {
      return MediaQuery.of(context).size.height * readerScrollByScreenPercentage;
    }
    return MediaQuery.of(context).size.width * readerScrollByScreenPercentage;
  }

  @override
  void _needScrollForward() {
    _scrollOffsetController.animateScroll(
      offset: _screenStepSize(),
      duration: noAnimation() ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  void _needScrollBackward() {
    _scrollOffsetController.animateScroll(
      offset: -_screenStepSize(),
      duration: noAnimation() ? Duration.zero : const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  void _onListCurrentChange() {
    final positions = _itemPositionsListener.itemPositions.value;
    if (positions.isEmpty) {
      return;
    }
    final to = positions.first.index;
    if (to >= 0 && to < widget.pagesResult.pages.length) {
      super._onCurrentChange(to);
    }
  }

  @override
  Widget _buildViewer() {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.black,
      ),
      child: _buildList(),
    );
  }

  Widget _buildList() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // reload _images size
        List<Widget> _images = [];
        for (var index = 0; index < widget.pagesResult.pages.length; index++) {
          late Size renderSize;
          if (_trueSizes[index] != null) {
            if (currentReaderDirection == ReaderDirection.topToBottom) {
              final contentWidth = readerSideFrame(
                verticalReader: true,
                viewport: Size(constraints.maxWidth, constraints.maxHeight),
              ).fit(constraints.maxWidth);
              renderSize = Size(
                contentWidth,
                contentWidth *
                    _trueSizes[index]!.height /
                    _trueSizes[index]!.width,
              );
            } else {
              final maxHeight = _webToonHorizontalHeight(constraints);
              renderSize = Size(
                maxHeight *
                    _trueSizes[index]!.width /
                    _trueSizes[index]!.height,
                maxHeight,
              );
            }
          } else {
            if (currentReaderDirection == ReaderDirection.topToBottom) {
              final contentWidth = readerSideFrame(
                verticalReader: true,
                viewport: Size(constraints.maxWidth, constraints.maxHeight),
              ).fit(constraints.maxWidth);
              renderSize = Size(contentWidth, contentWidth / 2);
            } else {
              // ReaderDirection.LEFT_TO_RIGHT
              // ReaderDirection.RIGHT_TO_LEFT
              renderSize = Size(
                constraints.maxWidth / 2,
                _webToonHorizontalHeight(constraints),
              );
            }
          }
          var currentIndex = index;
          onTrueSize(Size size) {
            if (_trueSizes[currentIndex] == size) return;
            setState(() {
              _trueSizes[currentIndex] = size;
            });
          }

          final pageUrl = widget.pagesResult.pages[index].url;
          _images.add(
            ComicImage(
              key: ValueKey(pageUrl),
              url: pageUrl,
              width: renderSize.width,
              height: renderSize.height,
              onTrueSize: onTrueSize,
              process: true,
            ),
          );
        }
        return zoomable.ZoomablePositionedList.separated(
          enableZoom: true,
          onPointerScroll: _wheel.onScroll,
          gestureSpeed: currentGestureSpeed,
          dragRegionLock: dragRegionLock,
          minScale: readerZoomMinScale,
          maxScale: readerZoomMaxScale,
          doubleTapScale: readerZoomDoubleTapScale,
          doubleTapAnimationDuration:
            noAnimation() ? Duration.zero : const Duration(milliseconds: 200),
          enableDoubleTapZoom:
            currentReaderControllerType != ReaderControllerType.touchDouble &&
              currentReaderControllerType !=
                ReaderControllerType.touchDoubleOnceNext,
          scrollOffsetController: _scrollOffsetController,
          scrollOffsetListener: _scrollOffsetListener,
          initialScrollIndex: widget.startIndex,
          scrollDirection: currentReaderDirection == ReaderDirection.topToBottom
              ? Axis.vertical
              : Axis.horizontal,
          reverse: currentReaderDirection == ReaderDirection.rightToLeft,
          padding: _webToonPadding(
              currentReaderDirection == ReaderDirection.topToBottom),
          separatorBuilder: (context, index) => readerImageGapSeparator(
            index: index,
            imageCount: _images.length,
            gap: readerImageGapOf(constraints, verticalReader: currentReaderDirection == ReaderDirection.topToBottom),
            verticalReader: currentReaderDirection == ReaderDirection.topToBottom,
          ),
          itemScrollController: _itemScrollController,
          itemPositionsListener: _itemPositionsListener,
          itemCount: widget.pagesResult.pages.length + 1,
          itemBuilder: (BuildContext context, int index) {
            if (widget.pagesResult.pages.length == index) {
              return _buildNextEp();
            }
            return readerSideFrame(
              verticalReader:
                  currentReaderDirection == ReaderDirection.topToBottom,
              viewport: Size(constraints.maxWidth, constraints.maxHeight),
            ).place(_images[index]);
          },
        );
      },
    );
  }

  Widget _buildNextEp() {
    if (super._fullscreenController()) {
      return Container();
    }
    return Container(
      padding: const EdgeInsets.all(20),
      child: MaterialButton(
        onPressed: super._onNextOrClose,
        textColor: Colors.white,
        child: Container(
          padding: const EdgeInsets.only(top: 40, bottom: 40),
          child: Text(super._nextEpText),
        ),
      ),
    );
  }

}

class _ComicReaderTwoPageGalleryState extends _ComicReaderState {
  late PageController _pageController;
  late PhotoViewGallery _gallery;
  late final int _spreadCount;
  late final ReaderWheel _wheel;
  PhotoViewScaleState _wheelScale = PhotoViewScaleState.initial;

  bool get _wheelPageEnabled =>
      _wheelScale == PhotoViewScaleState.initial ||
      _wheelScale == PhotoViewScaleState.zoomedOut;

  bool get _disableGalleryGestures =>
      currentReaderControllerType == ReaderControllerType.touchDouble ||
      currentReaderControllerType == ReaderControllerType.touchDoubleOnceNext;

  @override
  void initState() {
    _spreadCount = (widget.pagesResult.pages.length + 1) ~/ 2;
    _pageController = PageController(initialPage: widget.startIndex ~/ 2);
    _wheel = _newPageWheel(_wheelTurn);
    super.initState();
  }

  int? _galleryStamp;

  Widget _syncedGallery() {
    final stamp = Object.hash(
      readerSideInsetListenable.value,
      currentReaderControllerType,
      currentTwoPageDirection,
      currentReaderTwoPageDirection,
    );
    if (_galleryStamp != stamp) {
      _galleryStamp = stamp;
      _gallery = _createGallery();
    }
    return _gallery;
  }

  PhotoViewGallery _createGallery() {
    return PhotoViewGallery.builder(
      scrollDirection: widget.readerDirection == ReaderDirection.topToBottom
          ? Axis.vertical
          : Axis.horizontal,
      reverse: widget.readerDirection == ReaderDirection.rightToLeft,
      backgroundDecoration: const BoxDecoration(color: Colors.black),
      pageController: _pageController,
      onPageChanged: _onGalleryPageChange,
      scaleStateChangedCallback: (state) => _wheelScale = state,
      itemCount: _spreadCount,
      allowImplicitScrolling: true,
      builder: (BuildContext context, int spreadIndex) {
        final leftIndex = spreadIndex * 2;
        final rightIndex = leftIndex + 1;

        Widget left = _buildPageImage(leftIndex);
        Widget right = rightIndex < widget.pagesResult.pages.length
            ? _buildPageImage(rightIndex)
            : const SizedBox.shrink();

        if (currentTwoPageDirection == TwoPageDirection.rightToLeft) {
          final tmp = left;
          left = right;
          right = tmp;
        }

        late Alignment leftAlignment, rightAlignment;
        switch (currentReaderTwoPageDirection) {
          case ReaderTwoPageDirection.closeTo:
            leftAlignment = Alignment.centerRight;
            rightAlignment = Alignment.centerLeft;
            break;
          case ReaderTwoPageDirection.pullAway:
            leftAlignment = Alignment.centerLeft;
            rightAlignment = Alignment.centerRight;
            break;
          case ReaderTwoPageDirection.eachCentered:
            leftAlignment = Alignment.center;
            rightAlignment = Alignment.center;
            break;
        }

        return PhotoViewGalleryPageOptions.customChild(
          disableGestures: _disableGalleryGestures,
          filterQuality: FilterQuality.high,
          child: readerMouseWheel(
            enabled: () => _wheelPageEnabled,
            onScroll: _wheel.onScroll,
            child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final w = constraints.hasBoundedWidth
                  ? constraints.maxWidth
                  : MediaQuery.of(context).size.width;
              final h = constraints.hasBoundedHeight
                  ? constraints.maxHeight
                  : MediaQuery.of(context).size.height;
              final vertical =
                  widget.readerDirection == ReaderDirection.topToBottom;
              final frame = readerSideFrame(
                verticalReader: vertical,
                viewport: Size(w, h),
              );
              final contentW = vertical ? frame.fit(w) : w;
              final contentH = vertical ? h : frame.fit(h);
              return SizedBox(
                width: w,
                height: h,
                child: Align(
                  alignment: Alignment.center,
                  child: SizedBox(
                    width: contentW,
                    height: contentH,
                    child: Row(
                      children: [
                        SizedBox(
                          width: contentW / 2,
                          height: contentH,
                          child: Align(
                            alignment: leftAlignment,
                            child: left,
                          ),
                        ),
                        SizedBox(
                          width: contentW / 2,
                          height: contentH,
                          child: Align(
                            alignment: rightAlignment,
                            child: right,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          ),
        );
      },
    );
  }

  Future<void> _wheelTurn(int direction) {
    if (!_pageController.hasClients) return Future.value();
    final current = _pageController.page?.round() ?? (widget.startIndex ~/ 2);
    final last = _spreadCount - 1;
    if (last < 0) return Future.value();
    final index = (current + direction).clamp(0, last);
    if (index == current) return Future.value();
    if (readerWheelNoAnimation()) {
      _pageController.jumpToPage(index);
      return Future.value();
    }
    return _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 400),
      curve: Curves.ease,
    );
  }

  Widget _buildPageImage(int index) {
    if (index < 0 || index >= widget.pagesResult.pages.length) {
      return const SizedBox.shrink();
    }
    return ReaderPageImage(url: widget.pagesResult.pages[index].url);
  }

  @override
  void dispose() {
    _wheel.dispose();
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget _buildViewer() {
    return Column(
      children: [
        Container(height: _fullScreen ? 0 : super._appBarHeight()),
        Expanded(
          child: Stack(
            children: [
              _syncedGallery(),
              _buildNextEpController(),
            ],
          ),
        ),
        Container(height: _fullScreen ? 0 : super._bottomBarHeight()),
      ],
    );
  }

  @override
  _needJumpTo(int pageIndex, bool animation) {
    final target = pageIndex ~/ 2;
    if (!noAnimation() && animation) {
      _pageController.animateToPage(
        target,
        duration: const Duration(milliseconds: 400),
        curve: Curves.ease,
      );
    } else {
      _pageController.jumpToPage(target);
    }
  }

  void _onGalleryPageChange(int spreadIndex) {
    super._onCurrentChange(spreadIndex * 2);
  }

  Widget _buildNextEpController() {
    if (super._fullscreenController()) {
      return Container();
    }
    if (_current < widget.pagesResult.pages.length - 2) return Container();
    return Align(
      alignment: Alignment.bottomRight,
      child: Material(
        color: Colors.transparent,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding:
              const EdgeInsets.only(left: 10, right: 10, top: 4, bottom: 4),
          decoration: const BoxDecoration(
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(10),
              bottomLeft: Radius.circular(10),
            ),
            color: Color(0x88000000),
          ),
          child: GestureDetector(
            onTap: super._onNextOrClose,
            child: Text(
              super._nextEpText,
              style: const TextStyle(color: Colors.white),
            ),
          ),
        ),
      ),
    );
  }
}
