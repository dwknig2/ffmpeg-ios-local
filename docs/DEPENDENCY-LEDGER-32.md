# Build 32 dependency record

Build 32 adds no package, binary, framework dependency, entitlement or FFmpeg feature. The complete diagnostic session writer uses Foundation file I/O, CryptoKit SHA-256, UIKit device information and an in-process stored ZIP writer. Core image, media and playback use the already present Apple frameworks. Legacy FFmpeg/FFprobe stay frozen and available only for existing compatibility paths.

LCUT-011 evidence remains independent. Keep the existing inventory, literal, symbol, license and corresponding-source records unchanged. Session diagnostics may report the existing legacy invocation audit, but do not treat that report as new license evidence.

Build 32.11 introduced no dependency changes. Workflow `52072359197` rebuilt the existing pinned FFmpegKitNext package (upstream FFmpeg 9.1; prepared framework SHA-256 `bec7735684c0ca2a0b145b9808f86ecd6e3fb239ca5e8c71f5f98706838827a7`) and passed its package-promotion check. This records automated packaging only and does not close LCUT-011 or change the FFmpeg feature freeze.
