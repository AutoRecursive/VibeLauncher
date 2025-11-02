import 'package:hive_flutter/hive_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import '../models/project.dart';

class StorageService {
  static const String _projectsBoxName = 'projects';
  static Box<Project>? _projectsBox;

  static Future<void> init() async {
    await Hive.initFlutter();
    print('💾 Hive Flutter initialized');
    
    // Register adapters
    if (!Hive.isAdapterRegistered(0)) {
      Hive.registerAdapter(ProjectAdapter());
      print('📦 Project adapter registered');
    }

    // Open boxes
    _projectsBox = await Hive.openBox<Project>(_projectsBoxName);
    print('📂 Projects box opened, current count: ${_projectsBox!.length}');
  }

  static Future<String> getProjectsDirectory() async {
    final appDocDir = await getApplicationDocumentsDirectory();
    final projectsDir = path.join(appDocDir.path, 'projects');
    return projectsDir;
  }

  static Future<String> getProjectDirectory(String projectId) async {
    final projectsDir = await getProjectsDirectory();
    return path.join(projectsDir, projectId);
  }

  static Future<String> getPreviewDirectory(String projectId) async {
    final projectDir = await getProjectDirectory(projectId);
    return path.join(projectDir, '.preview');
  }

  static Box<Project> get projectsBox {
    if (_projectsBox == null) {
      throw Exception('StorageService not initialized. Call init() first.');
    }
    return _projectsBox!;
  }

  static Future<void> close() async {
    await _projectsBox?.close();
  }
}

