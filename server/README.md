# VibeLauncher Upload Server

开发机端的文件上传服务器，支持通过Web界面拖拽上传HTML项目文件。

## 安装

```bash
cd server
npm install
```

## 运行

```bash
npm start
```

服务器将在 `http://localhost:3000` 启动。

## 功能

- 📁 支持拖拽上传文件、文件夹和ZIP压缩包
- 🌐 Web界面，访问 `http://localhost:3000`
- 📱 自动生成连接信息（IP和端口）
- 🔄 WebSocket实时文件传输
- 🔍 mDNS服务发现（自动广播服务）
- 🧹 自动清理过期文件（1小时后）

## API接口

### GET `/api/info`
获取服务器信息（IP、端口等）

### POST `/api/upload`
上传文件（multipart/form-data）

### GET `/api/uploads`
获取所有可用的上传文件列表

### GET `/api/download/:uploadId`
下载指定的上传文件

## WebSocket协议

### 客户端 -> 服务器
```json
{
  "type": "request-download",
  "uploadId": "upload-1234567890"
}
```

### 服务器 -> 客户端
- `download-start`: 下载开始
- `download-progress`: 下载进度
- `download-complete`: 下载完成
- `error`: 错误信息

## 注意事项

- 确保开发机和手机在同一局域网
- 防火墙可能阻止连接，需要允许端口3000
- 上传的文件会在1小时后自动清理

