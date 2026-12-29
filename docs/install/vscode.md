# VS Code 离线安装与扩展

本文适用于无法直接从公网安装 VS Code 及常用扩展的内网环境。

## 1. VS Code 离线安装

### 1.1 下载离线包

[点击下载 VS Code](https://downloads.example.com)

下载时：

1. 选择产品 **VS Code**，优先 `latest`。
2. 按平台选择：
   - 普通 Intel/AMD Linux：`linux-x64`
   - ARM64 Linux：`linux-arm64`
   - Windows x64：`win32-x64`
3. 同时下载 `.tar.gz` 与对应 `.sha256`。

### 1.2 Linux 安装

```bash
tar -xzf vscode-offline-*-linux-x64.tar.gz
cd vscode-offline-*-linux-x64
./verify-assets.sh
./install-offline.sh
export PATH="$HOME/.local/bin:$PATH"
code --version
```

### 1.3 Windows 安装

```powershell
tar -xzf vscode-offline-*-win32-x64.tar.gz
cd vscode-offline-*-win32-x64
.\verify-assets.ps1
.\install-offline.ps1
# 静默安装可加 -Silent
code --version
```

包内保留 Microsoft VS Code 官方发布渠道提供的原始安装资产（Linux 为 `tar.gz`，Windows 为 System Installer `.exe`）。下载脚本会用随官方元数据提供的 SHA256 做校验；安装包本身通过本站内网分发，不依赖公网安装。

## 2. 简体中文语言包

### 2.1 下载与安装

[点击下载简体中文语言包](https://downloads.example.com)

选择产品 **VS Code 简体中文语言包**，下载通用包：

```text
vscode-language-pack-zh-cn-<版本号>-all-all.vsix
```

```bash
code --install-extension ./vscode-language-pack-zh-cn-*-all-all.vsix
```

安装后重启 VS Code。若界面未自动切换为中文，打开命令面板，运行 `Configure Display Language`，选择 `zh-cn` 后再次重启。

该语言包是通用 VSIX，同一文件可用于 Linux、Windows 和 macOS。

## 3. Claude Code VS Code 扩展

Claude Code VS Code 扩展与 Claude Code CLI **共用同一套用户级配置**。

下载产品 **Claude Code for VS Code**，按平台选择 `linux-x64`、`linux-arm64` 或 `win32-x64`：

```bash
code --install-extension ./claude-code-vscode-*-linux-x64.vsix
```

前置条件为 VS Code **1.98.0+**。网关配置、基本使用与常见问题见 [Claude Code 离线安装、配置与使用](claude-code.md)。

## 4. Cline VS Code 扩展

Cline 安装、网关配置与使用见 [Cline VS Code 扩展离线安装、配置与使用](cline.md)。
