---
name: mochi-workflow
description: >-
  Mochi 项目的构建、打包、重启与本地验证工作流。
  当用户要求“打包”、“重启软件”、“重启打包”、“编译网关”或需要验证应用改动时使用此技能。
---

# Mochi 开发与重启工作流

本技能提供 Mochi 客户端与网关的完整构建、打包、热重启与测试流程。

## 1. 核心构建与重启一键命令

当用户要求“重启软件”或“重启打包”时，按顺序执行以下链式命令：

```bash
# 1. 杀死正在运行的实例与遗留 Gateway 进程
pkill -x Mochi 2>/dev/null || true
pkill -f "Mochi.app/Contents/Resources/gateway/dist/index.cjs" 2>/dev/null || true
sleep 0.5

# 2. 编译 Gateway 并打包独立 macOS App
cd /Users/huchenrui/roblox && ./scripts/package-app.sh

# 3. 重新拉起应用进行实时预览
open ./build/Mochi.app
```

## 2. 分模块构建与单元测试

### A. Gateway (Node.js / TypeScript)

```bash
cd /Users/huchenrui/roblox/gateway
npm run build
npm test
```

### B. Swift Native 客户端

```bash
cd /Users/huchenrui/roblox
swift build
swift test
```

## 3. 验证检查项

- **端口检查**：检查网关端口 4096 是否正常监听：`lsof -i :4096`。
- **日志排查**：若应用未能正常启动，检查控制台输出或 `~/.config/mochi/` 目录下的配置及日志文件。
- **Token 优化建议**：对于常规 git / grep / cargo 等命令，优先使用 `rtk` 前缀。
