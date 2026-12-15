import 'dart:ffi';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:wax/configs/onnx_models.dart';
import 'package:wax/screens/onnx_models_screen.dart';
import 'package:wax/src/rust/api/upscale.dart';

import '../basic/methods.dart';

enum ImageUpscaleMode { off, screenWidth, screenHeight, always }

enum ImageUpscaleType { artcnn, acnet, anime4k, lanczos3, fsr1, onnx }

ImageUpscaleMode _mode = ImageUpscaleMode.off;
int _threshold = 50;
ImageUpscaleType _type = ImageUpscaleType.anime4k;
String _param = 's';
int _factor = 2;
int _threads = 1;
String _device = '';
int _gpuVendor = 0;
int _gpuDeviceId = 0;
String _gpuName = '';
String _gpuBackend = '';
List<_Gpu> _gpus = [];
int _notedW = 0;
int _notedH = 0;
void Function(int, int)? _noteViewNative;

class _Gpu {
  final String name;
  final String backend;
  final int vendor;
  final int device;
  const _Gpu(this.name, this.backend, this.vendor, this.device);

  bool get matches =>
      vendor == _gpuVendor &&
      device == _gpuDeviceId &&
      name == _gpuName &&
      backend == _gpuBackend;
}

Future<String> _load(String key, String fallback) async {
  final value = await methods.loadProperty(k: key);
  return value.isEmpty ? fallback : value;
}

const _zh = {
  'mode': '图片超分',
  'off': '关闭',
  'screen_width': '屏幕宽度',
  'screen_height': '屏幕高度',
  'always': '始终开启',
  'mode_hint': '屏幕宽度按窄边比较，屏幕高度按宽边比较，单位是物理像素',
  'threshold': '超分临界值',
  'below': '小于 {n}%',
  'threshold_hint': '图片这一边小于屏幕参考边的这个百分比时才超分',
  'type': '超分类型',
  'param': '类型参数',
  'factor': '超分倍数',
  'factor_hint': '3 倍和 5 倍时，卷积网络会多做一轮 2 倍',
  'scale': '缩放尺寸',
  'screen_scale_hint': '宽度缩放到当前屏幕的物理宽度，高度按原图比例',
  'threads': '超分线程数',
  'threads_hint': '同时进行的超分数量，默认 1。提高线程数不一定会提高性能',
  'device': '缩放设备',
  'cpu': 'CPU',
  'slow_c4f32': '很慢，大约是 C4F16 的四倍计算量',
  'slow_acnet': '偏慢',
  'slow_m': '比 S 慢',
  'fsr_hint': '不是倍数。0 最锐，默认 0.2，数值越小越锐',
  'gpu': 'GPU: {name}',
  'gpu_hint': '可能会让界面卡顿',
  'onnx_model': 'ONNX 模型',
  'onnx_missing': '未选择模型',
  'onnx_hint': '在「ONNX 模型」中导入后选用，应用不内置模型',
  'onnx_manage': '管理模型',
  'onnx_empty': '还没有导入模型，去导入？',
  'onnx_gpu_hint': 'ONNX 下开启时尝试 CoreML / NNAPI，失败则回落 CPU',
};

String _t(String key) => _zh[key] ?? key;

Future<void> initImageUpscale() async {
  final modeName = await _load('imageUpscaleMode', 'off');
  _mode = ImageUpscaleMode.values.firstWhere(
    (item) => item.name == modeName,
    orElse: () => ImageUpscaleMode.off,
  );
  _threshold = (int.tryParse(await _load('imageUpscaleThreshold', '50')) ?? 50)
      .clamp(1, 100);
  final typeName = await _load('imageUpscaleType', 'anime4k');
  _type = ImageUpscaleType.values.firstWhere(
    (item) => item.name == typeName,
    orElse: () => ImageUpscaleType.anime4k,
  );
  _param = await _load('imageUpscaleParam', 's');
  _factor = int.tryParse(await _load('imageUpscaleFactor', '2')) ?? 2;
  _threads = (int.tryParse(await _load('imageUpscaleThreads', '1')) ?? 1).clamp(1, 10);
  _device = await _load('imageUpscaleDevice', '');
  _gpuVendor = int.tryParse(await _load('imageUpscaleGpuVendor', '0')) ?? 0;
  _gpuDeviceId = int.tryParse(await _load('imageUpscaleGpuDevice', '0')) ?? 0;
  _gpuName = await _load('imageUpscaleGpuName', '');
  _gpuBackend = await _load('imageUpscaleGpuBackend', '');
  await initOnnxModels();
  if (_type == ImageUpscaleType.onnx) {
    _param = await selectedOnnxModelPath();
    if (_param.isNotEmpty) {
      await _save('imageUpscaleParam', _param);
      await _save('imageUpscaleOnnxPath', _param);
    }
  }
  _normalizeParam();
  final storedFactor = _factor;
  _normalizeFactor();
  if (_factor != storedFactor) await _save('imageUpscaleFactor', '$_factor');
  if (_type.name != typeName) await _setType(ImageUpscaleType.anime4k);
  try {
    final listed = await listUpscaleGpus();
    _gpus = listed
        .map((gpu) => _Gpu(gpu.name, gpu.backend, gpu.vendor, gpu.device))
        .toList();
  } catch (_) {
    _gpus = [];
  }
  if (_device != 'cpu' && _device != 'gpu') {
    await _setCpu();
  } else if (_device == 'gpu' && !_gpus.any((gpu) => gpu.matches)) {
    await _setCpu();
  }
}

/// 把当前屏幕物理尺寸交给 Rust。取图时用它判断要不要超分，以及缩放到屏幕宽。
void noteUpscaleView(BuildContext context) {
  final size = View.of(context).physicalSize;
  final w = size.width.round();
  final h = size.height.round();
  if (w <= 0 || h <= 0 || (w == _notedW && h == _notedH)) return;
  _notedW = w;
  _notedH = h;
  try {
    _noteViewNative ??= _upscaleLib().lookupFunction<Void Function(Uint32, Uint32), void Function(int, int)>(
      'note_upscale_view_ffi',
    );
    _noteViewNative!(w, h);
  } catch (err) {
    debugPrint('upscale view: $err');
  }
}

DynamicLibrary _upscaleLib() {
  if (Platform.isAndroid) return DynamicLibrary.open('librust_lib_wax.so');
  if (Platform.isWindows) return DynamicLibrary.open('rust_lib_wax.dll');
  if (Platform.isLinux) return DynamicLibrary.open('librust_lib_wax.so');
  return DynamicLibrary.process();
}

Future<void> _save(String key, String value) => methods.saveProperty(k: key, v: value);

Future<void> _setType(ImageUpscaleType type) async {
  _type = type;
  if (type == ImageUpscaleType.onnx) {
    _param = await selectedOnnxModelPath();
  } else {
    _param = _defaultParam(type);
  }
  _normalizeFactor();
  await _save('imageUpscaleType', type.name);
  await _save('imageUpscaleParam', _param);
  await _save('imageUpscaleFactor', '$_factor');
  if (type == ImageUpscaleType.onnx) {
    await _save('imageUpscaleOnnxPath', _param);
  }
}

Future<void> _setCpu() async {
  _device = 'cpu';
  _gpuVendor = 0;
  _gpuDeviceId = 0;
  _gpuName = '';
  _gpuBackend = '';
  await _save('imageUpscaleDevice', 'cpu');
  await _save('imageUpscaleGpuVendor', '0');
  await _save('imageUpscaleGpuDevice', '0');
  await _save('imageUpscaleGpuName', '');
  await _save('imageUpscaleGpuBackend', '');
}

Future<void> _setGpu(_Gpu gpu) async {
  _device = 'gpu';
  _gpuVendor = gpu.vendor;
  _gpuDeviceId = gpu.device;
  _gpuName = gpu.name;
  _gpuBackend = gpu.backend;
  await _save('imageUpscaleDevice', 'gpu');
  await _save('imageUpscaleGpuVendor', '${gpu.vendor}');
  await _save('imageUpscaleGpuDevice', '${gpu.device}');
  await _save('imageUpscaleGpuName', gpu.name);
  await _save('imageUpscaleGpuBackend', gpu.backend);
}

void _normalizeParam() {
  switch (_type) {
    case ImageUpscaleType.artcnn:
      if (_param != 'c4f32') _param = 'c4f16';
    case ImageUpscaleType.anime4k:
      if (_param != 'm' && _param != 'restore_s') _param = 's';
    case ImageUpscaleType.fsr1:
      final stops = double.tryParse(_param);
      if (stops == null) _param = '0.2';
    case ImageUpscaleType.acnet:
    case ImageUpscaleType.lanczos3:
      _param = '';
    case ImageUpscaleType.onnx:
      // param 是用户本机模型路径。
      break;
  }
}

String _defaultParam(ImageUpscaleType type) {
  switch (type) {
    case ImageUpscaleType.artcnn:
      return 'c4f16';
    case ImageUpscaleType.anime4k:
      return 's';
    case ImageUpscaleType.fsr1:
      return '0.2';
    case ImageUpscaleType.acnet:
    case ImageUpscaleType.lanczos3:
      return '';
    case ImageUpscaleType.onnx:
      return '';
  }
}

String _modeLabel(ImageUpscaleMode mode) {
  switch (mode) {
    case ImageUpscaleMode.off:
      return _t('off');
    case ImageUpscaleMode.screenWidth:
      return _t('screen_width');
    case ImageUpscaleMode.screenHeight:
      return _t('screen_height');
    case ImageUpscaleMode.always:
      return _t('always');
  }
}

String _typeLabel(ImageUpscaleType type) {
  switch (type) {
    case ImageUpscaleType.artcnn:
      return 'ArtCNN';
    case ImageUpscaleType.acnet:
      return 'ACNet';
    case ImageUpscaleType.anime4k:
      return 'Anime4K';
    case ImageUpscaleType.lanczos3:
      return 'Lanczos-3';
    case ImageUpscaleType.fsr1:
      return 'FSR1';
    case ImageUpscaleType.onnx:
      return 'ONNX';
  }
}

String? _typeDetail(ImageUpscaleType type) {
  switch (type) {
    case ImageUpscaleType.acnet:
      return _t('slow_acnet');
    case ImageUpscaleType.onnx:
      return _t('onnx_hint');
    default:
      return null;
  }
}

String _onnxFileName() {
  final selected = selectedOnnxModel;
  if (selected != null) return selected.name;
  if (_param.isEmpty) return _t('onnx_missing');
  return _param.split(Platform.pathSeparator).last;
}

String _paramLabel() {
  switch (_type) {
    case ImageUpscaleType.artcnn:
      return _param == 'c4f32' ? 'C4F32' : 'C4F16';
    case ImageUpscaleType.anime4k:
      if (_param == 'm') return 'M';
      if (_param == 'restore_s') return 'Restore+S';
      return 'S';
    case ImageUpscaleType.fsr1:
      return 'stops $_param';
    case ImageUpscaleType.onnx:
      return _onnxFileName();
    default:
      return '';
  }
}

String? _paramDetail() {
  if (_type == ImageUpscaleType.artcnn && _param == 'c4f32') return _t('slow_c4f32');
  if (_type == ImageUpscaleType.anime4k && _param == 'm') return _t('slow_m');
  if (_type == ImageUpscaleType.fsr1) return _t('fsr_hint');
  if (_type == ImageUpscaleType.onnx) {
    final selected = selectedOnnxModel;
    if (selected == null) return _t('onnx_hint');
    return selected.file;
  }
  return null;
}

bool get _hasParam {
  switch (_type) {
    case ImageUpscaleType.artcnn:
    case ImageUpscaleType.anime4k:
    case ImageUpscaleType.fsr1:
    case ImageUpscaleType.onnx:
      return true;
    case ImageUpscaleType.acnet:
    case ImageUpscaleType.lanczos3:
      return false;
  }
}

bool get _scaleToScreen => _type == ImageUpscaleType.lanczos3 || _type == ImageUpscaleType.fsr1;

void _normalizeFactor() {
  if (_factor == 0 && _scaleToScreen) return;
  if (_factor < 2 || _factor > 5) _factor = 2;
}

String _factorValue() => _factor == 0 ? _t('screen_width') : '$_factor×';

String? _factorDetail() {
  if (_factor == 0) return _t('screen_scale_hint');
  if (_factor != 3 && _factor != 5) return null;
  switch (_type) {
    case ImageUpscaleType.artcnn:
    case ImageUpscaleType.acnet:
    case ImageUpscaleType.anime4k:
    case ImageUpscaleType.onnx:
      return _t('factor_hint');
    case ImageUpscaleType.lanczos3:
    case ImageUpscaleType.fsr1:
      return null;
  }
}

String _deviceLabel() {
  if (_device == 'gpu' && _gpuName.isNotEmpty) {
    return _t('gpu').replaceAll('{name}', _gpuName);
  }
  return _t('cpu');
}

class _Action {
  final IconData icon;
  final String title;
  final String value;
  final String? detail;
  final Future<void> Function(BuildContext context) run;
  const _Action(this.icon, this.title, this.value, this.detail, this.run);
}

List<_Action> _actions() {
  final items = <_Action>[
    _Action(Icons.photo_size_select_large, _t('mode'), _modeLabel(_mode), _t('mode_hint'), _chooseMode),
  ];
  if (_mode == ImageUpscaleMode.screenWidth || _mode == ImageUpscaleMode.screenHeight) {
    items.add(_Action(
      Icons.straighten,
      _t('threshold'),
      _t('below').replaceAll('{n}', '$_threshold'),
      _t('threshold_hint'),
      _chooseThreshold,
    ));
  }
  if (_mode != ImageUpscaleMode.off) {
    items.add(_Action(Icons.auto_awesome, _t('type'), _typeLabel(_type), _typeDetail(_type), _chooseType));
    if (_hasParam) {
      items.add(_Action(
        Icons.tune,
        _type == ImageUpscaleType.onnx ? _t('onnx_model') : _t('param'),
        _paramLabel(),
        _paramDetail(),
        _chooseParam,
      ));
    }
    items.add(_Action(
      Icons.zoom_in,
      _scaleToScreen ? _t('scale') : _t('factor'),
      _factorValue(),
      _factorDetail(),
      _chooseFactor,
    ));
    items.add(_Action(Icons.account_tree, _t('threads'), '$_threads', _t('threads_hint'), _chooseThreads));
    items.add(_Action(
      Icons.memory,
      _t('device'),
      _deviceLabel(),
      _device == 'gpu'
          ? (_type == ImageUpscaleType.onnx ? _t('onnx_gpu_hint') : _t('gpu_hint'))
          : null,
      _chooseDevice,
    ));
  }
  return items;
}

List<Widget> imageUpscaleTiles(
  BuildContext context,
  void Function(void Function()) setState, {
  required bool reader,
}) {
  final color = reader ? Colors.white : null;
  final sub = reader ? Colors.white70 : null;
  final tiles = <Widget>[
    Divider(color: reader ? Colors.white24 : null),
    for (final action in _actions())
      ListTile(
        leading: Icon(action.icon, color: color),
        title: Text(action.title, style: TextStyle(color: color)),
        subtitle: Text(
          action.detail == null ? action.value : '${action.value}\n${action.detail}',
          style: TextStyle(color: sub),
        ),
        onTap: () async {
          await action.run(context);
          setState(() {});
        },
      ),
  ];
  // 阅读器菜单里也能进模型管理（设置页另有入口）。
  if (reader && _mode != ImageUpscaleMode.off) {
    tiles.add(
      ListTile(
        leading: Icon(Icons.model_training_outlined, color: color),
        title: Text(_t('onnx_manage'), style: TextStyle(color: color)),
        subtitle: Text(
          selectedOnnxModel?.name ?? _t('onnx_hint'),
          style: TextStyle(color: sub),
        ),
        onTap: () async {
          await openOnnxModelsScreen(context);
          setState(() {});
        },
      ),
    );
  }
  return tiles;
}

Future<void> _chooseMode(BuildContext context) async {
  final picked = await _pick<ImageUpscaleMode>(
    context,
    _t('mode'),
    ImageUpscaleMode.values
        .map((mode) => (mode, _modeLabel(mode), mode == ImageUpscaleMode.off ? null : _t('mode_hint')))
        .toList(),
  );
  if (picked == null) return;
  _mode = picked;
  await _save('imageUpscaleMode', picked.name);
}

Future<void> _chooseThreshold(BuildContext context) async {
  var value = _threshold.toDouble();
  final picked = await showDialog<int>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: Text(_t('threshold')),
        content: StatefulBuilder(
          builder: (context, setLocal) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_t('below').replaceAll('{n}', '${value.round()}')),
                Slider(
                  min: 1,
                  max: 100,
                  divisions: 99,
                  value: value,
                  label: '${value.round()}',
                  onChanged: (next) => setLocal(() => value = next),
                ),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(value.round()),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      );
    },
  );
  if (picked == null) return;
  _threshold = picked.clamp(1, 100);
  await _save('imageUpscaleThreshold', '$_threshold');
}

Future<void> _chooseType(BuildContext context) async {
  final picked = await _pick<ImageUpscaleType>(
    context,
    _t('type'),
    ImageUpscaleType.values.map((type) => (type, _typeLabel(type), _typeDetail(type))).toList(),
  );
  if (picked == null || picked == _type) return;
  await _setType(picked);
  if (picked == ImageUpscaleType.onnx && _param.isEmpty) {
    await _chooseParam(context);
  }
}

Future<void> openOnnxModelsScreen(BuildContext context) async {
  await Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => const OnnxModelsScreen()),
  );
  if (_type == ImageUpscaleType.onnx) {
    _param = await selectedOnnxModelPath();
    await _save('imageUpscaleParam', _param);
    await _save('imageUpscaleOnnxPath', _param);
  }
}

Future<void> _chooseParam(BuildContext context) async {
  switch (_type) {
    case ImageUpscaleType.artcnn:
      final picked = await _pick<String>(context, _t('param'), [
        ('c4f16', 'C4F16', null),
        ('c4f32', 'C4F32', _t('slow_c4f32')),
      ]);
      if (picked == null) return;
      _param = picked;
    case ImageUpscaleType.anime4k:
      final picked = await _pick<String>(context, _t('param'), [
        ('s', 'S', null),
        ('m', 'M', _t('slow_m')),
        ('restore_s', 'Restore+S', null),
      ]);
      if (picked == null) return;
      _param = picked;
    case ImageUpscaleType.fsr1:
      final picked = await _chooseStops(context);
      if (picked == null) return;
      _param = picked.toStringAsFixed(2);
    case ImageUpscaleType.onnx:
      await _chooseOnnxModel(context);
      return;
    default:
      return;
  }
  await _save('imageUpscaleParam', _param);
}

Future<void> _chooseOnnxModel(BuildContext context) async {
  if (onnxModels.isEmpty) {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('onnx_model')),
        content: Text(_t('onnx_empty')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(_t('onnx_manage')),
          ),
        ],
      ),
    );
    if (go == true && context.mounted) {
      await openOnnxModelsScreen(context);
    }
    return;
  }

  final options = <(String, String, String?)>[
    for (final model in onnxModels)
      (
        model.id,
        model.name,
        model.id == selectedOnnxModelId ? '当前选用' : model.file,
      ),
    ('__manage__', _t('onnx_manage'), _t('onnx_hint')),
  ];
  final picked = await _pick<String>(context, _t('onnx_model'), options);
  if (picked == null) return;
  if (picked == '__manage__') {
    if (context.mounted) await openOnnxModelsScreen(context);
    return;
  }
  OnnxModel? model;
  for (final item in onnxModels) {
    if (item.id == picked) {
      model = item;
      break;
    }
  }
  if (model == null) return;
  await selectOnnxModel(model);
  _param = await onnxModelPath(model);
}

Future<double?> _chooseStops(BuildContext context) async {
  var value = double.tryParse(_param) ?? 0.2;
  value = value.clamp(0, 1);
  return showDialog<double>(
    context: context,
    builder: (context) {
      return AlertDialog(
        title: const Text('FSR1 stops'),
        content: StatefulBuilder(
          builder: (context, setLocal) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_t('fsr_hint')),
                Slider(
                  min: 0,
                  max: 1,
                  divisions: 20,
                  value: value,
                  label: value.toStringAsFixed(2),
                  onChanged: (next) => setLocal(() => value = next),
                ),
              ],
            );
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(value),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      );
    },
  );
}

Future<void> _chooseFactor(BuildContext context) async {
  final picked = await _pick<int>(
    context,
    _t('factor'),
    [
      for (final factor in [2, 3, 4, 5])
        (
          factor,
          '$factor×',
          factor == 3 || factor == 5 ? _t('factor_hint') : null,
        ),
      if (_scaleToScreen) (0, _t('screen_width'), _t('screen_scale_hint')),
    ],
  );
  if (picked == null) return;
  _factor = picked;
  await _save('imageUpscaleFactor', '$_factor');
}

Future<void> _chooseThreads(BuildContext context) async {
  final picked = await _pick<int>(
    context,
    _t('threads'),
    [for (var n = 1; n <= 10; n++) (n, '$n', n == 1 ? _t('threads_hint') : null)],
  );
  if (picked == null) return;
  _threads = picked;
  await _save('imageUpscaleThreads', '$_threads');
}

Future<void> _chooseDevice(BuildContext context) async {
  try {
    final listed = await listUpscaleGpus();
    _gpus = listed.map((gpu) => _Gpu(gpu.name, gpu.backend, gpu.vendor, gpu.device)).toList();
  } catch (_) {}
  final options = <(String, String, String?)>[
    ('cpu', _t('cpu'), null),
    for (final gpu in _gpus)
      ('gpu:${gpu.vendor}:${gpu.device}:${gpu.backend}:${gpu.name}', 'GPU: ${gpu.name}', _t('gpu_hint')),
  ];
  final picked = await _pick<String>(context, _t('device'), options);
  if (picked == null) return;
  if (picked == 'cpu') {
    await _setCpu();
    return;
  }
  for (final gpu in _gpus) {
    if ('gpu:${gpu.vendor}:${gpu.device}:${gpu.backend}:${gpu.name}' == picked) {
      await _setGpu(gpu);
      return;
    }
  }
}

Future<T?> _pick<T>(BuildContext context, String title, List<(T, String, String?)> options) {
  return showDialog<T>(
    context: context,
    builder: (context) {
      return SimpleDialog(
        title: Text(title),
        children: [
          for (final option in options)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(option.$1),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(option.$2),
                  if (option.$3 != null)
                    Text(option.$3!, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
        ],
      );
    },
  );
}
