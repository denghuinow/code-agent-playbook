> **历史部署记录（非当前推荐）**：本页保留Herdr 0.8.2/0.9.5旧Pane托管方案及修复证据。新部署和迁移请使用[独立Systemd方案](../workflows/chatgpt-devspace-herdr.md)。不要直接执行本页的启停、安装或回滚命令。

# ChatGPT + DevSpace + Herdr + Claude 持久化工作流

## 1. 目标

在 Linux 开发机上建立以下调用链：

```text
ChatGPT
  ↓ HTTPS MCP
DevSpace
  ↓ Herdr CLI / local socket
Herdr headless server
  ↓ managed pane
Claude Code
```

实现：

- ChatGPT 通过 DevSpace 读写源码、执行命令。
- DevSpace 自身运行在 Herdr 管理的 pane 中，获得 `HERDR_ENV=1`。
- ChatGPT 可以通过 Herdr 创建 Claude pane、提交长任务并间隔查询状态。
- Herdr 和 DevSpace 由 systemd 开机启动，服务器重启后无需手工打开 Herdr。
- Claude 长任务不依赖单次 MCP 请求持续连接。

## 2. 适用边界

本方案适合单机 Linux 开发环境，Herdr、DevSpace 和 Claude Code 运行在同一用户下。

本次验证环境：

```text
Linux: Debian
Node.js: 22.x
Herdr: 0.8.2
Claude Code: 2.1.246
DevSpace: @waishnav/devspace
```

示例约定：

```text
运行用户: root
项目根目录: /srv/projects
DevSpace: /root/.nvm/versions/node/v22.23.2/bin/devspace
Herdr: /root/.local/bin/herdr
Herdr socket: /root/.config/herdr/herdr.sock
DevSpace 公网地址: https://devspace.example.com
```

实际部署时应替换路径、用户和域名。

## 3. 为什么不能独立启动 DevSpace

Herdr 的 Agent skill 要求调用方位于 Herdr 管理的 pane 中：

```bash
test "${HERDR_ENV:-}" = 1
```

Herdr 会为 pane 内进程注入：

```text
HERDR_ENV=1
HERDR_SOCKET_PATH=...
HERDR_WORKSPACE_ID=...
HERDR_TAB_ID=...
HERDR_PANE_ID=...
```

如果直接由普通 `devspace.service` 启动 DevSpace，DevSpace 不属于任何 Herdr pane，因而不应直接控制当前 Herdr 会话。

另一个常见问题是 systemd 服务未设置 `HOME`：

```text
DevSpace 内 Herdr CLI 查找: /tmp/herdr/herdr.sock
实际 Herdr server socket: /root/.config/herdr/herdr.sock
```

因此本方案采用：

```text
systemd
├── herdr.service
└── devspace.service
      └── supervisor
            └── Herdr pane
                  └── devspace serve
```

## 4. 安装 Claude 集成

Herdr 可以通过终端画面检测 Claude 状态。安装官方集成后，还能记录原生 Claude session ID，并在支持的场景恢复会话。

```bash
herdr integration install claude
herdr integration status
```

### 4.1 Herdr升级（0.9.5恢复案例）


在独立SSH终端执行，不在Herdr管理的Pane内执行：

```bash
herdr update --handoff
herdr --version
herdr integration install claude
```

Live Handoff是尽量保留Pane进程的迁移机制，并非所有会话无中断的保证。升级前后记录Agent进程及会话状态。Claude集成更新应依据升级程序提示执行。

## 5. 配置 Herdr headless 服务

本方案同时把当前 Herdr binary 自带的 Agent Skill 同步到 DevSpace 可以发现的全局 Skill 目录：

```text
Herdr --skill
      ↓ 自动同步
~/.agents/skills/herdr/SKILL.md
      ↓ DevSpace 自动发现
DevSpace MCP
      ↓
ChatGPT
```

这样 ChatGPT 可以通过 DevSpace 获得与当前 Herdr 版本匹配的使用规则，不需要在每次任务中重新执行 `herdr --skill`。

创建 `/etc/systemd/system/herdr.service`：

```ini
[Unit]
Description=Herdr Headless Terminal Server
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=root
WorkingDirectory=/root
Environment=HOME=/root
Environment=XDG_CONFIG_HOME=/root/.config
Environment=HERDR_CONFIG_PATH=/root/.config/herdr/config.toml
Environment=HERDR_SOCKET_PATH=/root/.config/herdr/herdr.sock
Environment=PATH=/root/.local/bin:/root/.nvm/versions/node/v22.23.2/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
ExecStart=/root/.local/bin/herdr server
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
```

`herdr server` 只运行后台服务，不需要保持 Herdr TUI 窗口开启。

**开机恢复注意事项（Herdr 0.8.2 实测）**：`herdr status server` 即使打印 `status: not running`，退出码仍可能为 `0`。不能以该命令的退出码作为运行状态判断，也不能在监督脚本中使用 `if herdr status server; then ...` 决定是否启动服务。推荐如上直接以 `ExecStart=/root/.local/bin/herdr server` 交由 systemd 管理，并验证实际 Socket 与 `status: running`。如果必须保留包装脚本，其最终应通过 `exec /root/.local/bin/herdr server` 启动主进程，而不是循环等待 `status server` 退出失败。

启动验收：

```bash
systemctl is-active herdr.service
herdr status server
ss -xlpn | grep -F '/root/.config/herdr/herdr.sock'
```

要求CLI明确报告 `status: running`，且Socket由 `herdr` 监听；仅看到systemd的 `active (running)` 不代表Herdr已就绪。

### 5.1 创建 Herdr Skill 同步器

创建 `/usr/local/bin/herdr-skill-sync`：

```bash
#!/usr/bin/env bash
set -euo pipefail

HERDR_BIN="/root/.local/bin/herdr"
DEST_DIR="/root/.agents/skills/herdr"
DEST_FILE="${DEST_DIR}/SKILL.md"
TMP_FILE="$(mktemp)"
trap 'rm -f "$TMP_FILE"' EXIT

mkdir -p "$DEST_DIR"
"$HERDR_BIN" --skill >"$TMP_FILE"

if [[ ! -s "$TMP_FILE" ]]; then
    echo "ERROR: herdr --skill produced empty output" >&2
    exit 1
fi

mv -f "$TMP_FILE" "$DEST_FILE"
chmod 0644 "$DEST_FILE"
trap - EXIT
```

赋予执行权限：

```bash
chmod 0755 /usr/local/bin/herdr-skill-sync
```

同步器使用 Herdr binary 的绝对路径，并通过临时文件原子更新 `SKILL.md`。不要直接依赖 systemd 的默认 `PATH`。

### 5.2 Herdr 更新后自动刷新 Skill

创建 `/etc/systemd/system/herdr-skill-sync.service`：

```ini
[Unit]
Description=Refresh global Herdr agent skill

[Service]
Type=oneshot
ExecStart=/usr/local/bin/herdr-skill-sync
```

创建 `/etc/systemd/system/herdr-skill-sync.path`：

```ini
[Unit]
Description=Watch Herdr binary and refresh global agent skill

[Path]
PathChanged=/root/.local/bin/herdr
Unit=herdr-skill-sync.service

[Install]
WantedBy=multi-user.target
```

这样 `/root/.local/bin/herdr` 更新后，会自动重新生成全局 Skill。

### 5.3 DevSpace 启动前保证 Skill 已存在

创建 `/etc/systemd/system/devspace.service.d/skill-sync.conf`：

```ini
[Service]
ExecStartPre=/usr/local/bin/herdr-skill-sync
```

这层保证即使 path unit 尚未触发，DevSpace 每次启动前也会得到与当前 Herdr binary 一致的 `~/.agents/skills/herdr/SKILL.md`。

## 6. 创建 DevSpace pane 监督器

Herdr 0.9.5升级恢复案例使用JSON结构化进程检测和pidfd安全停止。以下示例基于实际恢复脚本，保留0.8.2的Socket及状态文本检查，并将部署路径参数化为示例环境。要求Python 3.9+及Linux pidfd支持；安装前验证实际Python API：

```bash
python3 -c 'import os, signal; assert hasattr(os, "pidfd_open") and hasattr(signal, "pidfd_send_signal")'
```

创建 `/usr/local/libexec/devspace-herdr-supervisor`：

```bash
#!/usr/bin/env bash
set -u

HERDR_BIN=/root/.local/bin/herdr
DEVSPACE_BIN=/root/.nvm/versions/node/v22.23.2/bin/devspace
export DEVSPACE_BIN
PROJECT_ROOT=/srv/projects
PUBLIC_BASE_URL=https://devspace.example.com
STATE_DIR=/var/lib/devspace-herdr
PANE_STATE=${STATE_DIR}/pane-id

export HOME=/root
export XDG_CONFIG_HOME=/root/.config
export HERDR_CONFIG_PATH=/root/.config/herdr/config.toml
export HERDR_SOCKET_PATH=/root/.config/herdr/herdr.sock
export PATH=/root/.nvm/versions/node/v22.23.2/bin:/root/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

mkdir -p "$STATE_DIR"
pane_id=""

log() {
    printf '%s devspace-herdr: %s\n' "$(date -Is)" "$*"
}

pane_state() {
    local info

    info="$("$HERDR_BIN" pane process-info \
        --pane "$pane_id" 2>/dev/null)" || {
        echo unknown
        return
    }

    printf '%s\n' "$info" | python3 -c '
import json, os, sys

try:
    p = json.load(sys.stdin)["result"]["process_info"]
    processes = p["foreground_processes"]
    shell_pid = p["shell_pid"]
    target = os.path.realpath(os.environ["DEVSPACE_BIN"])

    def is_devspace(proc):
        argv = proc.get("argv", [])
        for i, arg in enumerate(argv[:2]):
            if (
                os.path.isabs(arg)
                and os.path.realpath(arg) == target
                and argv[i+1:i+2] == ["serve"]
            ):
                return True
        return False

    if any(is_devspace(x) for x in processes):
        print("devspace")
    elif (
        len(processes) == 1
        and processes[0].get("pid") == shell_pid
        and processes[0].get("name") in
            ("bash", "sh", "zsh", "fish", "dash")
    ):
        print("idle")
    elif processes and all(
        x.get("pid") != shell_pid for x in processes
    ):
        print("busy")
    else:
        print("unknown")
except Exception:
    print("unknown")
'
}

ensure_pane() {
    if [[ -z "$pane_id" && -s "$PANE_STATE" ]]; then
        IFS= read -r pane_id < "$PANE_STATE"
    fi

    if [[ -n "$pane_id" ]] &&
       "$HERDR_BIN" pane get "$pane_id" >/dev/null 2>&1; then
        return 0
    fi

    pane_id=""
    create_pane
}

create_pane() {
    local created new_id

    created="$("$HERDR_BIN" workspace create \
        --cwd "$PROJECT_ROOT" \
        --label devspace-mcp \
        --env HOME=/root \
        --env XDG_CONFIG_HOME=/root/.config \
        --env PATH="$PATH" \
        --no-focus)" || return 1

    new_id="$(printf '%s\n' "$created" | python3 -c '
import json, sys
r = json.load(sys.stdin)["result"]
print(r["root_pane"]["pane_id"])
')" || {
        log "unable to parse created pane"
        return 1
    }

    [[ -n "$new_id" ]] || return 1

    printf '%s\n' "$new_id" > "${PANE_STATE}.tmp"
    mv -f "${PANE_STATE}.tmp" "$PANE_STATE"

    pane_id="$new_id"
    log "created dedicated pane $pane_id"
    sleep 3
}

port_in_use() {
    ss -H -lnt 'sport = :7676' | grep -q .
}

stop_devspace() {
    trap - TERM INT

    # Do not send Ctrl+C to a pane.
    # Stop only an identified DevSpace process.
    if [[ -n "$pane_id" ]]; then
        local info

        info="$("$HERDR_BIN" pane process-info \
            --pane "$pane_id" 2>/dev/null || true)"

        printf '%s\n' "$info" | python3 -c '
import json, os, signal, sys

try:
    p = json.load(sys.stdin)["result"]["process_info"]
    target = os.path.realpath(os.environ["DEVSPACE_BIN"])

    for proc in p["foreground_processes"]:
        pid = int(proc["pid"])
        fd = os.pidfd_open(pid)

        try:
            with open(f"/proc/{pid}/cmdline", "rb") as f:
                argv = [
                    os.fsdecode(x)
                    for x in f.read().split(b"\0") if x
                ]

            matched = any(
                os.path.isabs(arg)
                and os.path.realpath(arg) == target
                and argv[i+1:i+2] == ["serve"]
                for i, arg in enumerate(argv[:2])
            )

            if matched:
                signal.pidfd_send_signal(fd, signal.SIGTERM)
                print(f"Stopped DevSpace PID {pid}")
        finally:
            os.close(fd)
except Exception as e:
    print(f"Safe stop skipped: {e}", file=sys.stderr)
' || true
    fi

    log "stopped"
    exit 0
}

trap stop_devspace TERM INT

server_ready() {
    [[ -S "$HERDR_SOCKET_PATH" ]] &&
        "$HERDR_BIN" status server 2>/dev/null | grep -qx "status: running"
}

until server_ready; do
    sleep 1
done

while true; do
    if ! server_ready; then
        pane_id=""
        sleep 3
        continue
    fi

    if ! ensure_pane; then
        sleep 5
        continue
    fi

    state="$(pane_state)"

    case "$state" in
        devspace)
            # Existing DevSpace process: do not start another.
            ;;

        idle)
            if port_in_use; then
                log "port 7676 already in use; start skipped"
            else
                log "starting DevSpace in pane $pane_id"

                "$HERDR_BIN" pane run "$pane_id" \
                    "cd $PROJECT_ROOT && env DEVSPACE_TRUST_PROXY=1 DEVSPACE_PUBLIC_BASE_URL=$PUBLIC_BASE_URL DEVSPACE_TOOL_MODE=full DEVSPACE_ALLOWED_ROOTS=${DEVSPACE_ALLOWED_ROOTS:-/srv/projects} PATH=$PATH $DEVSPACE_BIN serve" \
                    >/dev/null || log "pane run failed"

                sleep 5
            fi
            ;;

        busy)
            if port_in_use; then
                log "port 7676 already in use; allocation skipped"
            else
                log "pane $pane_id occupied; preserving existing session"

                create_pane || log "new pane allocation failed"
                sleep 5
            fi
            ;;

        *)
            log "pane $pane_id state unknown; no action taken"
            ;;
    esac

    sleep 3 &
    wait $!
done
```

赋予执行权限：

```bash
chmod 0755 /usr/local/libexec/devspace-herdr-supervisor
```

监督器职责：

- 检查Herdr Socket和明确的运行状态，结构化识别DevSpace、空闲Shell、其他进程和未知状态。
- 保存专用Pane ID；被其他进程占用且7676未监听时创建新Pane，保留旧会话。
- 未知状态或端口冲突时不接管；仅在空闲Shell启动DevSpace。
- 停止时通过pidfd绑定进程并复核命令行，仅向DevSpace发送SIGTERM，不向Pane发送Ctrl+C。

现有脚本迁移前必须阅读第14节安全切换说明，不能直接重启仍含无条件Ctrl+C退出逻辑的旧Supervisor。

## 7. 修改 DevSpace systemd 服务

保留原有 `devspace.service`，并把 DevSpace 允许访问的根目录配置在基础 service 中。例如需要允许访问整个 root 用户目录时：

```ini
Environment=DEVSPACE_ALLOWED_ROOTS=/root
```

监督器读取Systemd环境中的 `DEVSPACE_ALLOWED_ROOTS` 并显式传给Pane内启动命令；未配置时默认示例项目目录 `/srv/projects`。避免在多个位置硬编码不同授权范围。

需要注意：Herdr workspace/pane 可以被复用，systemd service 的环境变量不一定会出现在已经存在的 pane 进程中。因此还应确认 DevSpace 持久配置中的 `allowedRoots` 与目标值一致：

```bash
devspace config get
devspace doctor
```

本次实测最终均显示：

```text
Allowed roots: /root
```

并且 DevSpace 可以直接 `open_workspace("/root")`，说明 `/root` 已实际生效。

然后增加 Herdr drop-in：

`/etc/systemd/system/devspace.service.d/herdr.conf`

```ini
[Unit]
Requires=herdr.service
After=herdr.service network-online.target
PartOf=herdr.service

[Service]
ExecStart=
ExecStart=/usr/local/libexec/devspace-herdr-supervisor
WorkingDirectory=/srv/projects
Environment=HOME=/root
Environment=XDG_CONFIG_HOME=/root/.config
Environment=HERDR_CONFIG_PATH=/root/.config/herdr/config.toml
Environment=HERDR_SOCKET_PATH=/root/.config/herdr/herdr.sock
Restart=always
RestartSec=3
KillMode=process
TimeoutStopSec=15
```

关键关系：

- `Requires`：DevSpace 依赖 Herdr。
- `After`：Herdr 先启动。
- `PartOf`：重启 Herdr 时联动重启 DevSpace。
- 清空原 `ExecStart`，改由监督器启动 pane 内的 DevSpace。

## 8. 启用服务

先检查配置：

```bash
bash -n /usr/local/libexec/devspace-herdr-supervisor
systemd-analyze verify \
  /etc/systemd/system/herdr.service \
  /etc/systemd/system/devspace.service
```

然后启用（若为旧Supervisor迁移，先执行第14节安全切换流程）：

```bash
systemctl daemon-reload
systemctl enable herdr.service herdr-skill-sync.path devspace.service
systemctl start herdr.service
systemctl start herdr-skill-sync.path
systemctl restart devspace.service
```

如果已有手工启动的 Herdr server 占用同一个 socket，应先确认其中没有重要任务，再执行：

```bash
export HOME=/root
export HERDR_SOCKET_PATH=/root/.config/herdr/herdr.sock
herdr server stop
systemctl start herdr.service
systemctl restart devspace.service
```

风险：`herdr server stop` 会终止当前 Herdr server 管理的 pane 和进程。执行前必须确认没有正在运行的 Agent、构建或测试。

如果当前操作本身来自 DevSpace，重启会中断当前 MCP 请求。可以通过独立 SSH 终端执行，或使用 transient systemd unit 延迟切换：

```bash
systemd-run \
  --unit=herdr-devspace-migrate \
  --on-active=5s \
  /bin/bash -lc '
    systemctl stop devspace.service
    export HOME=/root
    export HERDR_SOCKET_PATH=/root/.config/herdr/herdr.sock
    herdr server stop || true
    systemctl start herdr.service
    systemctl start devspace.service
  '
```

## 9. 验证自动启动链

### 9.1 服务状态

```bash
systemctl is-enabled herdr.service herdr-skill-sync.path devspace.service
systemctl is-active herdr.service herdr-skill-sync.path devspace.service
```

预期：

```text
enabled
enabled
active
active
```

### 9.2 DevSpace 的 Herdr 环境

通过 ChatGPT 调用 DevSpace shell：

```bash
env | grep '^HERDR_' | sort
```

至少应出现：

```text
HERDR_ENV=1
HERDR_PANE_ID=...
HERDR_SOCKET_PATH=/root/.config/herdr/herdr.sock
HERDR_TAB_ID=...
HERDR_WORKSPACE_ID=...
```

### 9.3 Herdr Skill

确认当前 Herdr Skill 已同步，并与当前 binary 输出一致：

```bash
test -s /root/.agents/skills/herdr/SKILL.md
cmp -s <(/root/.local/bin/herdr --skill) /root/.agents/skills/herdr/SKILL.md
systemctl is-active herdr-skill-sync.path
```

DevSpace 打开任意没有项目级 Herdr Skill 的工作区后，应自动发现：

```text
herdr
  path: ~/.agents/skills/herdr/SKILL.md
```

本次实测在新的 `WiFiRelay` 工作区中自动发现成功。

### 9.4 DevSpace Allowed Roots

```bash
devspace doctor | grep 'Allowed roots'
devspace config get
```

预期：

```text
Allowed roots: /root
```

还应直接尝试通过 DevSpace 打开 `/root` 工作区。只检查 systemd unit 中的环境变量不够，因为复用的 Herdr pane 可能没有继承最新 systemd 环境。

### 9.5 进程归属

```bash
ps -eo pid,ppid,stat,args |
  grep -E '[h]erdr server|[d]evspace serve|[d]evspace-herdr-supervisor'
```

DevSpace 的父进程链应落在 Herdr server 管理的 pane shell 下，而不是直接由 systemd 启动。

### 9.6 重启恢复

仅在已确认无重要运行任务的维护窗口执行；重启Herdr可能终止Pane进程。

```bash
systemctl restart herdr.service
```

等待数秒后重新连接 DevSpace，再检查：

```bash
systemctl is-active herdr.service devspace.service
test "${HERDR_ENV:-}" = 1
herdr status server
```

## 10. 调度 Claude 长任务

先确认当前 DevSpace 确实位于 Herdr 中：

```bash
test "${HERDR_ENV:-}" = 1
herdr pane current --current
```

查看布局并创建相邻 pane：

```bash
herdr pane layout --pane "$HERDR_PANE_ID"

split="$(herdr pane split \
  --current \
  --direction right \
  --cwd "$PWD" \
  --no-focus)"

printf '%s\n' "$split"
```

从响应的 `.result.pane.pane_id` 取得 pane ID，然后启动 Claude：

```bash
herdr agent start worker \
  --kind claude \
  --pane <pane-id> \
  --timeout 90000
```

提交任务时不要使用 `--wait` 占住一次 MCP 请求：

```bash
herdr agent prompt worker \
  "执行任务；不要提前返回，完成后输出明确的完成标记。"
```

之后由 ChatGPT 间隔查询：

```bash
herdr agent get worker
herdr agent read worker --source detection --lines 50
```

完成后获取输出：

```bash
herdr agent get worker
herdr agent read worker --source visible --lines 100
```

状态含义：

- `idle`：Agent 可接收任务，或任务已经完成并回到输入界面。
- `working`：Agent 正在执行。
- `blocked`：Agent 等待审批或用户输入。
- `unknown`：Herdr 无法可靠识别状态，不能视为完成。

## 11. 推荐提示词

Herdr 在这套方案中不是用来替代 DevSpace，而是作为 **持久化终端和 Agent 会话管理层**。

日常源码操作优先直接使用 DevSpace；当任务需要独立运行、耗时较长，或者需要启动 Claude 持续执行并在之后查询状态时，再使用 Herdr。

推荐分工：

```text
ChatGPT
 │
 ├── DevSpace
 │     ├── Read / Grep
 │     ├── Edit / Write
 │     ├── git diff
 │     └── 短时 shell / build / test
 │
 └── Herdr
       └── 独立持久化 pane
             └── Claude
                   ├── 长时间构建 / 测试
                   ├── SSH
                   ├── iperf
                   ├── 持续监控
                   └── 长时间验收
```

将下面内容中的工作区路径替换为实际项目路径后，可直接发送给 ChatGPT：

```text
使用 DevSpace + Herdr 完成工作。

工作区：
`/path/to/project`

工具使用规则：

- 使用 DevSpace：
  - 读取、搜索和修改源码
  - 查看 diff
  - 执行短时 shell、构建和快速验证
  - 能直接通过 DevSpace 完成的短任务，不要启动 Herdr Agent

- 使用 Herdr：
  - Herdr 用于管理独立、持久化的终端 pane 和 Claude Agent 会话
  - 当任务耗时较长、不适合占用一次 MCP 请求，或需要 SSH、iperf、持续监控、长时间测试和验收时，通过 Herdr 启动 Claude 执行
  - 使用 Herdr 时遵循 DevSpace 提供的 Herdr Skill；如果 `HERDR_ENV=1` 不成立，停止调用 Herdr 并说明原因
  - 长任务启动后不要阻塞等待，通过 Herdr 持续跟踪到完成或 blocked 状态
  - 若状态为 blocked，先读取阻塞原因，不要擅自批准高风险操作

根据 Claude 的测试或验收结果，继续通过 DevSpace 修改代码，需要时再通过 Herdr 让 Claude 复测，直到完成目标。

不要只给操作建议；必须实际执行。
```

核心判断原则：**短任务直接 DevSpace；需要独立持续运行的长任务，才使用 Herdr。**

## 12. 120 秒 PoC 实测

任务要求 Claude 执行：

```bash
start_epoch=$(date +%s)
start_iso=$(date -Is)
sleep 120
end_epoch=$(date +%s)
end_iso=$(date -Is)
elapsed=$((end_epoch - start_epoch))
```

ChatGPT 在任务期间多次调用 `herdr agent get`，状态变化为：

```text
提交后约 18 秒: working
提交后约 60 秒: working
提交后约 101 秒: working
任务结束后: idle
```

Claude 最终输出：

```text
POC_120S_COMPLETE
start_epoch=1788442109
end_epoch=1788442229
elapsed=120
start=2026-09-03T21:28:29+08:00
end=2026-09-03T21:30:29+08:00
```

结论：

- 长任务不会受单次 DevSpace MCP 请求时长限制。
- ChatGPT 可以在不同请求中持续查询同一 Claude Agent。
- Herdr 能正确识别 `working → idle` 状态变化。
- 任务实际耗时为 120 秒，没有提前结束。

## 13. root 用户限制

Claude Code 2.1.246 在 root 下会拒绝：

```bash
claude --dangerously-skip-permissions
```

错误：

```text
--dangerously-skip-permissions cannot be used with root/sudo privileges for security reasons
```

因此 root 环境不能直接宣称为 trusted Worker。本次 PoC 使用 Claude 的 `auto` 权限模式：

```bash
claude --permission-mode auto
```

Herdr 能正常识别 Claude，实际主机配置任务也可在该模式下执行。遇到 Claude 自身判定需要交互确认的操作时，仍应按 `blocked` 状态处理。

推荐选择：

1. 使用普通服务账户运行 Herdr、DevSpace 和 Claude。
2. 使用 Claude 正常权限模式，并通过 Herdr 的 `blocked` 状态处理审批。
3. 只有当环境确实运行在受控沙箱中时，才使用与沙箱相关的绕过配置。

不要仅为跳过审批而伪造沙箱环境。

## 14. 常见问题

### Herdr 进程存在，但 CLI 报 server not running

现象：

```text
status: not running
socket: /tmp/herdr/herdr.sock
```

检查：

```bash
env | grep -E '^(HOME|XDG_CONFIG_HOME|HERDR_)='
ss -xlpn | grep herdr
```

修复：为 systemd 服务显式设置 `HOME`、`XDG_CONFIG_HOME`、`HERDR_CONFIG_PATH` 和 `HERDR_SOCKET_PATH`。

### `agent start` 超时

检查实际 pane：

```bash
herdr pane process-info --pane <pane-id>
herdr pane read <pane-id> --source detection --lines 80
```

不要把启动参数错误误判为 Herdr 检测故障。本次实测中，root 用户使用 `--dangerously-skip-permissions` 后 Claude 立即退出，表面上表现为启动超时。

### Agent 工作时无法读取较长历史

Herdr 可能返回：

```text
agent_not_idle
```

任务运行中使用：

```bash
herdr agent read worker --source detection --lines 50
```

任务回到 `idle` 后再读取更多历史。

### 重启后故障：Herdr服务显示active，但Socket不存在

现象：`devspace.service`反复报告 `server_not_running`，而 `herdr.service`显示 `active (running)`，主进程却是包装脚本中的 `bash` / `sleep`。

已验证原因：Herdr 0.8.2的 `herdr status server` 输出 `status: not running` 时仍返回退出码 `0`，导致依赖退出码的Herdr监督脚本持续等待、从未执行 `herdr server`。

检查：

```bash
systemctl status herdr.service -l --no-pager
systemctl cat herdr.service
herdr status server
ss -xlpn | grep herdr
```

修复：先备份已有监督脚本，确认没有其他真实Herdr实例后，按照第5节使用systemd直接执行 `herdr server`；如果要保留已有脚本，则移除基于 `status server` 退出码的死循环，最终执行 `exec /root/.local/bin/herdr server`。修改后只重启Herdr与DevSpace服务，并按第9节验证。不要直接删除Socket或终止已有Claude任务。

### 重启或升级后故障：DevSpace Pane长期显示busy

历史0.8.2案例为空闲Shell返回 `/bin/sh` 而旧脚本只识别 `/bin/bash`；0.9.5案例则是原Pane确实被恢复的Claude占用。两者均应使用第6节结构化检测，不再使用grep匹配进程JSON。

### 现象与检查

Systemd显示active，但Supervisor持续输出`pane ... is busy; waiting`，没有DevSpace进程，7676未监听。

```bash
systemctl status devspace.service --no-pager -l
journalctl -u devspace.service -n 30 --no-pager
pane_id=$(cat /var/lib/devspace-herdr/pane-id)
herdr pane process-info --pane "$pane_id"
herdr pane read "$pane_id" --lines 30
pgrep -af '[d]evspace serve'
ss -lntp | grep ':7676'
```

Herdr 0.9.5的`pane read`使用位置参数；`pane process-info`使用`--pane`。实际命令语法以本机CLI帮助为准。

### 根因与修复要求

2026-11-26升级后，原专用Pane的前台进程为恢复的Claude会话。旧Supervisor仅检查Pane是否存在，并在忙碌时无限等待；旧退出函数无条件向Pane发送Ctrl+C，可能中断其他Agent。

Supervisor位于`/usr/local/libexec/devspace-herdr-supervisor`，Pane状态位于`/var/lib/devspace-herdr/pane-id`。修复实现应满足：

- 解析`pane process-info`的JSON字段`result.process_info.foreground_processes`及`shell_pid`，区分DevSpace、空闲Shell、其他前台进程和未知状态；识别实际参数`node /usr/local/bin/devspace serve`。
- 前台为其他进程且7676未被占用时，保留原Pane，使用`workspace create --no-focus`创建独立工作区，解析`result.root_pane.pane_id`并原子更新状态文件。
- 仅在空闲Shell中启动DevSpace。状态未知或端口已占用时不接管，不发送输入，不结束其他进程。
- 停止时使用Linux pidfd绑定目标进程，并再次读取`/proc/<pid>/cmdline`确认DevSpace入口及`serve`参数后发送SIGTERM；不再向Pane发送Ctrl+C。要求Python提供`os.pidfd_open`及`signal.pidfd_send_signal`。
- 端口监听只是启动验证，不能代替MCP调用验证，也不能证明持续健康。

### 安装与切换注意事项

先备份原脚本，对新脚本执行`bash -n`并检查Python pidfd能力，再以原子替换方式安装。若旧Supervisor仍具有无条件Ctrl+C退出逻辑，不能直接执行普通restart或stop。确认其MainPID确为旧Supervisor且Systemd采用`Restart=always`、`KillMode=process`后，才可在获准的维护窗口执行一次性切换：

```bash
systemctl kill --kill-who=main --signal=SIGKILL devspace.service
```

该命令仅针对旧Supervisor主进程，用于绕过不安全的退出函数；不得用于Herdr Server或Agent。Systemd会记录一次signal失败并自动重启。不要将此命令作为日常重启方式。

### 验证与回滚

检查新专用Pane、DevSpace进程、7676监听、原Agent进程与会话状态，再通过ChatGPT发起实际MCP工作区调用。不得仅以Systemd active作为成功标准。

本次案例中，旧Pane中的Claude PID保持不变，新Pane成功启动DevSpace并恢复7676监听；ChatGPT工作区调用及命令执行恢复。未进行主动停止、重复升级、端口冲突或未知状态的故障注入测试，也未验证所有Agent会话内容的连续性。

如需回滚，先评估备份脚本的退出风险与Pane归属，不能直接恢复旧脚本后重启。优先保留安全退出逻辑并修复具体问题；不要为恢复MCP而重启Herdr或结束现有Agent。

### 故障恢复验收

按顺序确认：Herdr报告 `status: running`；Socket正常监听；DevSpace Pane前台进程为 `devspace serve`；本机MCP端口监听；ChatGPT可通过公网MCP实际调用 `open_workspace` 并读取工作区。仅凭systemd显示active不足以判断端到端恢复。服务恢复后还应在维护窗口验证一次服务器重启自动恢复。

## 15. 回滚

回滚会中断当前 DevSpace 与 Herdr 任务，应先确认没有正在执行的 Agent、构建或测试。

```bash
systemctl stop devspace.service herdr.service herdr-skill-sync.path
systemctl disable herdr.service herdr-skill-sync.path
rm -f /etc/systemd/system/devspace.service.d/herdr.conf
rm -f /etc/systemd/system/devspace.service.d/skill-sync.conf
rm -f /etc/systemd/system/herdr.service
rm -f /etc/systemd/system/herdr-skill-sync.service
rm -f /etc/systemd/system/herdr-skill-sync.path
rm -f /usr/local/bin/herdr-skill-sync
rm -f /usr/local/libexec/devspace-herdr-supervisor
rm -rf /root/.agents/skills/herdr
systemctl daemon-reload
systemctl restart devspace.service
```

回滚后，DevSpace 恢复使用原 `devspace.service` 中的直接 `ExecStart`，不再具备 `HERDR_ENV=1`，也不能按 Herdr Agent skill 控制当前会话。
