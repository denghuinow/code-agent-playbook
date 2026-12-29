# Cline VS Code 扩展离线安装、配置与使用

本文适用于无法直接从公网安装 VS Code 扩展的内网环境。

## 1. 下载与安装

### 1.1 前置条件

1. 已安装 VS Code，推荐先完成本站 [VS Code 离线安装](https://downloads.example.com)。
2. 如需中文界面，可先安装本站提供的简体中文语言包。

### 1.2 下载离线包

[点击下载 Cline VS Code 扩展](https://downloads.example.com)

下载时：

1. 选择产品 **Cline for VS Code**。
2. 选择标记为 `latest` 或版本号最高的通用包：`vscode-cline-<版本号>-all-all.vsix`。
3. 同时下载对应的 `.sha256` 校验文件。

### 1.3 离线安装

```bash
code --install-extension ./vscode-cline-*-all-all.vsix
```

Windows：

```powershell
code --install-extension .\vscode-cline-*-all-all.vsix
```

安装后若扩展未出现，请重启 VS Code，或从命令面板运行 `Developer: Reload Window`。

## 2. 配置十倍程序员大模型网关

获取密钥：访问[大模型网关](https://gateway.example.com)，按页面说明创建 API 密钥。

打开 Cline 面板，进入 **Settings**，按下图填写：

以下配置表为示例，实际地址及密钥由所在组织提供。

推荐配置如下：

| 配置项 | 推荐值 |
| --- | --- |
| API Provider | `OpenAI Compatible` |
| Base URL | `https://gateway.example.com/v1` |
| OpenAI Compatible API Key | 个人 API 密钥 |
| Model ID | `code-ai` |
| Supports Images | 勾选 |
| Enable R1 messages format | 勾选 |
| Context Window Size | `262144` |
| Max Output Tokens | `-1` |
| Input Price / 1M tokens | `0` |
| Output Price / 1M tokens | `0` |
| Temperature | `0` |

注意：

- API 密钥仅保存在本机，仅用于 Cline 发起请求，不要提交到 Git 仓库。
- Base URL 使用十倍程序员大模型网关提供的完整 OpenAI Compatible 地址；若网关文档已包含 `/v1`，不要重复拼接。
- 模型名称以网关实际配置为准；不是 `code-ai` 时请同步修改。
- 复杂编程任务对模型能力要求较高，可先用简单问答验证连通性，再执行多文件修改。

## 3. 基本使用

1. 在 VS Code 中打开项目目录。
2. 打开 Cline 面板，确认 Settings 中模型配置可用。
3. 在输入框中描述任务，例如：

```text
分析当前项目结构并说明如何运行测试
```

4. 对文件修改、终端命令等高风险操作，先审阅 Cline 的计划或 diff，再确认执行。

## 4. 推荐工作方式

1. 在项目根目录维护 `AGENTS.md`，写明构建、测试、目录和安全约束。
2. 先让 Cline 阅读代码并给出计划，再授权修改。
3. 修改后要求运行格式检查、单元测试和构建命令。
4. 提交前使用 `git diff` 人工复核所有改动。
5. 不要在包含生产密钥、个人数据或未脱敏日志的目录中直接启动 Agent。

## 5. 常见问题

### 扩展安装后找不到 Cline

重启 VS Code，或运行 `Developer: Reload Window`。

### 返回 401 或 403

依次检查：

1. API 密钥是否有效、是否已过期。
2. Base URL 是否正确，是否错误重复添加 `/v1`。
3. 网关是否允许当前模型名称。

### 模型响应异常或格式错误

可尝试：

1. 保持 `Enable R1 messages format` 勾选。
2. 确认十倍程序员大模型网关模型支持 OpenAI Compatible 协议。
3. 适当降低任务复杂度，先验证简单问答再执行多文件修改。

### 请求超时或证书错误

检查是否能访问十倍程序员大模型网关，以及代理、DNS、防火墙和企业 CA 证书配置。不要通过关闭 TLS 校验规避证书问题。
