# VibeLauncher

A Flutter mobile app launcher for HTML projects created with VibeCoding. Supports local import and remote import from development machines via LAN.

## Features

- 📦 Import HTML projects via ZIP files (local and remote)
- 📱 Manage multiple projects
- 🚀 Run projects with seamless fullscreen experience
- 🖼️ Project preview thumbnails
- 🔄 Remote import via LAN (automatic device discovery)
- 💾 Local storage with optional cloud backup (future)
- 🌐 mDNS service discovery for automatic device detection

## Getting Started

### Prerequisites

- Flutter SDK 3.0.0 or higher
- Android Studio / Xcode (for Android/iOS development)
- Android SDK (minimum API 21, target API 34)
- Node.js (for remote import server)

### Installation

1. **Clone the repository**
   ```bash
   git clone <repository-url>
   cd VibeLauncher
   ```

2. **Install Flutter dependencies**
   ```bash
   flutter pub get
   ```

3. **Generate Hive adapters**
   ```bash
   flutter pub run build_runner build --delete-conflicting-outputs
   ```
   This generates `lib/models/project.g.dart`.

4. **Run the app**
   ```bash
   flutter run
   ```

### Remote Import Server Setup

To enable remote import from your development machine:

1. **Navigate to server directory**
   ```bash
   cd server
   ```

2. **Install Node.js dependencies**
   ```bash
   npm install
   ```
   
   If you encounter network issues, use a mirror:
   ```bash
   npm install --registry=https://registry.npmmirror.com
   ```

3. **Start the server**
   ```bash
   npm start
   ```
   
   The server will start at `http://localhost:3000` and display:
   - Server IP address
   - Port number (default 3000)
   - Connection QR code (in terminal)

4. **Access the web interface**
   - Open `http://localhost:3000` (or the displayed IP address) in your browser
   - Drag and drop HTML project files/folders/ZIP files to upload
   - Projects will be automatically pushed to discovered Launcher devices

## Usage

### Local Import

1. Click the "+" button on the home screen
2. Select a ZIP file containing `index.html`
3. The project will be automatically extracted and added to your list

### Remote Import

1. Ensure the upload server is running on your development machine
2. Open VibeLauncher app
3. Click "+" → "Import from Remote Server"
4. Click "Scan" to automatically discover servers on your LAN
5. Select a project from the list to download and import

**Note**: Both devices must be on the same WiFi network.

### Running Projects

- Tap a project card to launch it
- The app automatically starts a local HTTP server
- Projects run in fullscreen WebView mode

### Managing Projects

- Tap the menu button (⋮) on a project card to:
  - Rename the project
  - Delete the project

## Project Structure

```
lib/
├── models/          # Data models (Project, etc.)
├── services/        # Business logic services
│   ├── project_service.dart
│   ├── storage_service.dart
│   ├── server_service.dart
│   ├── receiver_service.dart
│   ├── upload_server_service.dart
│   └── mdns_service.dart
├── providers/       # State management
│   └── project_provider.dart
├── screens/         # App screens
│   ├── home_screen.dart
│   ├── project_viewer.dart
│   ├── import_screen.dart
│   └── remote_import_screen.dart
├── widgets/         # Reusable widgets
│   └── project_card.dart
└── main.dart        # App entry point

server/
├── server.js        # Node.js upload server
├── public/          # Web interface
└── uploads/         # Uploaded files (auto-cleaned after 1 hour)
```

## Architecture Overview

### Remote Import System

The app uses **bidirectional mDNS discovery + automatic push** for seamless remote import:

- **Launcher (Flutter App)**: Broadcasts mDNS service on port 8888, receives file uploads
- **Uploader (Node.js Server)**: Broadcasts mDNS service on port 3000, scans for Launchers, automatically pushes uploaded files

**Workflow**:
1. User uploads file on web interface → Server receives and stores
2. Server automatically discovers Launcher devices via mDNS/IP scan
3. Server pushes file to all discovered Launchers
4. Launcher receives, extracts, and imports the project
5. UI automatically updates (2-second polling)

**Ports**:
- Uploader: 3000 (HTTP server)
- Launcher: 8888 (receive server)

## Troubleshooting

### Android Device Connection

If your device shows `unauthorized`:

1. **Authorize on phone**: Look for "Allow USB debugging" dialog, check "Always allow from this computer"
2. **Enable Developer Options**: 
   - Go to Settings → About Phone
   - Tap "Build Number" 7 times
   - Return to Settings → Developer Options → Enable USB Debugging
3. **Restart ADB**:
   ```bash
   adb kill-server && adb start-server
   ```

### Network Issues (Remote Import)

- Ensure both devices are on the same WiFi network
- Check firewall settings (allow port 3000)
- Try manual IP connection if auto-scan fails
- Verify server is running (check terminal output)

### Build Issues

If you encounter Gradle/build errors:

```bash
flutter clean
cd android
./gradlew clean
cd ..
flutter pub get
flutter run
```

### Import Errors

- Ensure ZIP files contain `index.html` as entry point
- Check that ZIP files are not corrupted
- Verify project files are complete

## Development Status

### ✅ Completed (MVP)

- Project list display
- ZIP file import (local)
- Project deletion
- Basic WebView runtime
- Project renaming
- Remote import via LAN
- Automatic device discovery (mDNS + IP scan)
- Automatic push on upload

### 🔄 In Progress

- Preview thumbnail generation
- Fullscreen experience optimization

### 📋 Planned

- Project categories/tags
- URL download import
- Cloud backup functionality
- QR code scan import
- WebSocket real-time notifications
- Push confirmation and retry mechanism

## Server API

The upload server provides the following endpoints:

- `GET /api/info` - Server information (IP, port)
- `POST /api/upload` - Upload files (multipart/form-data)
- `GET /api/uploads` - List available uploads
- `GET /api/download/:uploadId` - Download specific upload
- `GET /api/launchers` - List discovered Launcher devices

**WebSocket Protocol**: Used for real-time file transfer with progress updates.

## Security Notes

- Server runs only on local network (not exposed to internet)
- Uploaded files auto-delete after 1 hour
- Recommended for development use only

## License

MIT
