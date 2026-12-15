import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:wax/basic/commons.dart';
import 'package:wax/basic/methods.dart';
import 'package:wax/src/rust/api/wax.dart';

/// 用户导入的 ONNX 超分模型（文件落在应用数据目录，不随安装包分发）。
class OnnxModel {
  final String id;
  final String name;
  final String file;

  const OnnxModel({
    required this.id,
    required this.name,
    required this.file,
  });

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'file': file};

  factory OnnxModel.fromJson(Map<String, dynamic> json) {
    return OnnxModel(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      file: '${json['file'] ?? ''}',
    );
  }
}

const _registryKey = 'imageUpscaleOnnxModels';
const _selectedKey = 'imageUpscaleOnnxId';

List<OnnxModel> _models = [];
String _selectedId = '';
String? _modelsDir;

List<OnnxModel> get onnxModels => List.unmodifiable(_models);

String get selectedOnnxModelId => _selectedId;

OnnxModel? get selectedOnnxModel {
  for (final m in _models) {
    if (m.id == _selectedId) return m;
  }
  return null;
}

Future<String> onnxModelsDir() async {
  if (_modelsDir != null) return _modelsDir!;
  late final String root;
  if (Platform.isAndroid) {
    root = await methods.androidDataLocal();
  } else if (Platform.isIOS) {
    root = await methods.iosGetApplicationSupportDir();
  } else {
    root = await defaultDataDir();
  }
  final dir = Directory('$root${Platform.pathSeparator}onnx_models');
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  _modelsDir = dir.path;
  return dir.path;
}

Future<String> onnxModelPath(OnnxModel model) async {
  final dir = await onnxModelsDir();
  return '$dir${Platform.pathSeparator}${model.file}';
}

Future<void> initOnnxModels() async {
  await onnxModelsDir();
  final raw = await methods.loadProperty(k: _registryKey);
  _models = [];
  if (raw.isNotEmpty) {
    try {
      final list = jsonDecode(raw);
      if (list is List) {
        for (final item in list) {
          if (item is Map) {
            final model = OnnxModel.fromJson(Map<String, dynamic>.from(item));
            if (model.id.isEmpty || model.file.isEmpty) continue;
            final path = await onnxModelPath(model);
            if (await File(path).exists()) {
              _models.add(model);
            }
          }
        }
      }
    } catch (_) {
      _models = [];
    }
  }
  _selectedId = await methods.loadProperty(k: _selectedKey);
  if (_selectedId.isNotEmpty && selectedOnnxModel == null) {
    _selectedId = '';
    await methods.saveProperty(k: _selectedKey, v: '');
  }
  await _persistRegistry();
}

Future<void> _persistRegistry() async {
  final payload = jsonEncode(_models.map((m) => m.toJson()).toList());
  await methods.saveProperty(k: _registryKey, v: payload);
}

String _safeFileName(String name) {
  final base = name.split(Platform.pathSeparator).last;
  final cleaned = base.replaceAll(RegExp(r'[^\w.\-一-龥]+'), '_');
  if (cleaned.toLowerCase().endsWith('.onnx')) return cleaned;
  return '$cleaned.onnx';
}

String _newId() {
  final now = DateTime.now().microsecondsSinceEpoch;
  return now.toRadixString(36);
}

/// 从本机导入 `.onnx`，复制到应用目录。成功返回模型。
Future<OnnxModel?> importOnnxModel(BuildContext context) async {
  final result = await FilePicker.platform.pickFiles(
    dialogTitle: '导入 ONNX 模型',
    type: FileType.custom,
    allowedExtensions: const ['onnx'],
    allowMultiple: false,
  );
  final source = result?.files.single.path;
  if (source == null || source.isEmpty) return null;
  final src = File(source);
  if (!await src.exists()) {
    if (context.mounted) defaultToast(context, '文件不存在');
    return null;
  }

  final id = _newId();
  final originalName = source.split(Platform.pathSeparator).last;
  final displayName = originalName.toLowerCase().endsWith('.onnx')
      ? originalName.substring(0, originalName.length - 5)
      : originalName;
  final fileName = '${id}_${_safeFileName(originalName)}';
  final destPath = '${await onnxModelsDir()}${Platform.pathSeparator}$fileName';
  await src.copy(destPath);

  final model = OnnxModel(id: id, name: displayName, file: fileName);
  _models = [..._models, model];
  await _persistRegistry();
  if (context.mounted) {
    defaultToast(context, '已导入 $displayName');
  }
  return model;
}

Future<bool> deleteOnnxModel(BuildContext context, OnnxModel model) async {
  final ok = await confirmDialog(
    context,
    '删除模型',
    '确定删除「${model.name}」？文件会从应用目录移除。',
  );
  if (!ok) return false;

  final path = await onnxModelPath(model);
  try {
    final file = File(path);
    if (await file.exists()) await file.delete();
  } catch (_) {}

  _models = _models.where((m) => m.id != model.id).toList();
  await _persistRegistry();
  if (_selectedId == model.id) {
    await selectOnnxModel(null);
  }
  if (context.mounted) defaultToast(context, '已删除');
  return true;
}

Future<void> renameOnnxModel(OnnxModel model, String name) async {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return;
  _models = [
    for (final m in _models)
      if (m.id == model.id) OnnxModel(id: m.id, name: trimmed, file: m.file) else m,
  ];
  await _persistRegistry();
}

Future<void> selectOnnxModel(OnnxModel? model) async {
  _selectedId = model?.id ?? '';
  await methods.saveProperty(k: _selectedKey, v: _selectedId);
  final path = model == null ? '' : await onnxModelPath(model);
  await methods.saveProperty(k: 'imageUpscaleOnnxPath', v: path);
  await methods.saveProperty(k: 'imageUpscaleParam', v: path);
}

/// 当前选中模型的绝对路径；未选中或文件缺失时返回空串。
Future<String> selectedOnnxModelPath() async {
  final model = selectedOnnxModel;
  if (model == null) return '';
  final path = await onnxModelPath(model);
  if (!await File(path).exists()) return '';
  return path;
}

String formatOnnxSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
