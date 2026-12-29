# Claude Code 离线安装、配置与使用

本文适用于无法直接从公网安装软件的 Linux、Windows 和 WSL 环境。

## 1. 下载与安装

### 1.1 下载离线包

[点击下载 Claude Code CLI](https://downloads.example.com)

下载时：

1. 按版本号或更新时间排序，选择标记为 `latest` 或版本号最高的**最新版本**，不要继续使用历史安装包。
2. 根据目标机器选择对应平台：
  - 普通 Intel/AMD Linux：`linux-x64`
  - ARM64 Linux：`linux-arm64`
  - Alpine x86_64：`linux-x64-musl`
  - Windows x64：`win32-x64`
3. 同时下载 `.tar.gz` 安装包和对应的 `.sha256` 校验文件。

无法确认平台时，Linux 可运行 `uname -m`：`x86_64` 选择 `linux-x64`，`aarch64` 选择 `linux-arm64`。

### 1.2 Linux 离线安装

```bash
tar -xzf claude-code-offline-*.tar.gz
cd claude-code-offline-*
./verify-package.sh

# 仅当前用户安装，推荐
./install-offline.sh --user
export PATH="$HOME/.local/bin:$PATH"

claude --version
```



### 1.3 Windows 离线安装

```powershell
tar -xzf claude-code-offline-*-win32-x64.tar.gz
cd claude-code-offline-*-win32-x64
.\verify-package.ps1
.\install-offline.ps1 -User
claude --version
```

离线包只解决安装问题。实际调用模型时，目标机器仍需能够访问十倍程序员大模型网关。

## 2. 配置

Claude Code 需要配置以下用户级文件：

- Linux、macOS、WSL：`~/.claude/settings.json` 和 `~/.claude.json`
- Windows：`%USERPROFILE%\.claude\settings.json` 和 `%USERPROFILE%\.claude.json`



### 2.1 配置十倍程序员大模型网关

获取密钥：访问[大模型网关](https://gateway.example.com)，按页面说明创建 API 密钥。

将以下内容合并到用户级配置文件中。文件已有其他配置时，请勿直接覆盖：

```json
{
  "env": {
    "ANTHROPIC_BASE_URL": "替换为十倍程序员网关的API地址",
    "ANTHROPIC_AUTH_TOKEN": "替换为个人API密钥",
    "API_TIMEOUT_MS": "3000000",
    "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
    "ANTHROPIC_MODEL": "code-ai",
    "ANTHROPIC_SMALL_FAST_MODEL": "code-ai",
    "ANTHROPIC_DEFAULT_SONNET_MODEL": "code-ai",
    "ANTHROPIC_DEFAULT_OPUS_MODEL": "code-ai",
    "ANTHROPIC_DEFAULT_HAIKU_MODEL": "code-ai"
  }
}
```

同时将以下内容合并到 `~/.claude.json`（Windows 为 `%USERPROFILE%\.claude.json`）：

```json
{
  "hasCompletedOnboarding": true
}
```

该配置用于标记初始化已完成，避免首次启动时进入多余引导流程。文件已有其他配置时，只需增加或更新 `hasCompletedOnboarding`，不要覆盖其他内容。

配置文件包含个人密钥。Linux、macOS 或 WSL 用户应限制其访问权限：

```bash
chmod 600 ~/.claude/settings.json ~/.claude.json
```

注意：

- 将 API 地址和密钥占位符替换为大模型网关提供的实际值；模型名称不是 `code-ai` 时也需同步修改。
- API 地址应使用网关提供的完整地址，不要自行添加或重复添加 `/v1`。
- `settings.json` 和 `.claude.json` 均为当前用户配置，不得复制到项目目录或提交到 Git。
- Claude Code VS Code 扩展与 CLI **共用上述配置文件**，无需为扩展单独写一套网关配置。

### 2.2 VS Code 扩展

扩展通过本站下载 `claude-code-vscode-<版本>-<平台>.vsix` 离线安装，前置条件为 VS Code **1.98.0+**。

```bash
code --install-extension ./claude-code-vscode-*-linux-x64.vsix
```

网关配置与 CLI 完全一致：扩展会读取同一份 `~/.claude/settings.json` 和 `~/.claude.json`。若 CLI 已按 2.1 节配置完成，安装扩展后重启 VS Code 即可使用，无需重复配置。

扩展聊天面板可直接使用图形界面；扩展不会把 `claude` 加入系统 PATH。若要在 VS Code 集成终端运行 `claude` 命令，仍需按第 1 节安装 CLI 离线包。

## 3. 基本使用

进入项目目录后启动交互模式：

```bash
cd /path/to/project
claude
```

可以直接在启动时给出任务：

```bash
claude "分析当前项目结构并说明如何运行测试"
claude "修复登录接口的空指针问题，并运行相关测试"
```

常用命令：

```bash
# 只分析和制定方案，不直接修改
claude --permission-mode plan

# 非交互执行，适合脚本
claude -p "总结最近一次提交的变更"

# 继续当前目录最近一次会话
claude --continue

# 选择历史会话恢复
claude --resume

# 临时指定模型
claude --model code-ai
```

交互模式中常用斜杠命令：

- `/help`：查看帮助。
- `/status`：检查模型、账号和连接状态。
- `/config`：查看或修改配置。
- `/model`：切换模型。
- `/permissions`：调整当前会话权限。
- `/compact`：压缩较长的会话上下文。
- `/clear`：清空当前会话。
- `/exit`：退出。



## 4. 推荐工作方式

1. 在项目根目录维护 `CLAUDE.md` 或 `AGENTS.md`，写明构建、测试、目录和安全约束。
2. 先让 Agent 阅读代码并给出计划，再授权修改。
3. 修改后要求运行格式检查、单元测试和构建命令。
4. 提交前使用 `git diff` 人工复核所有改动。
5. 不要在包含生产密钥、个人数据或未脱敏日志的目录中直接启动 Agent。
6. 不建议使用 `--dangerously-skip-permissions`；该选项会跳过权限确认，只能在隔离且可丢弃的环境中使用。



## 5. 常见问题



### `claude: command not found`

确认用户安装目录已加入 `PATH`：

```bash
export PATH="$HOME/.local/bin:$PATH"
```



### 返回 401 或 403

依次检查：

1. API 密钥是否有效、是否已过期。
2. `settings.json` 中的 `ANTHROPIC_AUTH_TOKEN` 是否已填写。
3. API 地址是否正确，是否错误地重复添加 `/v1`。
4. 网关是否允许当前模型名称。



### 请求超时

确认目标机器能访问十倍程序员大模型网关，并检查代理、DNS、证书和防火墙。必要时适当增大 `API_TIMEOUT_MS`，不要通过关闭 TLS 校验规避证书问题。
