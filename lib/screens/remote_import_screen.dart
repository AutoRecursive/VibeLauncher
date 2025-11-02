import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../providers/project_provider.dart';
import '../services/upload_server_service.dart';

class RemoteImportScreen extends StatefulWidget {
  const RemoteImportScreen({super.key});

  @override
  State<RemoteImportScreen> createState() => _RemoteImportScreenState();
}

class _RemoteImportScreenState extends State<RemoteImportScreen> {
  final UploadServerService _uploadService = UploadServerService();
  
  bool _isScanning = false;
  bool _isConnecting = false;
  bool _isLoading = false;
  bool _isDownloading = false;
  String? _error;
  String? _serverIP;
  String? _serverPort;
  String? _serverCode;
  List<Map<String, dynamic>> _servers = [];
  List<Map<String, dynamic>> _uploads = [];
  double _downloadProgress = 0.0;
  String? _downloadingFileName;

  @override
  void initState() {
    super.initState();
    // Auto-start scanning when screen opens
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scanServers();
    });
  }

  @override
  void dispose() {
    _uploadService.dispose();
    super.dispose();
  }

  Future<void> _scanServers() async {
    setState(() {
      _isScanning = true;
      _error = null;
      _uploads = [];
      _servers = [];
    });

    try {
      print('Starting server scan...');
      final serverIPs = await UploadServerService.scanServers();
      print('Scan result: ${serverIPs.length} server(s) found');
      
      if (serverIPs.isEmpty) {
        setState(() {
          _error = 'No servers found on local network.\nMake sure:\n1. Server is running\n2. Device and server are on the same WiFi\n3. Firewall allows connections';
          _isScanning = false;
        });
        return;
      }

      // Get server info for each IP
      final List<Map<String, dynamic>> servers = [];
      for (final ip in serverIPs) {
        try {
          final info = await _uploadService.connect(ip);
          if (info != null) {
            // Convert port to String (server may return int)
            final port = info['port'];
            final portStr = port is int ? port.toString() : (port is String ? port : '3000');
            
            // Convert code to String
            final code = info['code'];
            final codeStr = code is String ? code : (code is int ? code.toString() : '----');
            
            servers.add({
              'ip': ip,
              'port': portStr,
              'code': codeStr,
              'url': info['url']?.toString() ?? '',
            });
          }
        } catch (e) {
          // Skip this server
        }
      }

      if (servers.isEmpty) {
        setState(() {
          _error = 'No servers found on local network';
          _isScanning = false;
        });
        return;
      }

      setState(() {
        _servers = servers;
        _isScanning = false;
      });

      // If only one server, connect automatically
      if (servers.length == 1) {
        await _connectToServer(servers.first);
      }
      // If multiple servers, show selection (handled in UI)
    } catch (e) {
      setState(() {
        _error = 'Scan failed: $e';
        _isScanning = false;
      });
    }
  }

  Future<void> _connectToServer(Map<String, dynamic> server) async {
    setState(() {
      _isConnecting = true;
      _error = null;
      _serverIP = server['ip'] as String;
      
      // Safely convert port to String
      final port = server['port'];
      _serverPort = port is int ? port.toString() : (port is String ? port : '3000');
      
      // Safely convert code to String
      final code = server['code'];
      _serverCode = code is String ? code : (code is int ? code.toString() : null);
    });

    try {
      final info = await _uploadService.connect(_serverIP!, port: _serverPort!);
      if (info != null) {
        await _loadUploads();
      } else {
        setState(() {
          _error = 'Failed to connect to server';
          _isConnecting = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Connection error: $e';
        _isConnecting = false;
      });
    }
  }

  Future<void> _loadUploads() async {
    if (_serverIP == null) return;

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final uploads = await _uploadService.getUploads(
        _serverIP!,
        port: _serverPort ?? '3000',
      );
      setState(() {
        _uploads = uploads;
        _isLoading = false;
        _isConnecting = false;
        _isScanning = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Failed to load uploads: $e';
        _isLoading = false;
        _isConnecting = false;
        _isScanning = false;
      });
    }
  }

  Future<void> _downloadAndImport(Map<String, dynamic> upload) async {
    if (_serverIP == null) return;

    setState(() {
      _isDownloading = true;
      _downloadingFileName = upload['name'] as String?;
      _downloadProgress = 0.0;
      _error = null;
    });

    try {
      // Get temp directory
      final tempDir = await getTemporaryDirectory();
      final zipPath = '${tempDir.path}/${upload['id']}.zip';

      // Download file
      final file = await _uploadService.downloadFile(
        _serverIP!,
        upload['id'] as String,
        zipPath,
        _serverPort ?? '3000',
        (bytesTransferred, totalBytes) {
          setState(() {
            _downloadProgress = bytesTransferred / totalBytes;
          });
        },
      );

      if (file != null && await file.exists()) {
        // Import project
        final provider = Provider.of<ProjectProvider>(context, listen: false);
        final project = await provider.importProject(file.path);

        if (mounted) {
          if (project != null) {
            Navigator.pop(context);
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Project imported successfully!'),
                backgroundColor: Colors.green,
              ),
            );
          } else {
            setState(() {
              _error = provider.error ?? 'Failed to import project';
              _isDownloading = false;
            });
          }
        }
      }
    } catch (e) {
      setState(() {
        _error = 'Download failed: $e';
        _isDownloading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Import from Server'),
        actions: [
          if (_servers.isNotEmpty && _serverIP == null)
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: _scanServers,
              tooltip: 'Rescan',
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Server selection (only shown if multiple servers found)
            if (_servers.length > 1 && _serverIP == null) ...[
              const Text(
                'Multiple servers found. Select one:',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 16),
              ..._servers.map((server) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Colors.blue,
                        child: Text(
                          (server['code']?.toString() ?? '----').substring(0, 1),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      title: Text('Code: ${server['code']?.toString() ?? '----'}'),
                      subtitle: Text('${server['ip']}:${server['port']?.toString() ?? '3000'}'),
                      trailing: const Icon(Icons.arrow_forward),
                      onTap: () => _connectToServer(server),
                    ),
                  )),
              const SizedBox(height: 24),
            ],

            // Scanning indicator
            if (_isScanning) ...[
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Column(
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('Scanning for servers...'),
                    ],
                  ),
                ),
              ),
            ],

            // Connected server info
            if (_serverIP != null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, color: Colors.green[700]),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Connected to Server',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Colors.green[700],
                              ),
                            ),
                            if (_serverCode != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Code: $_serverCode',
                                style: TextStyle(
                                  fontSize: 14,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ],
                            Text(
                              '$_serverIP:$_serverPort',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],

            // Error display
            if (_error != null) ...[
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.red[50],
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Colors.red),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
            ],

            // Download progress
            if (_isDownloading) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Text(
                        'Downloading...',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (_downloadingFileName != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          _downloadingFileName!,
                          style: TextStyle(color: Colors.grey[600]),
                        ),
                      ],
                      const SizedBox(height: 16),
                      LinearProgressIndicator(value: _downloadProgress),
                      const SizedBox(height: 8),
                      Text(
                        '${(_downloadProgress * 100).toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],

            // Uploads list
            if (_uploads.isNotEmpty) ...[
              const Text(
                'Available Projects',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              ..._uploads.map((upload) => Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: (upload['hasIndexHtml'] as bool? ?? false)
                                ? Colors.green
                                : Colors.orange,
                        child: Icon(
                          (upload['hasIndexHtml'] as bool? ?? false)
                              ? Icons.check
                              : Icons.warning,
                          color: Colors.white,
                        ),
                      ),
                      title: Text(upload['name'] as String? ?? 'Unknown'),
                      subtitle: Text(
                        _formatFileSize(upload['size'] as int? ?? 0),
                      ),
                      trailing: _isDownloading
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download),
                      onTap: _isDownloading
                          ? null
                          : () => _downloadAndImport(upload),
                    ),
                  )),
            ] else if (_isLoading) ...[
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: CircularProgressIndicator(),
                ),
              ),
            ] else if (_serverIP == null && !_isScanning) ...[
              Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Column(
                    children: [
                      Icon(
                        Icons.cloud_upload,
                        size: 64,
                        color: Colors.grey[400],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No servers found',
                        style: TextStyle(
                          color: Colors.grey[600],
                        ),
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        onPressed: _scanServers,
                        icon: const Icon(Icons.search),
                        label: const Text('Scan Again'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _formatFileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
