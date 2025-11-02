import 'dart:io';
import 'dart:convert';
import 'package:flutter/scheduler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';
import 'project_service.dart';
import '../providers/project_provider.dart';

class ReceiverService {
  static HttpServer? _server;
  static int? _currentPort;
  static const int _defaultPort = 8888;
  
  // Callback to notify when a project is received
  static Function(String projectId)? onProjectReceived;

  /// Start HTTP server to receive files from uploader
  static Future<int> startServer() async {
    if (_server != null) {
      print('🔄 Receiver server already running on port $_currentPort');
      return _currentPort!;
    }

    // Find available port starting from default
    int port = _defaultPort;
    while (port < _defaultPort + 100) {
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
        _currentPort = port;
        print('🎧 Receiver server started on port $port');
        break;
      } catch (e) {
        port++;
        if (port >= _defaultPort + 100) {
          throw Exception('Could not find an available port');
        }
      }
    }

    // Handle requests
    _server!.listen((HttpRequest request) async {
      print('📨 Received request: ${request.method} ${request.uri.path}');
      await _handleRequest(request);
    });

    return _currentPort!;
  }

  /// Handle HTTP request
  static Future<void> _handleRequest(HttpRequest request) async {
    try {
      // Set CORS headers
      request.response.headers.add('Access-Control-Allow-Origin', '*');
      request.response.headers.add('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
      request.response.headers.add('Access-Control-Allow-Headers', 'Content-Type');

      // Handle OPTIONS request
      if (request.method == 'OPTIONS') {
        request.response.statusCode = HttpStatus.ok;
        await request.response.close();
        return;
      }

      // Handle GET request - return device info
      if (request.method == 'GET' && request.uri.path == '/info') {
        final info = {
          'name': 'VibeLauncher',
          'port': _currentPort,
          'version': '1.0.0',
        };
        request.response.headers.contentType = ContentType.json;
        request.response.write(json.encode(info));
        await request.response.close();
        return;
      }

      // Handle health check
      if (request.method == 'GET' && request.uri.path == '/health') {
        request.response.statusCode = HttpStatus.ok;
        request.response.write('OK');
        await request.response.close();
        return;
      }

      // Handle POST request - receive file
      if (request.method == 'POST' && request.uri.path == '/receive') {
        await _handleFileReceive(request);
        return;
      }

      // 404 for other paths
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    } catch (e) {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.write('Error: $e');
      await request.response.close();
    }
  }

  /// Handle file receive - simplified version using raw body
  static Future<void> _handleFileReceive(HttpRequest request) async {
    try {
      print('📦 Received file push from server');
      
      // Get project name from header if available
      String? projectName;
      final projectNameHeader = request.headers.value('x-project-name');
      if (projectNameHeader != null) {
        projectName = Uri.decodeComponent(projectNameHeader);
        print('📝 Project name from header: $projectName');
      } else {
        print('⚠️ No project name header found');
      }

      // Read entire request body
      final bodyBytes = await request.fold<List<int>>(
        <int>[],
        (List<int> previous, List<int> element) => previous..addAll(element),
      );
      
      print('📥 Received ${bodyBytes.length} bytes');

      // For now, save directly as ZIP (server sends ZIP file)
      // In production, you'd parse multipart/form-data properly
      final tempDir = await getTemporaryDirectory();
      final tempFile = File(path.join(tempDir.path, '${const Uuid().v4()}.zip'));
      await tempFile.writeAsBytes(bodyBytes);

      // Import project with provided name
      try {
        final project = await ProjectService.importFromZip(tempFile.path, projectName: projectName);
        
        // Clean up temp file
        await tempFile.delete();

        print('✅ Project received and imported: ${project.name} (${project.id})');
        
        // Notify callback that a project was received
        onProjectReceived?.call(project.id);
        
        // Also directly refresh ProjectProvider if available
        final provider = ProjectProvider.instance;
        if (provider != null) {
          print('🔄 Refreshing ProjectProvider...');
          // Ensure we're on the main thread
          SchedulerBinding.instance.addPostFrameCallback((_) {
            provider.refresh();
          });
        } else {
          print('⚠️ ProjectProvider instance not available');
        }

        // Return success
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.json;
        request.response.write(json.encode({
          'success': true,
          'projectId': project.id,
          'projectName': project.name,
          'message': 'Project imported successfully',
        }));
        await request.response.close();
      } catch (e) {
        // Clean up temp file
        if (await tempFile.exists()) {
          await tempFile.delete();
        }

        request.response.statusCode = HttpStatus.badRequest;
        request.response.headers.contentType = ContentType.json;
        request.response.write(json.encode({
          'success': false,
          'error': e.toString(),
        }));
        await request.response.close();
      }
    } catch (e) {
      request.response.statusCode = HttpStatus.internalServerError;
      request.response.headers.contentType = ContentType.json;
      request.response.write(json.encode({
        'success': false,
        'error': e.toString(),
      }));
      await request.response.close();
    }
  }

  /// Stop the server
  static Future<void> stopServer() async {
    if (_server != null) {
      await _server!.close(force: true);
      _server = null;
      _currentPort = null;
    }
  }

  /// Get current server port
  static int? get currentPort => _currentPort;

  /// Check if server is running
  static bool get isRunning => _server != null;
}
