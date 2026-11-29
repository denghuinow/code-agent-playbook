# ChatGPT DevSpace与Herdr运行维护

## 适用环境

当前部署采用独立Systemd服务：DevSpace直接运行`devspace serve`，Herdr独立管理持久化终端和Agent会话。MCP仍监听本地TCP 7676，原认证、反向代理及允许访问的工作区根路径保持不变。2026-11-29已在DevSpace 1.1.1、Herdr 0.9.5环境完成切换和只读控制验证。

完整旧方案及原始恢复证据见[历史Pane托管方案](chatgpt-devspace-herdr-legacy.md)。

## 独立运行配置

DevSpace不依赖Herdr是否在线；只有需要持久化终端时才检查Herdr服务。Skill规则不是CLI访问控制，仍须通过服务账户权限和Socket文件权限控制实际访问。

修改既有`/etc/systemd/system/devspace.service`，保留实际部署的认证、环境变量、PATH、监听地址和工作目录。以下仅列出解耦相关配置，不应覆盖其他既有设置。

```ini
[Unit]
Description=DevSpace MCP Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/srv/devspace-workspace
Environment=HERDR_CONFIG_PATH=/root/.config/herdr/config.toml
Environment=HERDR_SOCKET_PATH=/root/.config/herdr/herdr.sock
ExecStart=/usr/local/bin/devspace serve
Restart=always
RestartSec=3
KillMode=control-group
```

移除`Requires=herdr.service`、`PartOf=herdr.service`、Herdr启动顺序依赖和`ExecStartPre=/usr/local/bin/herdr-skill-sync`。原Supervisor及同步脚本保留用于回滚，不参与正常启动。不要将`HERDR_ENV=1`或Pane标识注入独立服务。

### Herdr按需调用

本地Herdr Skill位于`/root/.agents/skills/herdr/SKILL.md`。独立部署使用本地适配版本，允许在用户明确授权、Socket及协议兼容性通过检查的前提下，在Pane外查询工作区、Agent和Pane清单并按明确目标调用CLI。不得依赖焦点、隐式目标或`--current`，不得伪造调用方环境。无明确目标时停止操作并要求用户提供目标。保留原Skill的会话保护和Agent协调规则。

```bash
herdr status server
herdr workspace list
herdr agent list
herdr pane process-info --pane "<已确认的Pane ID>"
```

Herdr升级后使用仓库提供的[Skill同步脚本](../scripts/herdr-skill-sync.sh)，获取本机官方Skill，并应用[独立适配补丁](../patches/herdr-skill-external.patch)。补丁不兼容时保留现有文件，人工审阅新版内容后更新补丁。禁止继续使用旧的无补丁同步器；如启用了旧版`herdr-skill-sync.path`，应先在维护窗口禁用或迁移该监听器，避免覆盖适配版。同步不再作为DevSpace启动前置条件。

```bash
HERDR_BIN=/root/.local/bin/herdr ./scripts/herdr-skill-sync.sh
```

脚本默认更新当前用户的全局Skill；可使用`HERDR_SKILL_DEST`指定测试输出路径。

### 自动化迁移（旧单文件Unit）

[迁移脚本](../scripts/devspace-herdr-decouple.sh)仅支持已审查的root部署、7676端口、无drop-in的旧Supervisor Unit，原MCP未认证请求应返回401。其他配置（尤其是历史方案的drop-in）应先人工整理和审查，不直接套用。确认旧Supervisor退出逻辑使用pidfd并仅停止DevSpace；存在无条件Ctrl+C逻辑时不得执行apply。脚本不会自动停止Herdr，也不会自动关闭Pane。执行前记录各工作区及Agent标识并确认无需保留正在进行的DevSpace短时命令。

在仓库根目录通过独立SSH终端操作，不通过待重启的MCP连接执行apply：

```bash
backup=/root/devspace-decouple-$(date +%Y%m%d-%H%M%S)
./scripts/devspace-herdr-decouple.sh prepare /etc/systemd/system/devspace.service "$backup" /usr/local/bin/devspace
diff -u "$backup/devspace.service.old" "$backup/devspace.service" || test "$?" = 1
# 审查差异、旧Supervisor安全退出及Skill监听器后才执行
DEVSPACE_MIGRATION_CONFIRMED=yes ./scripts/devspace-herdr-decouple.sh apply "$backup"
# 在180秒内完成公开入口、真实认证MCP、原会话及目标Herdr调用验证
DEVSPACE_MCP_VERIFIED=yes ./scripts/devspace-herdr-decouple.sh confirm "$backup"
```

如未确认或切换失败，独立Systemd回滚任务恢复原Unit和Skill。也可在确认前手工执行`./scripts/devspace-herdr-decouple.sh rollback "$backup"`。确认后自动回滚不再执行；需要恢复旧架构时按下文人工回滚。prepare仅生成待审查配置，不修改生产服务；apply必须显式确认。自动化脚本尚未在生产上执行过完整迁移，实际迁移证据来自2026-11-29的独立事务。

### 迁移及验证

1. 备份原服务、Supervisor、Skill；记录Herdr主进程、启动时间及工作区和Agent标识。
2. 在独立Systemd探针中验证外部CLI的Socket兼容性及明确目标的只读调用，使用`systemd-analyze verify`检查新Unit。
3. 设置独立于MCP连接的Systemd回滚计时器，停止原DevSpace Supervisor，确认7676释放后安装新Unit、执行`daemon-reload`并启动DevSpace。不得停止Herdr、关闭Pane或向其他Agent发送Ctrl+C。
4. 验证DevSpace实际MainPID及ControlGroup、端口、公开MCP入口、认证后的真实工作区调用；确认Herdr主进程和原工作区、Agent标识未变化。验证全部通过后解除回滚计时器。

```bash
systemctl show devspace.service -p ExecStart -p MainPID -p ControlGroup -p Requires -p PartOf
systemctl is-active devspace.service herdr.service
ss -lntp 'sport = :7676'
herdr status server
```

未认证请求返回401仅说明入口及认证挑战可达，必须再通过ChatGPT执行实际MCP调用。此次迁移验证了独立进程、真实MCP命令、Herdr外部只读调用、原5个工作区和4个Agent标识均保留；未通过主动重启Herdr或执行长任务来做故障注入测试，也未逐一检查Agent对话历史。

### 回滚

在独立SSH或独立Systemd事务中恢复备份的服务和Skill，先停止独立DevSpace，确认端口释放，再执行`systemctl daemon-reload`及`systemctl start devspace.service`。恢复原Supervisor托管前核实其安全退出逻辑，不结束其他Herdr会话。重新验证MCP调用与原Agent状态；不得为回滚而重启Herdr。

## Herdr升级

在独立SSH终端执行，不在Herdr管理的Pane内执行：

```bash
herdr update --handoff
herdr --version
herdr integration install claude
```

Live Handoff是尽量保留Pane进程的迁移机制，并非所有会话无中断的保证。升级前后记录Agent进程及会话状态。Claude集成更新应依据升级程序提示执行。升级后运行仓库中的Skill同步脚本并检查补丁结果，不恢复旧的自动覆盖规则。

## 历史故障与兼容性

旧Supervisor的Pane占用、pidfd安全停止、Herdr 0.8.2 Socket状态以及长任务PoC等记录，均保留在[历史Pane托管方案](chatgpt-devspace-herdr-legacy.md)。旧方案中的启动、回滚命令不适用于当前架构。


## 调度Claude交互会话

在DevSpace命令执行环境中，经用户明确授权后查询Herdr状态和工作区；需要新工作区时使用`herdr workspace create --cwd /path/to/project --label claude-interactive --no-focus`，从JSON响应取得Pane ID，再使用`herdr agent start claude-interactive --kind claude --pane <pane-id>`。后续使用明确Agent名称调用`herdr agent prompt`、`herdr agent get`及`herdr agent read`。长任务跟踪至完成或blocked；blocked时先读取原因，不擅自批准操作。不得通过焦点或调用者Pane推断目标。2026-11-29已实际验证从独立DevSpace创建Claude会话、提交问题并读取回答。
