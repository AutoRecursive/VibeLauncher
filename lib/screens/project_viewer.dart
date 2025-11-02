import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../models/project.dart';
import '../services/server_service.dart';

class ProjectViewer extends StatefulWidget {
  final Project project;

  const ProjectViewer({super.key, required this.project});

  @override
  State<ProjectViewer> createState() => _ProjectViewerState();
}

class _ProjectViewerState extends State<ProjectViewer> {
  InAppWebViewController? _webViewController;
  int? _serverPort;
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startServer();
  }

  @override
  void dispose() {
    ServerService.stopServer();
    super.dispose();
  }

  Future<void> _startServer() async {
    try {
      final port = await ServerService.startServer(widget.project.path);
      setState(() {
        _serverPort = port;
        _error = null;
      });
    } catch (e) {
      setState(() {
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // Enable immersive mode
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    return PopScope(
      onPopInvoked: (didPop) {
        if (didPop) {
          // Restore system UI when leaving
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
        }
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 64, color: Colors.red),
            const SizedBox(height: 16),
            Text(
              'Error: $_error',
              style: const TextStyle(color: Colors.red),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  _error = null;
                });
                _startServer();
              },
              child: const Text('Retry'),
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
                Navigator.pop(context);
              },
              child: const Text('Go Back'),
            ),
          ],
        ),
      );
    }

    if (_serverPort == null) {
      return const Center(
        child: CircularProgressIndicator(),
      );
    }

    // Use 127.0.0.1 instead of localhost for better Android compatibility
    final url = 'http://127.0.0.1:$_serverPort/index.html';

    return Stack(
      children: [
        InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(url)),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            domStorageEnabled: true,
            databaseEnabled: true,
            useHybridComposition: true,
            // Allow mixed content (HTTP and HTTPS)
            mixedContentMode: MixedContentMode.MIXED_CONTENT_ALWAYS_ALLOW,
            // Hide zoom controls
            displayZoomControls: false,
            // Support for responsive design
            supportZoom: false,
            // Disable context menu
            disableContextMenu: true,
            // Hide scrollbars for cleaner look
            verticalScrollBarEnabled: false,
            horizontalScrollBarEnabled: false,
            // Performance optimizations
            cacheEnabled: true,
            clearCache: false,
            // Allow HTTP content
            allowsInlineMediaPlayback: true,
          ),
          onWebViewCreated: (controller) {
            _webViewController = controller;
          },
          onLoadStart: (controller, url) {
            setState(() {
              _isLoading = true;
            });
          },
          onLoadStop: (controller, url) async {
            setState(() {
              _isLoading = false;
            });
          },
          onReceivedError: (controller, request, error) {
            setState(() {
              _error = error.description;
              _isLoading = false;
            });
          },
        ),
        if (_isLoading)
          Container(
            color: Colors.black,
            child: const Center(
              child: CircularProgressIndicator(),
            ),
          ),
        // Custom back button
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: IconButton(
              icon: const Icon(Icons.arrow_back, color: Colors.white),
              onPressed: () {
                SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
                Navigator.pop(context);
              },
              style: IconButton.styleFrom(
                backgroundColor: Colors.black54,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

