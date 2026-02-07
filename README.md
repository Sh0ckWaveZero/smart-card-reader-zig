# Thai ID Card Reader (Zig + Web)

![Project Banner](assets/banner.png)

A high-performance, real-time Smart Card Reader service for Thai National ID cards. Built with **Zig** for the low-level PCSC interaction and a **modern Web UI** for data visualization.

## 🚀 Features

- **Real-time Reading**: Automatically detects card insertion and broadcasts data over WebSockets.
- **Thai ID Optimized**: Handles TIS-620 string decoding and multi-chunk photo retrieval.
- **T=0 Protocol Support**: Includes handling for `61 XX` status words common in older Thai ID cards.
- **Modern Web UI**: A glassmorphism-style dashboard with real-time status and formatted data display.
- **Cross-Platform**: Supports macOS (PCSC Framework) and Windows (WinSCard).
- **Resilient**: Automatic retry logic if the system smart card service is temporarily unavailable.

## 🛠 Tech Stack

- **Core**: Zig 0.15.2 (Fast, safe, and low-level)
- **Networking**: [websocket.zig](https://github.com/karlseguin/websocket.zig)
- **Frontend**: HTML5, CSS3 (Vanilla), JavaScript (ES6)
- **Protocol**: PCSC (Personal Computer/Smart Card)

## 📋 Prerequisites

- **Zig 0.15.x**: Ensure you have the Zig compiler installed.
- **Smart Card Reader**: A USB/Built-in CCID smart card reader.

## 📦 Installation & Build

1. **Clone the repository**:
   ```bash
   git clone <repository-url>
   cd smart-card-reader-zig
   ```

2. **Build the service**:
   ```bash
   zig build
   ```

3. **Run the service**:
   ```bash
   ./zig-out/bin/smart-card-reader-zig
   ```

## 🌐 Web Interface

Simply open `web/index.html` in your browser while the service is running. It will automatically connect to `ws://localhost:8182`.

- **Real-time CID Formatting**: Formats `1409900599394` as `1-4099-00599-39-4`.
- **Photo Rendering**: Automatically converts and displays the high-resolution identity photo.
- **Clean Data**: Strips raw card delimiters (`#`) for a professional look.

## 🔧 Windows Specifics

The project includes a `build.zig` that automatically switches to `winscard.lib` on Windows. Make sure your environment can link to system libraries.

## 📂 Project Structure

- `src/main.zig`: WebSocket server and polling loop.
- `src/scard.zig`: PCSC API wrapper (cross-platform).
- `src/thai_id.zig`: Thai ID specific APDU commands and data extraction.
- `src/utils.zig`: Encoding and helper utilities.
- `web/`: Contains the frontend assets (`index.html`, `style.css`, `script.js`).


## 📄 License

MIT
