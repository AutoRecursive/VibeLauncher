import 'dart:io';
import 'package:archive/archive.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';
import '../models/project.dart';
import 'storage_service.dart';

class ProjectService {
  static const String _entryFile = 'index.html';

  /// Import a project from a ZIP file
  static Future<Project> importFromZip(String zipFilePath, {String? projectName}) async {
    // Read ZIP file
    final zipFile = File(zipFilePath);
    final bytes = await zipFile.readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    // Generate project ID
    final projectId = const Uuid().v4();
    final projectDir = await StorageService.getProjectDirectory(projectId);

    // Extract files
    final dir = Directory(projectDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    // Find index.html
    bool hasIndexHtml = false;

    for (final file in archive) {
      if (file.isFile) {
        final filePath = path.join(projectDir, file.name);
        final fileDir = path.dirname(filePath);
        
        // Create directory if needed
        final dir = Directory(fileDir);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }

        // Write file
        final outFile = File(filePath);
        await outFile.writeAsBytes(file.content as List<int>);

        // Check if this is index.html
        if (path.basename(file.name).toLowerCase() == _entryFile.toLowerCase()) {
          hasIndexHtml = true;
        }
      }
    }

    if (!hasIndexHtml) {
      await dir.delete(recursive: true);
      throw Exception('Project must contain an index.html file');
    }

    // Create project model
    final finalProjectName = projectName ?? _extractProjectNameFromZip(zipFilePath);
    final project = Project(
      id: projectId,
      name: finalProjectName,
      path: projectDir,
    );

    // Save to storage
    await StorageService.projectsBox.put(projectId, project);

    return project;
  }

  /// Import a project from URL
  static Future<Project> importFromUrl(String url) async {
    // This will be implemented in Phase 3
    throw UnimplementedError('URL import will be implemented in Phase 3');
  }

  /// Get all projects
  static List<Project> getAllProjects() {
    return StorageService.projectsBox.values.toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  /// Get a project by ID
  static Project? getProject(String id) {
    return StorageService.projectsBox.get(id);
  }

  /// Delete a project
  static Future<void> deleteProject(String id) async {
    final project = getProject(id);
    if (project != null) {
      // Delete project directory
      final projectDir = Directory(project.path);
      if (await projectDir.exists()) {
        await projectDir.delete(recursive: true);
      }

      // Remove from storage
      await StorageService.projectsBox.delete(id);
    }
  }

  /// Update project name
  static Future<void> updateProjectName(String id, String newName) async {
    final project = getProject(id);
    if (project != null) {
      final updated = project.copyWith(
        name: newName,
        updatedAt: DateTime.now(),
      );
      await StorageService.projectsBox.put(id, updated);
    }
  }

  /// Update project category
  static Future<void> updateProjectCategory(String id, String? category) async {
    final project = getProject(id);
    if (project != null) {
      final updated = project.copyWith(
        category: category,
        updatedAt: DateTime.now(),
      );
      await StorageService.projectsBox.put(id, updated);
    }
  }

  /// Update project preview image path
  static Future<void> updatePreviewImage(String id, String? previewPath) async {
    final project = getProject(id);
    if (project != null) {
      final updated = project.copyWith(
        previewImagePath: previewPath,
        updatedAt: DateTime.now(),
      );
      await StorageService.projectsBox.put(id, updated);
    }
  }

  /// Extract project name from ZIP file path
  static String _extractProjectNameFromZip(String zipFilePath, {String? providedName}) {
    // Use provided name if available (from server push)
    if (providedName != null && providedName.isNotEmpty) {
      return providedName;
    }
    
    final fileName = path.basenameWithoutExtension(zipFilePath);
    // Remove common suffixes and UUIDs
    final name = fileName
        .replaceAll(RegExp(r'[-_]project$', caseSensitive: false), '')
        .replaceAll(RegExp(r'[-_]vibe$', caseSensitive: false), '')
        .replaceAll(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false), '')
        .trim();
    return name.isEmpty ? 'Untitled Project' : name;
  }

  /// Verify project structure
  static Future<bool> verifyProject(String projectId) async {
    final project = getProject(projectId);
    if (project == null) return false;

    final indexFile = File(path.join(project.path, _entryFile));
    return await indexFile.exists();
  }
}

