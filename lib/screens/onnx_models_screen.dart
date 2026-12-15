import 'dart:io';

import 'package:flutter/material.dart';
import 'package:wax/basic/commons.dart';
import 'package:wax/configs/onnx_models.dart';

class OnnxModelsScreen extends StatefulWidget {
  const OnnxModelsScreen({Key? key}) : super(key: key);

  @override
  State<OnnxModelsScreen> createState() => _OnnxModelsScreenState();
}

class _OnnxModelsScreenState extends State<OnnxModelsScreen> {
  String _dir = '';

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    _dir = await onnxModelsDir();
    if (mounted) setState(() {});
  }

  Future<void> _refresh() async {
    _dir = await onnxModelsDir();
    if (mounted) setState(() {});
  }

  Future<void> _import() async {
    final model = await importOnnxModel(context);
    if (model != null && mounted) {
      if (selectedOnnxModelId.isEmpty) {
        await selectOnnxModel(model);
      }
      await _refresh();
    }
  }

  Future<void> _delete(OnnxModel model) async {
    final removed = await deleteOnnxModel(context, model);
    if (removed && mounted) await _refresh();
  }

  Future<void> _rename(OnnxModel model) async {
    final controller = TextEditingController(text: model.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('重命名'),
          content: TextField(
            controller: controller,
            autofocus: true,
            decoration: const InputDecoration(hintText: '模型名称'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(controller.text.trim()),
              child: Text(MaterialLocalizations.of(context).okButtonLabel),
            ),
          ],
        );
      },
    );
    if (name == null || name.isEmpty) return;
    await renameOnnxModel(model, name);
    if (mounted) await _refresh();
  }

  Future<void> _select(OnnxModel model) async {
    await selectOnnxModel(model);
    if (mounted) {
      defaultToast(context, '已选用 ${model.name}');
      await _refresh();
    }
  }

  String _subtitle(OnnxModel model) {
    if (_dir.isEmpty) return model.file;
    try {
      final path = '$_dir${Platform.pathSeparator}${model.file}';
      final bytes = File(path).lengthSync();
      return '${formatOnnxSize(bytes)} · ${model.file}';
    } catch (_) {
      return model.file;
    }
  }

  @override
  Widget build(BuildContext context) {
    final models = onnxModels;
    final selected = selectedOnnxModelId;
    return Scaffold(
      appBar: AppBar(
        title: const Text('ONNX 模型'),
        actions: [
          IconButton(
            tooltip: '导入',
            onPressed: _import,
            icon: const Icon(Icons.file_upload_outlined),
          ),
        ],
      ),
      body: models.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      '还没有导入模型。\n请自行下载 .onnx（如 AnimeSharpV4 fp16）后导入。\n应用不内置模型文件。',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _import,
                      icon: const Icon(Icons.file_upload_outlined),
                      label: const Text('导入 ONNX'),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              itemCount: models.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, index) {
                final model = models[index];
                final active = model.id == selected;
                return ListTile(
                  leading: Icon(
                    active ? Icons.check_circle : Icons.memory,
                    color: active ? Theme.of(context).colorScheme.primary : null,
                  ),
                  title: Text(model.name),
                  subtitle: Text(_subtitle(model)),
                  selected: active,
                  onTap: () => _select(model),
                  trailing: PopupMenuButton<String>(
                    onSelected: (value) async {
                      switch (value) {
                        case 'select':
                          await _select(model);
                        case 'rename':
                          await _rename(model);
                        case 'delete':
                          await _delete(model);
                      }
                    },
                    itemBuilder: (context) => [
                      const PopupMenuItem(value: 'select', child: Text('选用')),
                      const PopupMenuItem(value: 'rename', child: Text('重命名')),
                      const PopupMenuItem(value: 'delete', child: Text('删除')),
                    ],
                  ),
                );
              },
            ),
      floatingActionButton: models.isEmpty
          ? null
          : FloatingActionButton(
              onPressed: _import,
              tooltip: '导入',
              child: const Icon(Icons.add),
            ),
    );
  }
}
