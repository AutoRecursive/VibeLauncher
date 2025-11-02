import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import '../models/project.dart';
import '../services/project_service.dart';
import '../services/receiver_service.dart';

class ProjectProvider with ChangeNotifier {
  List<Project> _projects = [];
  bool _isLoading = false;
  String? _error;

  List<Project> get projects => _projects;
  bool get isLoading => _isLoading;
  String? get error => _error;

  static ProjectProvider? _instance;
  
  ProjectProvider() {
    _instance = this;
    print('🚀 ProjectProvider initialized');
    loadProjects();
    // Poll for new projects every 1 second (in case received via push)
    print('⏰ Starting polling timer...');
    _startPolling();
    // Register callback for immediate refresh when project is received
    print('📞 Registering receiver callback...');
    ReceiverService.onProjectReceived = _onProjectReceived;
  }

  void _onProjectReceived(String projectId) {
    // Immediately refresh when a project is received
    print('📥 Project received callback triggered: $projectId');
    // Ensure we're on the main thread
    SchedulerBinding.instance.addPostFrameCallback((_) {
      loadProjects();
    });
  }

  void _startPolling() {
    Future.delayed(const Duration(seconds: 1), () {
      // Don't log every tick - only log when projects change
      loadProjects();
      _startPolling();
    });
  }
  
  /// Manually trigger refresh (can be called from ReceiverService)
  void refresh() {
    // Ensure we're on the main thread
    SchedulerBinding.instance.addPostFrameCallback((_) {
      loadProjects();
    });
  }
  
  static ProjectProvider? get instance => _instance;

  Future<void> loadProjects() async {
    try {
      final newProjects = ProjectService.getAllProjects();
      final oldCount = _projects.length;
      
      if (newProjects.length != oldCount) {
        print('📋 Projects count changed: $oldCount -> ${newProjects.length}');
        for (final project in newProjects) {
          print('   - ${project.name} (${project.id})');
        }
      }
      
      _projects = newProjects;
      _error = null;
      
      print('🔄 Calling notifyListeners()... (current projects: ${_projects.length})');
      notifyListeners();
      print('✅ notifyListeners() called');
    } catch (e) {
      _error = e.toString();
      print('❌ Error loading projects: $e');
      notifyListeners();
    }
  }

  Future<Project?> importProject(String zipFilePath) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final project = await ProjectService.importFromZip(zipFilePath);
      await loadProjects();
      return project;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return null;
    }
  }

  Future<bool> deleteProject(String id) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      await ProjectService.deleteProject(id);
      await loadProjects();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateProjectName(String id, String newName) async {
    try {
      await ProjectService.updateProjectName(id, newName);
      await loadProjects();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateProjectCategory(String id, String? category) async {
    try {
      await ProjectService.updateProjectCategory(id, category);
      await loadProjects();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}

