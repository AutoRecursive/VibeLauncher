import 'receiver_service.dart';

class MDnsService {
  static bool _isBroadcasting = false;

  /// Start broadcasting Launcher service via mDNS
  /// Note: multicast_dns package doesn't support service publishing directly
  /// We rely on IP scanning instead for discovery
  static Future<void> startBroadcast() async {
    if (_isBroadcasting) {
      print('📡 mDNS already broadcasting');
      return;
    }

    try {
      // Start receiver server
      print('🚀 Starting receiver server...');
      final port = await ReceiverService.startServer();
      _isBroadcasting = true;

      print('📡 VibeLauncher receiver server started on port $port');
      print('📱 Ready to receive files from Uploader');
      print('🌐 Server listening on http://0.0.0.0:$port');
    } catch (e) {
      print('❌ Error starting receiver server: $e');
      _isBroadcasting = false;
    }
  }

  /// Stop broadcasting
  static Future<void> stopBroadcast() async {
    if (!_isBroadcasting) return;

    try {
      await ReceiverService.stopServer();
      _isBroadcasting = false;
    } catch (e) {
      print('Error stopping receiver server: $e');
    }
  }

  /// Check if broadcasting
  static bool get isBroadcasting => _isBroadcasting;
}
