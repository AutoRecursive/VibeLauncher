import 'dart:io';
import 'package:path/path.dart' as path;

class ServerService {
  static HttpServer? _server;
  static int? _currentPort;
  static String? _currentProjectPath;

  /// Start a local HTTP server for a project
  static Future<int> startServer(String projectPath) async {
    // Stop existing server if any
    await stopServer();

    // Find an available port starting from 8080
    int port = 8080;
    while (port < 9000) {
      try {
        _server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
        _currentPort = port;
        _currentProjectPath = projectPath;
        break;
      } catch (e) {
        port++;
        if (port >= 9000) {
          throw Exception('Could not find an available port');
        }
      }
    }

    // Handle requests
    _server!.listen((HttpRequest request) async {
      await _handleRequest(request, projectPath);
    });

    return _currentPort!;
  }

  /// Handle HTTP request
  static Future<void> _handleRequest(
      HttpRequest request, String projectPath) async {
    try {
      // Get requested path
      var requestedPath = request.uri.path;
      if (requestedPath == '/' || requestedPath.isEmpty) {
        requestedPath = '/index.html';
      }

      // Remove leading slash
      if (requestedPath.startsWith('/')) {
        requestedPath = requestedPath.substring(1);
      }

      // Build file path
      final filePath = path.join(projectPath, requestedPath);
      final file = File(filePath);

      // Check if file exists
      if (await file.exists()) {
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

        // Determine content type
        final ext = path.extension(filePath).toLowerCase();
        final contentType = _getContentType(ext);
        request.response.headers.contentType = ContentType.parse(contentType);

        // Read and send file
        final content = await file.readAsBytes();
        request.response.add(content);
        await request.response.close();
      } else {
        // File not found
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      }
    } catch (e) {
      request.response.statusCode = HttpStatus.internalServerError;
      await request.response.close();
    }
  }

  /// Get content type based on file extension
  static String _getContentType(String extension) {
    switch (extension) {
      case '.html':
        return 'text/html; charset=utf-8';
      case '.css':
        return 'text/css; charset=utf-8';
      case '.js':
        return 'application/javascript; charset=utf-8';
      case '.json':
        return 'application/json; charset=utf-8';
      case '.png':
        return 'image/png';
      case '.jpg':
      case '.jpeg':
        return 'image/jpeg';
      case '.gif':
        return 'image/gif';
      case '.svg':
        return 'image/svg+xml';
      case '.ico':
        return 'image/x-icon';
      case '.woff':
        return 'font/woff';
      case '.woff2':
        return 'font/woff2';
      case '.ttf':
        return 'font/ttf';
      case '.eot':
        return 'application/vnd.ms-fontobject';
      default:
        return 'application/octet-stream';
    }
  }

  /// Stop the current server
  static Future<void> stopServer() async {
    if (_server != null) {
      await _server!.close(force: true);
      _server = null;
      _currentPort = null;
      _currentProjectPath = null;
    }
  }

  /// Get current server URL
  static String? getCurrentUrl() {
    if (_currentPort != null && _currentProjectPath != null) {
      return 'http://localhost:$_currentPort/index.html';
    }
    return null;
  }

  /// Check if server is running
  static bool get isRunning => _server != null;
}

