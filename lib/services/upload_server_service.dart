import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class UploadServerService {
  static const String _defaultPort = '3000';
  
  final Dio _dio = Dio();
  WebSocketChannel? _wsChannel;
  StreamSubscription? _wsSubscription;

  /// Scan for available servers on local network
  /// Returns list of server IPs
  static Future<List<String>> scanServers() async {
    print('Starting server scan...');
    // Get local network IP
    final localIP = await _getLocalIP();
    if (localIP == null) {
      print('No local IP found, cannot scan');
      return [];
    }

    // Extract network prefix (e.g., 192.168.1.x)
    final parts = localIP.split('.');
    if (parts.length != 4) {
      print('Invalid IP format: $localIP');
      return [];
    }

    final networkPrefix = '${parts[0]}.${parts[1]}.${parts[2]}';
    print('Scanning network: $networkPrefix.x');
    final List<String> foundServers = [];

    // Scan common IPs in the network (limit to reasonable range for speed)
    // Scan from .1 to .100, also check .0.1 (common gateway)
    final futures = <Future>[];
    
    // Check common gateway IPs first (.0.1, .1.1)
    final gatewayIPs = [
      '${parts[0]}.${parts[1]}.0.1',
      '${parts[0]}.${parts[1]}.1.1',
    ];
    
    for (final gatewayIP in gatewayIPs) {
      futures.add(_checkServer(gatewayIP, _defaultPort).then((found) {
        if (found) {
          print('Found server at gateway IP: $gatewayIP');
          foundServers.add(gatewayIP);
        }
      }).catchError((e) {
        // Ignore errors
      }));
    }
    
    // Then scan normal range
    for (int i = 1; i <= 100; i++) {
      final ip = '$networkPrefix.$i';
      futures.add(_checkServer(ip, _defaultPort).then((found) {
        if (found) {
          print('Found server at: $ip');
          foundServers.add(ip);
        }
      }).catchError((e) {
        // Ignore errors
      }));
    }

    // Wait with timeout
    try {
      await Future.wait(futures, eagerError: false).timeout(
        const Duration(seconds: 10),
        onTimeout: () {
          print('Scan timeout after 10 seconds');
          return <void>[];
        },
      );
    } catch (e) {
      print('Scan error: $e');
    }

    print('Scan complete. Found ${foundServers.length} server(s)');
    return foundServers;
  }

  /// Check if server exists at given IP
  static Future<bool> _checkServer(String ip, String port) async {
    try {
      final dio = Dio();
      dio.options.connectTimeout = const Duration(milliseconds: 500);
      dio.options.receiveTimeout = const Duration(milliseconds: 500);
      
      final response = await dio.get('http://$ip:$port/api/info');
      if (response.statusCode == 200 && response.data != null) {
        // Verify it's actually a VibeLauncher server
        final data = response.data;
        if (data is Map && (data.containsKey('port') || data.containsKey('code'))) {
          return true;
        }
      }
      return false;
    } catch (e) {
      // Timeout or connection error - not a server
      return false;
    }
  }

  /// Get local IP address
  static Future<String?> _getLocalIP() async {
    try {
      for (var interface in await NetworkInterface.list()) {
        for (var addr in interface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
            final ip = addr.address;
            // Accept any non-loopback IPv4 address
            print('Found local IP: $ip');
            return ip;
          }
        }
      }
    } catch (e) {
      print('Error getting local IP: $e');
    }
    print('No local IP found');
    return null;
  }

  /// Connect to server
  Future<Map<String, dynamic>?> connect(String ip, {String port = _defaultPort}) async {
    try {
      final response = await _dio.get('http://$ip:$port/api/info');
      if (response.statusCode == 200) {
        return response.data;
      }
    } catch (e) {
      print('Error connecting to server: $e');
      return null;
    }
    return null;
  }

  /// Get list of available uploads
  Future<List<Map<String, dynamic>>> getUploads(String ip, {String port = _defaultPort}) async {
    try {
      final response = await _dio.get('http://$ip:$port/api/uploads');
      if (response.statusCode == 200) {
        return List<Map<String, dynamic>>.from(response.data);
      }
    } catch (e) {
      print('Error getting uploads: $e');
    }
    return [];
  }

  /// Download file via WebSocket with progress callback
  Future<File?> downloadFile(
    String ip,
    String uploadId,
    String savePath,
    String port,
    Function(int bytesTransferred, int totalBytes)? onProgress,
  ) async {
    try {
      // Connect WebSocket
      final wsUrl = 'ws://$ip:$port';
      _wsChannel = WebSocketChannel.connect(Uri.parse(wsUrl));

      final completer = Completer<File?>();
      final file = File(savePath);
      final sink = file.openWrite();

      int totalBytes = 0;
      int bytesReceived = 0;
      bool isReceivingFile = false;

      _wsSubscription = _wsChannel!.stream.listen(
        (message) async {
          try {
            // WebSocket messages: Uint8List for binary, String for text
            if (message is Uint8List) {
              // Binary data (file chunk)
              if (isReceivingFile) {
                sink.add(message);
                bytesReceived += message.length;
                onProgress?.call(bytesReceived, totalBytes);
              }
            } else if (message is String) {
              // JSON message
              try {
                final data = json.decode(message) as Map<String, dynamic>;
                
                switch (data['type'] as String?) {
                  case 'download-start':
                    totalBytes = data['fileSize'] as int;
                    isReceivingFile = true;
                    break;
                    
                  case 'download-progress':
                    // Progress update (optional, we calculate from bytes)
                    break;
                    
                  case 'download-complete':
                    await sink.close();
                    completer.complete(file);
                    await _disconnect();
                    break;
                    
                  case 'error':
                    await sink.close();
                    await file.delete();
                    completer.completeError(Exception(data['message'] as String? ?? 'Unknown error'));
                    await _disconnect();
                    break;
                }
              } catch (e) {
                // Not JSON, ignore
              }
            }
          } catch (e) {
            await sink.close();
            try {
              await file.delete();
            } catch (_) {}
            if (!completer.isCompleted) {
              completer.completeError(e);
            }
            await _disconnect();
          }
        },
        onError: (error) async {
          await sink.close();
          try {
            await file.delete();
          } catch (_) {}
          if (!completer.isCompleted) {
            completer.completeError(error);
          }
          await _disconnect();
        },
      );

      // Request download
      _wsChannel!.sink.add(json.encode({
        'type': 'request-download',
        'uploadId': uploadId,
      }));

      return completer.future;
    } catch (e) {
      await _disconnect();
      rethrow;
    }
  }

  /// Disconnect WebSocket
  Future<void> _disconnect() async {
    await _wsSubscription?.cancel();
    await _wsChannel?.sink.close();
    _wsSubscription = null;
    _wsChannel = null;
  }

  /// Cleanup
  void dispose() {
    _disconnect();
    _dio.close();
  }
}

