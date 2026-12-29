# Codex CLI 离线安装、配置与使用

本文适用于无法直接从公网安装软件的 Linux 内网环境。

## 1. 下载与安装

### 1.1 下载离线包

[点击下载 Codex CLI](https://downloads.example.com)

下载时：

1. 按版本号或更新时间排序，选择标记为 `latest` 或版本号最高的**最新版本**，不要继续使用历史安装包。
2. Linux 通用离线包通常同时包含 x86_64 和 ARM64 资产，文件名类似 `codex-cli-offline-<版本号>-linux-all.tar.gz`。
3. 如果下载平台分别提供架构包，可运行 `uname -m` 确认：`x86_64` 选择 x86_64 包，`aarch64` 或 `arm64` 选择 ARM64 包。
4. 同时下载内部平台提供的 SHA256 校验文件。

### 1.2 内网机器离线安装

```bash
tar -xzf codex-cli-offline-*.tar.gz
cd codex-cli-offline-*

./verify-assets.sh

# 默认安装到 /usr/local/bin
./install-offline.sh

# 无 sudo 权限时安装到用户目录
INSTALL_DIR="$HOME/.local/bin" ./install-offline.sh --no-sudo
export PATH="$HOME/.local/bin:$PATH"

codex --version
```

离线包只解决安装问题。实际调用模型时，目标机器仍需能够访问十倍程序员大模型网关。

## 2. 配置

Codex 用户级配置文件为：

- Linux、macOS、WSL：`~/.codex/config.toml`
- Windows：`%USERPROFILE%\.codex\config.toml`

### 2.1 配置十倍程序员大模型网关

获取密钥：访问[大模型网关](https://gateway.example.com)，按页面说明创建 API 密钥。

将以下内容合并到用户级配置文件中。文件已有其他配置时，请勿直接覆盖：

```toml
model = "code-ai"
model_provider = "newapi"

[model_providers.newapi]
name = "Software Factory New API"
base_url = "替换为十倍程序员网关的OpenAI兼容API地址"
experimental_bearer_token = "替换为个人API密钥"
wire_api = "responses"
```

配置文件包含个人密钥。Linux、macOS 或 WSL 用户应限制其访问权限：

```bash
chmod 600 ~/.codex/config.toml
```

注意：

- 将 API 地址和密钥占位符替换为大模型网关提供的实际值；模型名称不是 `code-ai` 时也需同步修改。
- API 地址应使用网关提供的完整地址，不要自行添加或重复添加 `/v1`。
- 该配置仅用于当前用户，不得复制到项目目录或提交到 Git。

## 3. 基本使用

进入项目目录后启动交互模式：

```bash
cd /path/to/project
codex
```

也可以直接给出任务：

```bash
codex "分析当前项目结构并说明如何运行测试"
codex "修复登录接口的空指针问题，并运行相关测试"
```

推荐在本地开发中启用工作区写入，并在高风险操作前要求确认：

```bash
codex --sandbox workspace-write --ask-for-approval on-request
```

常用命令：

```bash
# 临时指定模型
codex --model code-ai

# 非交互执行，适合脚本或 CI
codex exec "运行单元测试并总结失败原因"

# 输出逐行 JSON 事件
codex exec --json "检查当前变更是否存在明显问题"

# 恢复最近的非交互任务
codex exec resume --last
```

交互模式中输入 `/` 可查看当前版本支持的命令。常用命令包括：

- `/help`：查看帮助。
- `/status`：查看会话和配置状态。
- `/model`：切换模型。
- `/permissions`：调整审批和文件访问权限。
- `/review`：审查当前代码变更。
- `/compact`：压缩较长的会话上下文。
- `/new`：开始新会话。
- `/resume`：恢复历史会话。

## 4. 推荐工作方式

1. 在项目根目录维护 `AGENTS.md`，写明构建、测试、目录和安全约束。
2. 先让 Agent 阅读代码并给出计划，再授权修改。
3. 默认使用 `workspace-write` 沙箱，不要轻易授予工作区外写权限。
4. 修改后要求运行格式检查、单元测试和构建命令。
5. 提交前使用 `git diff` 人工复核所有改动。
6. 不要在包含生产密钥、个人数据或未脱敏日志的目录中直接启动 Agent。
7. 不要使用 `--dangerously-bypass-approvals-and-sandbox`，除非当前环境是隔离且可随时销毁的专用沙箱。

## 5. 常见问题

### `codex: command not found`

确认 npm 全局可执行目录或用户安装目录已加入 `PATH`：

```bash
npm prefix -g
export PATH="$HOME/.local/bin:$PATH"
```

### 返回 401 或 403

依次检查：

1. `experimental_bearer_token` 是否已替换为个人 API 密钥。
2. API 密钥是否有效、是否已过期。
3. `base_url` 是否正确，是否错误地重复添加 `/v1`。
4. 网关是否允许当前模型名称。

### 返回 404 或接口不兼容

确认十倍程序员大模型网关是否支持当前 `wire_api` 配置（默认 `responses`）。若网关仅提供 `/v1/chat/completions`，需要先由网关管理员启用兼容层或调整配置。

### 请求超时或证书错误

检查是否能访问十倍程序员大模型网关，以及代理、DNS、防火墙和企业 CA 证书配置。不要通过关闭 TLS 校验规避证书问题。
