const express = require('express');
const http = require('http');
const WebSocket = require('ws');
const multer = require('multer');
const archiver = require('archiver');
const fs = require('fs');
const path = require('path');
const qrcode = require('qrcode');
const { Bonjour } = require('bonjour-service');
const ip = require('ip');
const axios = require('axios');
const FormData = require('form-data');

const app = express();
const server = http.createServer(app);
const wss = new WebSocket.Server({ server });

const PORT = 3000;
const UPLOAD_DIR = path.join(__dirname, 'uploads');
const TEMP_DIR = path.join(__dirname, 'temp');

// Ensure directories exist
[UPLOAD_DIR, TEMP_DIR].forEach(dir => {
  if (!fs.existsSync(dir)) {
    fs.mkdirSync(dir, { recursive: true });
  }
});

// Configure multer for file uploads
const storage = multer.diskStorage({
  destination: (req, file, cb) => {
    cb(null, TEMP_DIR);
  },
  filename: (req, file, cb) => {
    cb(null, `${Date.now()}-${file.originalname}`);
  }
});

const upload = multer({ storage });

// Store active uploads
const activeUploads = new Map();

// Store discovered Launchers
const discoveredLaunchers = new Map();
let launcherBrowser = null;

// Generate 4-digit code for server identification
function generateServerCode() {
  return Math.floor(1000 + Math.random() * 9000).toString();
}

const SERVER_CODE = generateServerCode();
console.log(`\n🎯 Server Code: ${SERVER_CODE}\n`);

// CORS middleware
app.use((req, res, next) => {
  res.header('Access-Control-Allow-Origin', '*');
  res.header('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.header('Access-Control-Allow-Headers', 'Content-Type');
  next();
});

app.use(express.json());
app.use(express.static(path.join(__dirname, 'public')));

// Serve upload page
app.get('/', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'index.html'));
});

// Get server info
app.get('/api/info', (req, res) => {
  const localIP = ip.address();
  res.json({
    ip: localIP,
    port: PORT,
    url: `http://${localIP}:${PORT}`,
    code: SERVER_CODE
  });
});

// Handle file/folder upload
app.post('/api/upload', upload.array('files'), async (req, res) => {
  try {
    if (!req.files || req.files.length === 0) {
      return res.status(400).json({ error: 'No files uploaded' });
    }

    const uploadId = `upload-${Date.now()}`;
    const uploadDir = path.join(UPLOAD_DIR, uploadId);
    fs.mkdirSync(uploadDir, { recursive: true });

    // Process uploaded files
    const files = req.files;
    let hasIndexHtml = false;
    let onlyIndexHtml = false;

    // Check if only index.html is uploaded
    if (files.length === 1) {
      const fileName = files[0].originalname.toLowerCase();
      if (fileName === 'index.html' || fileName.endsWith('/index.html')) {
        onlyIndexHtml = true;
        hasIndexHtml = true;
      }
    }

    for (const file of files) {
      const filePath = path.join(uploadDir, file.originalname);
      
      // Check if it's a directory (from folder upload)
      if (file.originalname.includes('/')) {
        const dirPath = path.dirname(filePath);
        fs.mkdirSync(dirPath, { recursive: true });
      }

      fs.renameSync(file.path, filePath);

      // Check for index.html
      if (file.originalname.toLowerCase().endsWith('index.html') || 
          file.originalname.toLowerCase().includes('index.html')) {
        hasIndexHtml = true;
      }
    }

    // If no index.html found, check subdirectories
    if (!hasIndexHtml) {
      const findIndexHtml = (dir) => {
        const items = fs.readdirSync(dir);
        for (const item of items) {
          const fullPath = path.join(dir, item);
          const stat = fs.statSync(fullPath);
          if (stat.isDirectory()) {
            if (findIndexHtml(fullPath)) return true;
          } else if (item.toLowerCase() === 'index.html') {
            return true;
          }
        }
        return false;
      };
      hasIndexHtml = findIndexHtml(uploadDir);
      
      // Check if only index.html exists
      if (hasIndexHtml) {
        const items = fs.readdirSync(uploadDir);
        const filesOnly = items.filter(item => {
          const fullPath = path.join(uploadDir, item);
          return fs.statSync(fullPath).isFile();
        });
        if (filesOnly.length === 1 && filesOnly[0].toLowerCase() === 'index.html') {
          onlyIndexHtml = true;
        }
      }
    }

    // If only index.html, return special response asking for project name
    if (onlyIndexHtml && !req.body.projectName) {
      return res.json({
        success: false,
        needsProjectName: true,
        message: 'Please enter a project name'
      });
    }

    // Create ZIP if needed
    let zipPath = null;
    if (files.length > 1 || fs.statSync(uploadDir).isDirectory()) {
      zipPath = path.join(UPLOAD_DIR, `${uploadId}.zip`);
      await createZip(uploadDir, zipPath);
    } else {
      // Single file, rename to zip if needed
      const firstFile = files[0];
      if (!firstFile.originalname.toLowerCase().endsWith('.zip')) {
        zipPath = path.join(UPLOAD_DIR, `${uploadId}.zip`);
        await createZip(uploadDir, zipPath);
      } else {
        zipPath = path.join(uploadDir, firstFile.originalname);
      }
    }

    // Use provided project name if available, otherwise use file name
    const projectName = req.body.projectName || files[0].originalname;
    
    const uploadInfo = {
      id: uploadId,
      name: projectName,
      size: fs.statSync(zipPath).size,
      path: zipPath,
      hasIndexHtml,
      createdAt: new Date().toISOString()
    };

    activeUploads.set(uploadId, uploadInfo);

    // Auto-push to discovered Launchers
    await pushToLaunchers(uploadId, zipPath, files[0].originalname);

    res.json({
      success: true,
      uploadId,
      hasIndexHtml,
      message: hasIndexHtml 
        ? 'Upload successful' 
        : 'Warning: No index.html found. Project may not work correctly.'
    });
  } catch (error) {
    console.error('Upload error:', error);
    res.status(500).json({ error: error.message });
  }
});

// Get list of available uploads
app.get('/api/uploads', (req, res) => {
  const uploads = Array.from(activeUploads.values()).map(upload => ({
    id: upload.id,
    name: upload.name,
    size: upload.size,
    hasIndexHtml: upload.hasIndexHtml,
    createdAt: upload.createdAt
  }));
  res.json(uploads);
});

// Get list of discovered Launchers
app.get('/api/launchers', (req, res) => {
  const launchers = Array.from(discoveredLaunchers.values()).map(launcher => ({
    ip: launcher.ip,
    port: launcher.port,
    name: launcher.name,
    discoveredAt: launcher.discoveredAt
  }));
  res.json(launchers);
});

// Download upload
app.get('/api/download/:uploadId', (req, res) => {
  const uploadId = req.params.uploadId;
  const upload = activeUploads.get(uploadId);

  if (!upload) {
    return res.status(404).json({ error: 'Upload not found' });
  }

  res.download(upload.path, `${upload.name}.zip`, (err) => {
    if (err) {
      console.error('Download error:', err);
      res.status(500).json({ error: 'Download failed' });
    }
  });
});

// WebSocket connection for real-time transfer
wss.on('connection', (ws, req) => {
  console.log('WebSocket client connected');

  ws.on('message', async (message) => {
    try {
      const data = JSON.parse(message);
      
      if (data.type === 'request-download') {
        const uploadId = data.uploadId;
        const upload = activeUploads.get(uploadId);

        if (!upload) {
          ws.send(JSON.stringify({
            type: 'error',
            message: 'Upload not found'
          }));
          return;
        }

        // Send file via WebSocket
        const fileBuffer = fs.readFileSync(upload.path);
        const chunkSize = 64 * 1024; // 64KB chunks
        
        ws.send(JSON.stringify({
          type: 'download-start',
          uploadId,
          fileName: upload.name,
          fileSize: fileBuffer.length,
          chunkSize
        }));

        // Send file in chunks
        for (let i = 0; i < fileBuffer.length; i += chunkSize) {
          const chunk = fileBuffer.slice(i, i + chunkSize);
          // Send binary data
          ws.send(chunk, { binary: true });
          
          // Send progress update as text
          ws.send(JSON.stringify({
            type: 'download-progress',
            uploadId,
            progress: Math.min(100, ((i + chunkSize) / fileBuffer.length) * 100),
            bytesTransferred: Math.min(i + chunkSize, fileBuffer.length),
            totalBytes: fileBuffer.length
          }), { binary: false });

          // Small delay to prevent overwhelming
          await new Promise(resolve => setTimeout(resolve, 10));
        }

        ws.send(JSON.stringify({
          type: 'download-complete',
          uploadId
        }));
      }
    } catch (error) {
      console.error('WebSocket error:', error);
      ws.send(JSON.stringify({
        type: 'error',
        message: error.message
      }));
    }
  });

  ws.on('close', () => {
    console.log('WebSocket client disconnected');
  });
});

// Helper function to create ZIP
function createZip(sourceDir, outputPath) {
  return new Promise((resolve, reject) => {
    const output = fs.createWriteStream(outputPath);
    const archive = archiver('zip', { zlib: { level: 9 } });

    output.on('close', () => resolve());
    archive.on('error', (err) => reject(err));

    archive.pipe(output);
    archive.directory(sourceDir, false);
    archive.finalize();
  });
}

// Cleanup old uploads (older than 1 hour)
setInterval(() => {
  const oneHourAgo = Date.now() - 60 * 60 * 1000;
  for (const [id, upload] of activeUploads.entries()) {
    const createdAt = new Date(upload.createdAt).getTime();
    if (createdAt < oneHourAgo) {
      // Delete file
      try {
        fs.unlinkSync(upload.path);
      } catch (e) {
        console.error('Error deleting file:', e);
      }
      activeUploads.delete(id);
    }
  }
}, 10 * 60 * 1000); // Run every 10 minutes

// Start server
server.listen(PORT, () => {
  const localIP = ip.address();
  console.log(`\n🚀 VibeLauncher Upload Server`);
  console.log(`📡 Server running at http://${localIP}:${PORT}`);
  console.log(`🌐 Access from browser: http://localhost:${PORT}`);
  console.log(`📱 Connect from app using IP: ${localIP}:${PORT}\n`);

  // Advertise service via mDNS
  bonjourInstance = new Bonjour();
  bonjourInstance.publish({
    name: 'VibeLauncher Upload Server',
    type: 'http',
    port: PORT
  });

  // Discover Launcher devices via mDNS
  launcherBrowser = bonjourInstance.find({ type: 'vibelauncher' }, (service) => {
    if (service.name === 'VibeLauncher') {
      const launcherIP = service.referer?.address || service.host;
      const launcherPort = service.port || 8888;
      const launcherKey = `${launcherIP}:${launcherPort}`;
      
      if (!discoveredLaunchers.has(launcherKey)) {
        discoveredLaunchers.set(launcherKey, {
          ip: launcherIP,
          port: launcherPort,
          name: service.name,
          discoveredAt: new Date()
        });
        console.log(`📱 Discovered Launcher: ${launcherIP}:${launcherPort}`);
      }
    }
  });

  // Also scan network for Launchers (fallback)
  console.log('\n🔍 Starting initial Launcher scan...');
  scanForLaunchers();
  
  // Start periodic scanning every 5 seconds
  console.log('🔄 Starting periodic Launcher discovery (every 5 seconds)...\n');
  setInterval(() => {
    scanForLaunchers();
  }, 5000);

  // Generate QR code
  const connectUrl = `vibelauncher://${localIP}:${PORT}`;
  qrcode.toString(connectUrl, { type: 'terminal' }, (err, qr) => {
    if (!err) {
      console.log('📱 Scan QR code to connect:\n');
      console.log(qr);
      console.log(`Or enter manually: ${localIP}:${PORT}\n`);
    }
  });
});

// Scan for Launchers on local network
async function scanForLaunchers() {
  const localIP = ip.address();
  console.log(`🔍 Scanning for Launchers on network (local IP: ${localIP})...`);
  
  // Get all network interfaces and their IPs
  const os = require('os');
  const networkInterfaces = os.networkInterfaces();
  const allIPs = [];
  
  for (const name of Object.keys(networkInterfaces)) {
    for (const iface of networkInterfaces[name]) {
      if (iface.family === 'IPv4' && !iface.internal) {
        allIPs.push(iface.address);
      }
    }
  }
  
  console.log(`🔍 Found ${allIPs.length} network interface(s): ${allIPs.join(', ')}`);
  
  // Collect all network prefixes to scan
  const networkPrefixes = new Set();
  
  for (const ipAddr of allIPs) {
    const parts = ipAddr.split('.');
    if (parts.length === 4) {
      const prefix = `${parts[0]}.${parts[1]}.${parts[2]}`;
      networkPrefixes.add(prefix);
    }
  }
  
  console.log(`🔍 Will scan ${networkPrefixes.size} network(s): ${Array.from(networkPrefixes).join(', ')}`);
  
  // Scan each network prefix
  for (const networkPrefix of networkPrefixes) {
    console.log(`\n🔍 Scanning ${networkPrefix}.x...`);
    
    // Check common gateway IPs first (.0.1, .1.1)
    const gatewayIPs = [
      `${networkPrefix}.0.1`,
      `${networkPrefix}.1.1`,
    ];
    
    console.log(`   Checking gateway IPs: ${gatewayIPs.join(', ')}`);
    for (const gatewayIP of gatewayIPs) {
      await checkLauncher(gatewayIP, 8888).catch(() => {});
    }
    
    // Scan range 1-100 (parallel for speed)
    console.log(`   Scanning ${networkPrefix}.1-100...`);
    const scanPromises = [];
    for (let i = 1; i <= 100; i++) {
      const testIP = `${networkPrefix}.${i}`;
      scanPromises.push(checkLauncher(testIP, 8888).catch(() => {}));
    }
    
    // Wait for scans to complete (with timeout)
    await Promise.all(scanPromises.map(p => 
      Promise.race([
        p,
        new Promise(resolve => setTimeout(resolve, 1500)) // 1.5s timeout per IP
      ])
    ));
  }
  
  console.log(`\n✅ Scan complete. Found ${discoveredLaunchers.size} Launcher(s)`);
  if (discoveredLaunchers.size > 0) {
    console.log(`📱 Discovered Launchers:`);
    for (const [key, launcher] of discoveredLaunchers.entries()) {
      console.log(`   - ${launcher.ip}:${launcher.port}`);
    }
  }
}

// Check if Launcher exists at IP:port
async function checkLauncher(ip, port) {
  try {
    const url = `http://${ip}:${port}/info`;
    const response = await axios.get(url, {
      timeout: 500
    });
    
    if (response.data && response.data.name === 'VibeLauncher') {
      const launcherKey = `${ip}:${port}`;
      if (!discoveredLaunchers.has(launcherKey)) {
        discoveredLaunchers.set(launcherKey, {
          ip: ip,
          port: port,
          name: 'VibeLauncher',
          discoveredAt: new Date()
        });
        console.log(`   ✅ Discovered Launcher: ${ip}:${port}`);
        console.log(`   Total Launchers: ${discoveredLaunchers.size}`);
      }
    } else {
      // Not a VibeLauncher, ignore
    }
  } catch (e) {
    // Launcher not found or not responding, ignore (reduce noise)
  }
}

// Push file to all discovered Launchers
async function pushToLaunchers(uploadId, filePath, fileName) {
  if (discoveredLaunchers.size === 0) {
    console.log('⚠️  No Launchers discovered, skipping auto-push');
    return;
  }

  // Get project name from upload info
  const upload = activeUploads.get(uploadId);
  const projectName = upload ? upload.name : fileName;

  console.log(`\n📤 Pushing to ${discoveredLaunchers.size} Launcher(s)...`);

  for (const [key, launcher] of discoveredLaunchers.entries()) {
    try {
      // Read file as buffer
      const fileBuffer = fs.readFileSync(filePath);
      
      // Send file directly as binary with project name in header
      const response = await axios.post(
        `http://${launcher.ip}:${launcher.port}/receive`,
        fileBuffer,
        {
          headers: {
            'Content-Type': 'application/zip',
            'Content-Length': fileBuffer.length.toString(),
            'X-Project-Name': encodeURIComponent(projectName) // Pass project name in header
          },
          timeout: 30000,
          maxContentLength: Infinity,
          maxBodyLength: Infinity
        }
      );

      if (response.data.success) {
        console.log(`✅ Pushed to Launcher ${key}: ${response.data.projectName}`);
      } else {
        console.log(`❌ Failed to push to Launcher ${key}: ${response.data.error}`);
      }
    } catch (e) {
      console.log(`❌ Error pushing to Launcher ${key}: ${e.message}`);
    }
  }
}

// Graceful shutdown
let bonjourInstance = null;
process.on('SIGINT', () => {
  console.log('\nShutting down server...');
  if (launcherBrowser) {
    launcherBrowser.stop();
  }
  if (bonjourInstance) {
    bonjourInstance.unpublishAll(() => {
      bonjourInstance.destroy();
      server.close(() => {
        process.exit(0);
      });
    });
  } else {
    server.close(() => {
      process.exit(0);
    });
  }
});

