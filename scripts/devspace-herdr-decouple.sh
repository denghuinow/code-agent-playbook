#!/usr/bin/env bash
# Prepare a migration from a reviewed, monolithic DevSpace unit.
# No live changes by default; apply only from an independent SSH terminal.
set -euo pipefail
base=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
usage() {
  echo "Usage: $0 prepare UNIT BACKUP_DIR DEVSPACE_BIN"
  echo "       $0 apply BACKUP_DIR"
  echo "       $0 confirm BACKUP_DIR"
  echo "       $0 rollback BACKUP_DIR"
}
mode=${1:-}
shift || true
case "$mode" in
prepare)
  [[ $# == 3 ]] || { usage; exit 2; }
  unit=$1; dir=$2; bin=$3
  [[ "$bin" =~ ^/[a-zA-Z0-9_./-]+$ && -x "$bin" ]] || { echo "Invalid DevSpace executable"; exit 1; }
  [[ "$dir" =~ ^/[a-zA-Z0-9_./-]+$ ]] || exit 1
  umask 077
  mkdir -- "$dir"
  cp -- "$unit" "$dir/devspace.service.old"
  python3 - "$dir" "$bin" <<'PY'
from pathlib import Path
import re, sys
d=Path(sys.argv[1]); bin=sys.argv[2]
s=(d/'devspace.service.old').read_text()
# Refuse unfamiliar unit variants rather than discard unrelated settings.
assert not re.search(r'\\\n',s), 'continued directives need manual review'
section=None; output=[]; starts=0
for line in s.splitlines():
    if line.startswith('['): section=line
    k, sep, v=line.partition('=')
    if section=='[Unit]' and k in ('Requires','PartOf','After','Wants','BindsTo','Requisite'):
        tokens=v.split()
        if 'herdr.service' in tokens:
            tokens.remove('herdr.service')
            if tokens: output.append(k+'='+' '.join(tokens))
            continue
    if section=='[Service]' and k=='ExecStart':
        assert v=='/usr/local/libexec/devspace-herdr-supervisor', 'unexpected ExecStart'
        starts+=1; output.append('ExecStart='+bin+' serve'); continue
    if section=='[Service]' and k=='ExecStartPre' and v=='/usr/local/bin/herdr-skill-sync': continue
    if section=='[Service]' and k=='KillMode':
        assert v=='process', 'unexpected KillMode'
        continue
    if section=='[Service]' and k=='Environment':
        assert not re.search(r'\bHERDR_(ENV|PANE_ID|TAB_ID|WORKSPACE_ID)=',v), 'caller context must not be injected'
    if section=='[Unit]' and line=='Description=DevSpace MCP Server in Herdr':
        line='Description=DevSpace MCP Server'
    output.append(line)
assert starts==1,'expected one legacy ExecStart'
if not any(line.startswith('Wants=') and 'network-online.target' in line.partition('=')[2].split() for line in output):
    output.insert(output.index('[Unit]')+1,'Wants=network-online.target')
i=output.index('[Service]'); output.insert(i+1,'KillMode=control-group')
(d/'devspace.service').write_text('\n'.join(output)+'\n')
PY
  # The staged unit can be reviewed even on a non-production system.
  systemd-analyze verify "$dir/devspace.service"
  echo "Prepared $dir; review diff before applying."
  ;;
apply|confirm|rollback)
  [[ $# == 1 && $EUID == 0 ]] || { usage; exit 2; }
  dir=$1
  [[ "$dir" =~ ^/[a-zA-Z0-9_./-]+$ && -d "$dir" && ! -L "$dir" ]] || exit 1
  [[ $(stat -c %u "$dir") == 0 && $(stat -c %a "$dir") == 700 ]] || { echo "Require root-owned 0700 backup directory"; exit 1; }
  unit=/etc/systemd/system/devspace.service
  timer=devspace-decouple-rollback
  exec 9>"$dir/lock"; flock 9
  case "$mode" in
  apply)
    [[ ${DEVSPACE_MIGRATION_CONFIRMED:-} == yes ]] || { echo "Review safe legacy shutdown and set DEVSPACE_MIGRATION_CONFIRMED=yes from independent SSH"; exit 1; }
    [[ -z $(systemctl show devspace.service -p DropInPaths --value) ]] || { echo "Drop-ins require manual migration"; exit 1; }
    [[ $(systemctl show devspace.service -p FragmentPath --value) == "$unit" ]] || exit 1
    cmp -s "$unit" "$dir/devspace.service.old"
    [[ ! -e "$dir/started" ]] || { echo "Use a fresh backup directory"; exit 1; }
    systemctl is-active --quiet devspace.service
    systemctl is-active --quiet herdr.service
    if systemctl is-active --quiet herdr-skill-sync.path || systemctl is-enabled --quiet herdr-skill-sync.path 2>/dev/null; then
      echo "Legacy Skill watcher must be disabled or migrated separately before apply" >&2; exit 1
    fi
    # Refuse an unknown/unsafe old supervisor. Operator must independently review it.
    [[ -f /usr/local/libexec/devspace-herdr-supervisor ]] &&
      grep -q 'signal.pidfd_send_signal' /usr/local/libexec/devspace-herdr-supervisor ||
      { echo "Legacy supervisor does not meet minimum safe-stop prerequisite" >&2; exit 1; }
    cp -a /usr/local/libexec/devspace-herdr-supervisor "$dir/supervisor.old"
    skill=/root/.agents/skills/herdr/SKILL.md
    [[ -f "$skill" && ! -L "$skill" ]] || { echo "Expected existing root skill"; exit 1; }
    cp -a "$skill" "$dir/skill.old"
    cp "$0" "$dir/migrate.sh"; chmod 700 "$dir/migrate.sh"
    systemctl show herdr.service -p MainPID -p ActiveEnterTimestamp > "$dir/herdr.before"
    [[ $(curl -sS --max-time 5 -o /dev/null -w '%{http_code}' http://127.0.0.1:7676/mcp) == 401 ]]
    systemd-run --quiet --unit="$timer" --on-active=180s "$dir/migrate.sh" rollback "$dir"
    systemctl is-active --quiet "$timer.timer"
    touch "$dir/started"
    trap 'flock -u 9; "$dir/migrate.sh" rollback "$dir"' ERR
    systemctl stop devspace.service
    for i in {1..15}; do
      [[ -z $(ss -H -lnt "sport = :7676") ]] && break
      sleep 1
    done
    [[ -z $(ss -H -lnt "sport = :7676") ]]
    HERDR_SKILL_DEST="$skill" "$base/scripts/herdr-skill-sync.sh"
    install -m 0644 "$dir/devspace.service" "$unit"
    systemctl daemon-reload
    systemctl start devspace.service
    for i in {1..20}; do
      [[ $(curl -s --max-time 2 -o /dev/null -w '%{http_code}' http://127.0.0.1:7676/mcp) == 401 ]] && break
      sleep 1
    done
    systemctl is-active --quiet devspace.service
    [[ $(curl -sS --max-time 5 -o /dev/null -w '%{http_code}' http://127.0.0.1:7676/mcp) == 401 ]]
    systemctl show herdr.service -p MainPID -p ActiveEnterTimestamp | cmp - "$dir/herdr.before"
    touch "$dir/local-ok"
    echo "Verify authenticated MCP and retained sessions, then confirm within 180 seconds."
    ;;
  confirm)
    [[ -e "$dir/local-ok" && ! -e "$dir/rolled-back" ]]
    cmp -s "$unit" "$dir/devspace.service"
    systemctl is-active --quiet devspace.service
    [[ $(curl -sS --max-time 5 -o /dev/null -w '%{http_code}' http://127.0.0.1:7676/mcp) == 401 ]]
    systemctl show herdr.service -p MainPID -p ActiveEnterTimestamp | cmp - "$dir/herdr.before"
    [[ ${DEVSPACE_MCP_VERIFIED:-} == yes ]] || { echo "Verify real authenticated MCP and existing sessions first"; exit 1; }
    touch "$dir/confirmed"
    systemctl stop "$timer.timer"
    ;;
  rollback)
    [[ -e "$dir/started" && ! -e "$dir/confirmed" && ! -e "$dir/rolled-back" ]] || exit 0
    if cmp -s "$unit" "$dir/devspace.service"; then
      systemctl stop devspace.service
      install -m 0644 "$dir/devspace.service.old" "$unit"
    elif ! cmp -s "$unit" "$dir/devspace.service.old"; then
      echo "Unexpected unit changes; refusing overwrite" >&2; exit 1
    fi
    cp -a "$dir/skill.old" /root/.agents/skills/herdr/SKILL.md
    systemctl daemon-reload
    systemctl start devspace.service
    touch "$dir/rolled-back"
    ;;
  esac
  ;;
*) usage; exit 2 ;;
esac
