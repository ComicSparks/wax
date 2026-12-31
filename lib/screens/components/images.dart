import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_svg/svg.dart';
import 'dart:io';
import 'dart:ui' as ui;
import '../../basic/commons.dart';
import '../../basic/methods.dart';
import '../file_photo_view_screen.dart';
import 'translate_overlay.dart';

const coverWidth = 300;
const coverHeight = 400;

class ComicImageProvider extends ImageProvider<ComicImageProvider> {
  final String url;
  final double scale;

  ComicImageProvider({required this.url, this.scale = 1.0});

  @override
  ImageStreamCompleter loadImage(ComicImageProvider key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: key.scale,
    );
  }

  @override
  Future<ComicImageProvider> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<ComicImageProvider>(this);
  }

  Future<ui.Codec> _loadAsync(ComicImageProvider key, ImageDecoderCallback decode) async {
    assert(key == this);
    final lc = (await methods.cacheImage(url)).localPath;
    final bytes = await File(lc).readAsBytes();
    if (bytes.isEmpty) {
      PaintingBinding.instance.imageCache.evict(key);
      throw StateError('$url is empty and cannot be loaded as an image.');
    }
    return decode(await ui.ImmutableBuffer.fromUint8List(bytes));
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    final ComicImageProvider typedOther = other as ComicImageProvider;
    return url == typedOther.url && scale == typedOther.scale;
  }

  @override
  int get hashCode => Object.hash(url, scale);

  @override
  String toString() => '$runtimeType('
      ' comicId: ${describeIdentity(url)},'
      ' scale: $scale'
      ')';
}

//
class ComicImage extends StatefulWidget {
  final String url;
  final double? width;
  final double? height;
  final Function(Size size)? onTrueSize;
  final List<TextMenu>? addLongPressMenus;
  final bool ignoreFormat;
  final bool process;

  const ComicImage({
    required this.url,
    this.width,
    this.height,
    this.onTrueSize,
    this.addLongPressMenus,
    this.ignoreFormat = false,
    this.process = false,
    Key? key,
  }) : super(key: key);

  @override
  State<StatefulWidget> createState() => _ComicImageState();
}

typedef _Source = ({String path, int width, int height});

/// 取过的图。处理设置变化时要重新取。
final Map<String, Future<_Source>> _fetches = {};
final Map<String, _Source> _sources = {};

/// 图片处理设置变了，丢掉已经取到的路径和解码结果。
void resetComicImages() {
  _fetches.clear();
  _sources.clear();
  PaintingBinding.instance.imageCache.clear();
}

Future<_Source> _fetch(String url, bool ignoreFormat, bool process, String reading) {
  final key = '$ignoreFormat:$process:$url';
  final running = _fetches[key];
  if (running != null) return running;
  late final Future<_Source> fetch;
  fetch = () async {
    // 让出一次，下面的判断才能看到自己。
    await null;
    try {
      final cache = await methods.cacheImage(url, ignoreFormat: ignoreFormat, process: process, reading: reading);
      final source = (path: cache.localPath, width: cache.width, height: cache.height);
      if (identical(_fetches[key], fetch)) _sources[key] = source;
      return source;
    } finally {
      // 成功的在 _sources 里。失败和取消的不留，下次重新取。
      if (identical(_fetches[key], fetch)) _fetches.remove(key);
    }
  }();
  _fetches[key] = fetch;
  return fetch;
}

/// 一张图的加载过程：下载，需要时接着超分或加工，全部完成后才显示。
class ComicImageLoader extends ChangeNotifier {
  final String url;
  final bool ignoreFormat;
  final bool process;
  final ReadingSession? session;

  _Source? _source;
  Object? _error;
  bool _closed = false;

  ComicImageLoader({required this.url, this.ignoreFormat = false, this.process = false, this.session}) {
    _source = _sources['$ignoreFormat:$process:$url'];
    if (_source == null) _start();
  }

  String? get path => _source?.path;
  Object? get error => _error;

  /// 原图尺寸，超分后也按它排版。
  Size? get size => _source == null ? null : Size(_source!.width.toDouble(), _source!.height.toDouble());

  void retry() {
    _error = null;
    _start();
    notifyListeners();
  }

  Future<void> _start() async {
    try {
      _source = await fetchForReading(session, () => _fetch(url, ignoreFormat, process, session?.id ?? ''));
    } catch (err) {
      // 阅读已经结束，不算错误，也不会再显示。
      if (isReadingEnded(err)) return;
      debugPrint('image $url: $err');
      _error = err;
    }
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

/// 阅读页的图片，上面叠加译文。
Widget _translated(String url, bool ignoreFormat, BoxFit fit, Widget child) => TranslateLayer(
      page: url,
      fit: fit,
      load: (reading) => methods.translateImage(url, ignoreFormat: ignoreFormat, reading: reading),
      child: child,
    );

class _ComicImageState extends State<ComicImage>
    with AutomaticKeepAliveClientMixin {
  ComicImageLoader? _loader;
  ReadingSession? _session;
  Size? _reported;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = widget.process ? ReadingScope.of(context) : null;
    if (_loader != null && session == _session) return;
    _session = session;
    _bind();
  }

  @override
  void didUpdateWidget(covariant ComicImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.ignoreFormat != widget.ignoreFormat ||
        oldWidget.process != widget.process) {
      _bind();
    }
  }

  @override
  void dispose() {
    _loader?.dispose();
    super.dispose();
  }

  void _bind() {
    _reported = null;
    _loader?.dispose();
    final loader = _loader = ComicImageLoader(
      url: widget.url,
      ignoreFormat: widget.ignoreFormat,
      process: widget.process,
      session: _session,
    )..addListener(_changed);
    if (loader.size != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _reportSize();
      });
    }
  }

  void _changed() {
    if (!mounted) return;
    _reportSize();
    setState(() {});
  }

  void _reportSize() {
    final size = _loader?.size;
    if (size == null || size == _reported) return;
    _reported = size;
    widget.onTrueSize?.call(size);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final loader = _loader!;
    final error = loader.error;
    final path = loader.path;
    if (path == null) {
      if (error != null) {
        return buildError(widget.width, widget.height, error: error, onRetry: loader.retry);
      }
      return buildLoading(widget.width, widget.height);
    }
    final image = buildFile(
      path,
      widget.width,
      widget.height,
      addLongPressMenus: widget.addLongPressMenus,
    );
    if (!widget.process) return image;
    return _translated(widget.url, widget.ignoreFormat, BoxFit.cover, image);
  }
}

/// 翻页阅读器里的一页，大小由外层决定。
class ReaderPageImage extends StatefulWidget {
  final String url;

  const ReaderPageImage({required this.url, super.key});

  @override
  State<ReaderPageImage> createState() => _ReaderPageImageState();
}

class _ReaderPageImageState extends State<ReaderPageImage> {
  ComicImageLoader? _loader;
  ReadingSession? _session;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final session = ReadingScope.of(context);
    if (_loader != null && session == _session) return;
    _session = session;
    _bind();
  }

  @override
  void didUpdateWidget(covariant ReaderPageImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _bind();
  }

  @override
  void dispose() {
    _loader?.dispose();
    super.dispose();
  }

  void _bind() {
    _loader?.dispose();
    _loader = ComicImageLoader(url: widget.url, process: true, session: _session)
      ..addListener(() {
        if (mounted) setState(() {});
      });
  }

  @override
  Widget build(BuildContext context) {
    final loader = _loader!;
    final path = loader.path;
    if (path == null) {
      final error = loader.error;
      if (error != null) return buildError(null, null, error: error, onRetry: loader.retry);
      return LayoutBuilder(
        builder: (context, constraints) => buildLoading(constraints.maxWidth, constraints.maxHeight),
      );
    }
    return _translated(
      widget.url,
      false,
      BoxFit.contain,
      Image(
        image: FileImage(File(path)),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        errorBuilder: (context, error, stack) => buildError(null, null, error: error),
      ),
    );
  }
}

class TextMenu {
  final String text;
  final void Function() action;

  TextMenu(this.text, this.action);
}

Widget pathFutureImage(Future<String> future, double? width, double? height,
    {BoxFit fit = BoxFit.cover,
    BuildContext? context,
    List<TextMenu>? addLongPressMenus,
    VoidCallback? onRetry}) {
  return FutureBuilder(
      future: future,
      builder: (BuildContext context, AsyncSnapshot<String> snapshot) {
        if (snapshot.hasError) {
          print("${snapshot.error}");
          print("${snapshot.stackTrace}");
          if (snapshot.connectionState == ConnectionState.done) {
            return buildError(width, height, error: snapshot.error, onRetry: onRetry);
          }
        }
        if (snapshot.connectionState != ConnectionState.done) {
          return buildLoading(width, height);
        }
        return buildFile(
          snapshot.data!,
          width,
          height,
          fit: fit,
          context: context,
          addLongPressMenus: addLongPressMenus,
        );
      });
}

// 通用方法

Widget buildSvg(String source, double? width, double? height,
    {Color? color, double? margin}) {
  var widget = Container(
    width: width,
    height: height,
    padding: margin != null ? EdgeInsets.all(10) : null,
    child: Center(
      child: SvgPicture.asset(
        source,
        width: width,
        height: height,
        color: color,
      ),
    ),
  );
  return GestureDetector(onLongPress: () {}, child: widget);
}

Widget buildMock(double? width, double? height) {
  var widget = Container(
    width: width,
    height: height,
    padding: EdgeInsets.all(10),
    child: Center(
      child: SvgPicture.asset(
        'lib/assets/unknown.svg',
        width: width,
        height: height,
        color: Colors.grey.shade600,
      ),
    ),
  );
  return GestureDetector(onLongPress: () {}, child: widget);
}

/// 去掉异常类型前缀，只留给用户看的内容。
String errorText(Object error) {
  var text = '$error'.trim();
  final wrapped = RegExp(r'^\w*(?:Exception|Error)\((.*)\)$', dotAll: true).firstMatch(text);
  if (wrapped != null) text = wrapped.group(1)!;
  text = text.replaceFirst(RegExp(r'^\w*(?:Exception|Error): '), '');
  final trace = text.indexOf('\n\nStack backtrace');
  return (trace < 0 ? text : text.substring(0, trace)).trim();
}

/// 出错的位置显示具体原因和重试按钮。位置太小（封面）时只显示图标。
Widget buildError(double? width, double? height, {Object? error, VoidCallback? onRetry}) {
  return SizedBox(
    width: width,
    height: height,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final shortest = constraints.biggest.shortestSide;
        final roomy = shortest.isInfinite || shortest >= 160;
        final Widget child;
        if (error == null || !roomy) {
          child = Icon(
            Icons.error_outline,
            size: shortest.isInfinite ? null : shortest.clamp(0.0, 48.0),
            color: Colors.grey,
          );
        } else {
          child = Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 36, color: Colors.grey),
                const SizedBox(height: 10),
                Text(
                  errorText(error),
                  textAlign: TextAlign.center,
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.grey, fontSize: 13),
                ),
                if (onRetry != null) ...[
                  const SizedBox(height: 4),
                  // 只有图标可点，其余位置仍归阅读器的点击翻页和菜单。
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onRetry,
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Icon(Icons.refresh, size: 28, color: Colors.grey),
                    ),
                  ),
                ],
              ],
            ),
          );
        }
        return Center(child: child);
      },
    ),
  );
}

Widget buildLoading(double? width, double? height) {
  double? size;
  if (width != null && height != null) {
    size = width < height ? width : height;
  }
  return SizedBox(
    width: width,
    height: height,
    child: Center(
      child: Icon(
        Icons.downloading,
        size: size,
        color: Colors.grey.withAlpha(150),
      ),
    ),
  );
}

Widget buildFile(String file, double? width, double? height,
    {BoxFit fit = BoxFit.cover,
    BuildContext? context,
    List<TextMenu>? addLongPressMenus}) {
  var image = Image(
    image: FileImage(File(file)),
    width: width,
    height: height,
    gaplessPlayback: true,
    errorBuilder: (a, b, c) {
      print("$b");
      print("$c");
      return buildError(width, height, error: b);
    },
    fit: fit,
  );
  if (context == null) return image;
  return GestureDetector(
    onLongPress: () async {
      var chooseList = ['预览图片', '保存图片'];
      if (addLongPressMenus != null) {
        for (var value in addLongPressMenus) {
          chooseList.add(value.text);
        }
      }
      String? choose = await chooseListDialog(
        context,
        title: '请选择',
        values: chooseList,
      );
      if (choose == null) {
        return;
      }
      switch (choose) {
        case '预览图片':
          Navigator.of(context).push(MaterialPageRoute(
            builder: (context) => FilePhotoViewScreen(file),
          ));
          return;
        case '保存图片':
          saveImageFileToGallery(context, file);
          return;
      }
      if (addLongPressMenus != null) {
        for (var value in addLongPressMenus) {
          if (value.text == choose) {
            value.action();
            return;
          }
        }
      }
    },
    child: image,
  );
}

class HorizontalStretchComicImage extends StatelessWidget {
  final String url;
  final Size originSize;

  const HorizontalStretchComicImage(
      {required this.url, required this.originSize, Key? key})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        var width = constraints.maxWidth;
        var height =
            constraints.maxWidth * originSize.height / originSize.width;
        return ComicImage(url: url, width: width, height: height);
      },
    );
  }
}
