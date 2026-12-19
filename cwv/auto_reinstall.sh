#!/bin/sh
# 다중 기기 무선 자동 재설치 래퍼 (WRI).
# 사용:
#   sh cwv/auto_reinstall.sh                            주기 실행 (기준일 지난 기기만 시도)
#   sh cwv/auto_reinstall.sh --dry-run                  실행 없이 판정 결과만 출력
#   sh cwv/auto_reinstall.sh --force --device <별칭>    지정 기기 즉시 재설치 테스트
#   sh cwv/auto_reinstall.sh --install-agent            ~/Library/LaunchAgents 등록
#   sh cwv/auto_reinstall.sh --uninstall-agent          LaunchAgent 해제 및 삭제
set -e

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

exec /usr/bin/python3 -I - "$REPO_ROOT" "$@" <<'PY'
import argparse
import datetime
import json
import os
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
from typing import Dict, List, Optional, Tuple

ALIAS_RE = re.compile(r"^[A-Za-z0-9._-]+$")
UDID_RE = re.compile(r"^[A-Za-z0-9-]+$")
TEAM_RE = re.compile(r"^[A-Za-z0-9]{10}$")
AGENT_LABEL = "local.cwv.auto-reinstall"
SECONDS_PER_DAY = 86400.0
FREE_PROFILE_DAYS = 7.0


def log_line(log_file: str, message: str, echo: bool = True) -> None:
    ts = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    line = "[%s] %s" % (ts, message)
    if echo:
        print(line, flush=True)
    try:
        os.makedirs(os.path.dirname(log_file), exist_ok=True)
        with open(log_file, "a", encoding="utf-8") as fh:
            fh.write(line + "\n")
    except OSError:
        pass


def get_now() -> float:
    override = os.environ.get("WRI_NOW")
    if override:
        return float(override)
    return time.time()


def parse_config(path: str) -> Tuple[Dict[str, str], List[Tuple[str, str]]]:
    if not os.path.isfile(path):
        raise ValueError("설정 파일이 없습니다: %s (견본: cwv/auto_reinstall.conf.example)" % path)
    settings: Dict[str, str] = {
        "DEVELOPMENT_TEAM": "",
        "REFRESH_AFTER_DAYS": "5",
        "WARN_AFTER_DAYS": "5.5",
        "CHECK_INTERVAL_SECONDS": "3600",
        "NOTIFY_COOLDOWN_HOURS": "6",
        "BUNDLE_ID": "local.saibi.cwv",
    }
    devices: List[Tuple[str, str]] = []
    seen_aliases = set()
    with open(path, "r", encoding="utf-8") as fh:
        for lineno, raw in enumerate(fh, 1):
            line = raw.strip()
            if not line or line.startswith("#"):
                continue
            if "=" not in line:
                raise ValueError("설정 파일 %d줄 형식 오류: %s" % (lineno, line))
            key, val = line.split("=", 1)
            key = key.strip()
            val = val.strip()
            if key == "device":
                parts = val.split()
                if len(parts) != 2:
                    raise ValueError("설정 파일 %d줄 device 형식 오류 (별칭 UDID 필요)" % lineno)
                alias, udid = parts
                if not ALIAS_RE.match(alias):
                    raise ValueError("설정 파일 %d줄 잘못된 별칭: %s" % (lineno, alias))
                if not UDID_RE.match(udid):
                    raise ValueError("설정 파일 %d줄 잘못된 UDID 형식 (별칭: %s)" % (lineno, alias))
                if alias in seen_aliases:
                    raise ValueError("설정 파일 %d줄 중복 별칭: %s" % (lineno, alias))
                seen_aliases.add(alias)
                devices.append((alias, udid))
            elif key in settings:
                settings[key] = val
            else:
                raise ValueError("설정 파일 %d줄 알 수 없는 키: %s" % (lineno, key))
    team = settings["DEVELOPMENT_TEAM"]
    if team == "YOUR_TEAM_ID":
        team = ""
        settings["DEVELOPMENT_TEAM"] = ""
    if team and not TEAM_RE.match(team):
        raise ValueError("DEVELOPMENT_TEAM 형식이 올바르지 않습니다 (영숫자 10자리 필요)")
    return settings, devices


def parse_float(val: str, name: str, min_val: float = 0.0, max_val: Optional[float] = None) -> float:
    try:
        num = float(val)
    except ValueError:
        raise ValueError("%s 값이 숫자가 아닙니다: %s" % (name, val))
    if num < min_val:
        raise ValueError("%s 값은 %s 이상이어야 합니다" % (name, min_val))
    if max_val is not None and num > max_val:
        raise ValueError("%s 값은 %s 이하이어야 합니다" % (name, max_val))
    return num


def parse_int(val: str, name: str, min_val: int = 1) -> int:
    try:
        num = int(val)
    except ValueError:
        raise ValueError("%s 값이 정수가 아닙니다: %s" % (name, val))
    if num < min_val:
        raise ValueError("%s 값은 %d 이상이어야 합니다" % (name, min_val))
    return num


def load_state(path: str) -> Dict[str, dict]:
    if not os.path.isfile(path):
        return {}
    try:
        with open(path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
        if isinstance(data, dict) and isinstance(data.get("devices"), dict):
            return data["devices"]
        if isinstance(data, dict):
            return data
    except (OSError, ValueError):
        pass
    return {}


def save_state(path: str, devices_state: Dict[str, dict]) -> None:
    parent = os.path.dirname(path) or "."
    os.makedirs(parent, exist_ok=True)
    payload = {"devices": devices_state}
    fd, tmp_path = tempfile.mkstemp(prefix=".wri_state_", suffix=".tmp", dir=parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as fh:
            json.dump(payload, fh, indent=2, sort_keys=True)
            fh.write("\n")
        os.replace(tmp_path, path)
    finally:
        if os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def is_pid_alive(pid: int) -> bool:
    if pid <= 0:
        return False
    try:
        os.kill(pid, 0)
        return True
    except PermissionError:
        return True
    except OSError:
        return False


def acquire_lock(lock_dir: str) -> bool:
    parent = os.path.dirname(lock_dir) or "."
    os.makedirs(parent, exist_ok=True)
    pid_file = os.path.join(lock_dir, "pid")
    for _ in range(2):
        try:
            os.mkdir(lock_dir)
            with open(pid_file, "w", encoding="utf-8") as fh:
                fh.write("%d\n" % os.getpid())
            return True
        except FileExistsError:
            try:
                with open(pid_file, "r", encoding="utf-8") as fh:
                    old_pid = int(fh.read().strip())
            except (OSError, ValueError):
                # pid 파일 생성 직전 경합이거나 깨진 잠금: 오래된 경우에만 회수
                try:
                    age = time.time() - os.path.getmtime(lock_dir)
                except OSError:
                    age = 0
                if age < 60:
                    return False
                shutil.rmtree(lock_dir, ignore_errors=True)
                continue
            if is_pid_alive(old_pid):
                return False
            shutil.rmtree(lock_dir, ignore_errors=True)
    return False


def release_lock(lock_dir: str) -> None:
    shutil.rmtree(lock_dir, ignore_errors=True)


def get_profile_dirs() -> List[str]:
    override = os.environ.get("WRI_PROFILE_DIRS")
    if override is not None:
        return [d for d in override.split(os.pathsep) if d]
    return [
        os.path.expanduser("~/Library/Developer/Xcode/UserData/Provisioning Profiles"),
        os.path.expanduser("~/Library/MobileDevice/Provisioning Profiles"),
    ]


def decode_profile(path: str) -> Optional[dict]:
    if not os.path.isfile(path):
        return None
    sec = os.environ.get("WRI_SECURITY", "/usr/bin/security")
    try:
        xml = subprocess.check_output(
            [sec, "cms", "-D", "-i", path],
            stderr=subprocess.DEVNULL,
            timeout=15,
        )
        return plistlib.loads(xml)
    except Exception:
        return None


def dt_to_epoch(dt: datetime.datetime) -> float:
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=datetime.timezone.utc)
    return dt.timestamp()


def read_embedded_expiration(app_path: str) -> Optional[float]:
    prof = os.path.join(app_path, "embedded.mobileprovision")
    pl = decode_profile(prof)
    if not pl:
        return None
    exp = pl.get("ExpirationDate")
    if not isinstance(exp, datetime.datetime):
        return None
    return dt_to_epoch(exp)


def remove_cached_profiles(bundle_id: str, team_id: str, app_path: str, log_file: str) -> int:
    removed = 0
    for d in get_profile_dirs():
        if not os.path.isdir(d):
            continue
        for name in sorted(os.listdir(d)):
            if not name.endswith(".mobileprovision"):
                continue
            path = os.path.join(d, name)
            pl = decode_profile(path)
            if not pl:
                continue
            app_id = str(pl.get("Entitlements", {}).get("application-identifier", ""))
            matched = False
            if team_id:
                matched = app_id == ("%s.%s" % (team_id, bundle_id))
            else:
                matched = app_id == bundle_id or app_id.endswith(".%s" % bundle_id)
            if matched:
                try:
                    os.unlink(path)
                    removed += 1
                    log_line(log_file, "캐시 프로파일 삭제: %s" % path)
                except OSError as exc:
                    log_line(log_file, "캐시 프로파일 삭제 실패: %s (%s)" % (path, exc))
    embedded = os.path.join(app_path, "embedded.mobileprovision")
    if os.path.isfile(embedded):
        try:
            os.unlink(embedded)
            log_line(log_file, "빌드 산출물 embedded.mobileprovision 삭제")
        except OSError:
            pass
    return removed


def send_notification(title: str, body: str, log_file: str) -> None:
    osascript = os.environ.get("WRI_OSASCRIPT", "/usr/bin/osascript")
    try:
        subprocess.run(
            [
                osascript,
                "-e", "on run argv",
                "-e", "display notification (item 1 of argv) with title (item 2 of argv)",
                "-e", "end run",
                "--",
                body,
                title,
            ],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=10,
        )
        log_line(log_file, "알림 전송: %s / %s" % (title, body))
    except Exception as exc:
        log_line(log_file, "알림 전송 실패: %s" % exc)


def maybe_notify(
    dev_state: dict,
    alias: str,
    title: str,
    body: str,
    now: float,
    cooldown_hours: float,
    log_file: str,
) -> None:
    last_notified = float(dev_state.get("last_notified", 0) or 0)
    if now - last_notified < cooldown_hours * 3600.0:
        log_line(log_file, "[알림 생략] %s (쿨다운 중)" % alias)
        return
    send_notification(title, body, log_file)
    dev_state["last_notified"] = int(now)


def is_due(
    dev_state: dict,
    now: float,
    refresh_after_days: float,
    force: bool,
) -> Tuple[bool, str]:
    if force:
        return True, "강제 실행(--force)"
    expires_at = dev_state.get("expires_at")
    last_success = dev_state.get("last_success")
    if not last_success and not expires_at:
        return True, "이전 성공 기록 없음"
    if isinstance(expires_at, (int, float)) and expires_at > 0:
        remaining_days = (expires_at - now) / SECONDS_PER_DAY
        threshold_remaining = max(0.0, FREE_PROFILE_DAYS - refresh_after_days)
        if remaining_days <= threshold_remaining:
            return True, "만료까지 %.2f일 남음 (기준 %.2f일 이하)" % (remaining_days, threshold_remaining)
    if isinstance(last_success, (int, float)) and last_success > 0:
        elapsed_days = (now - last_success) / SECONDS_PER_DAY
        if elapsed_days >= refresh_after_days:
            return True, "마지막 성공 후 %.2f일 경과 (기준 %.2f일 이상)" % (elapsed_days, refresh_after_days)
        return False, "마지막 성공 후 %.2f일 경과 (갱신 불필요)" % elapsed_days
    remaining_days = (float(expires_at) - now) / SECONDS_PER_DAY
    return False, "만료까지 %.2f일 남음 (갱신 불필요)" % remaining_days


def should_warn_expiry(dev_state: dict, now: float, warn_after_days: float) -> Tuple[bool, str]:
    expires_at = dev_state.get("expires_at")
    last_success = dev_state.get("last_success")
    if isinstance(expires_at, (int, float)) and expires_at > 0:
        remaining_days = (expires_at - now) / SECONDS_PER_DAY
        warn_remaining = max(0.0, FREE_PROFILE_DAYS - warn_after_days)
        if remaining_days <= warn_remaining:
            return True, "만료까지 %.2f일 남음" % remaining_days
        return False, ""
    if isinstance(last_success, (int, float)) and last_success > 0:
        elapsed_days = (now - last_success) / SECONDS_PER_DAY
        if elapsed_days >= warn_after_days:
            return True, "마지막 성공 후 %.2f일 경과" % elapsed_days
    return False, ""


def build_devicectl_cmd() -> List[str]:
    override = os.environ.get("WRI_DEVICECTL_CMD")
    if override:
        return shlex.split(override)
    return ["xcrun", "devicectl"]


def check_device_connected(udid: str, timeout_sec: int) -> Tuple[bool, str]:
    cmd = build_devicectl_cmd() + ["device", "info", "details", "--device", udid]
    try:
        proc = subprocess.run(
            cmd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=timeout_sec,
        )
    except subprocess.TimeoutExpired:
        return False, "연결 확인 타임아웃(%ds)" % timeout_sec
    except OSError as exc:
        return False, "devicectl 실행 실패: %s" % exc
    if proc.returncode != 0:
        tail = (proc.stdout or "").strip().splitlines()
        msg = tail[-1] if tail else "exit %d" % proc.returncode
        return False, msg
    return True, "connected"


def run_reinstall(
    reinstall_script: str,
    udid: str,
    team_id: str,
    device_log: str,
    repo_root: str,
    append_log: bool = False,
) -> Tuple[int, str]:
    env = os.environ.copy()
    if team_id:
        env["DEVELOPMENT_TEAM"] = team_id
    mode = "a" if append_log else "w"
    os.makedirs(os.path.dirname(device_log) or ".", exist_ok=True)
    reinstall_log = os.path.join(repo_root, "build", "reinstall.log")
    started_at = time.time() - 1.0
    with open(device_log, mode, encoding="utf-8") as out:
        if append_log:
            out.write("\n--- 프로파일 캐시 삭제 후 재시도 ---\n")
        proc = subprocess.run(
            ["/bin/sh", reinstall_script, udid],
            env=env,
            cwd=repo_root,
            stdout=out,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=600,
        )
        if os.path.isfile(reinstall_log):
            try:
                if os.path.getmtime(reinstall_log) >= started_at:
                    out.write("\n--- reinstall.log ---\n")
                    with open(reinstall_log, "r", encoding="utf-8", errors="replace") as rf:
                        out.write(rf.read())
            except OSError:
                pass
    summary = "exit %d" % proc.returncode
    try:
        with open(device_log, "r", encoding="utf-8", errors="replace") as rf:
            lines = [ln.strip() for ln in rf.read().splitlines() if ln.strip()]
        if lines:
            summary = lines[-1][:140]
    except OSError:
        pass
    return proc.returncode, summary


def agent_plist_path() -> str:
    return os.path.expanduser("~/Library/LaunchAgents/%s.plist" % AGENT_LABEL)


def install_agent(repo_root: str, config_path: str, state_path: str, log_dir: str) -> int:
    settings, devices = parse_config(config_path)
    if not devices:
        print("오류: 설정 파일에 device= 항목이 없습니다: %s" % config_path, file=sys.stderr)
        return 1
    interval = parse_int(settings["CHECK_INTERVAL_SECONDS"], "CHECK_INTERVAL_SECONDS", min_val=60)
    plist_path = agent_plist_path()
    os.makedirs(os.path.dirname(plist_path), exist_ok=True)
    os.makedirs(log_dir, exist_ok=True)
    script_path = os.path.join(repo_root, "cwv", "auto_reinstall.sh")
    launchd_log = os.path.join(log_dir, "wri_launchd.log")
    prog_args = ["/bin/sh", script_path]
    if os.path.abspath(config_path) != os.path.abspath(os.path.join(repo_root, "cwv", "auto_reinstall.conf")):
        prog_args.extend(["--config", os.path.abspath(config_path)])
    if os.path.abspath(state_path) != os.path.abspath(os.path.join(repo_root, "build", "wri_state.json")):
        prog_args.extend(["--state", os.path.abspath(state_path)])
    if os.path.abspath(log_dir) != os.path.abspath(os.path.join(repo_root, "build")):
        prog_args.extend(["--log-dir", os.path.abspath(log_dir)])
    plist_obj = {
        "Label": AGENT_LABEL,
        "ProgramArguments": prog_args,
        "StartInterval": interval,
        "RunAtLoad": False,
        "WorkingDirectory": repo_root,
        "StandardOutPath": launchd_log,
        "StandardErrorPath": launchd_log,
        "EnvironmentVariables": {
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        },
    }
    with open(plist_path, "wb") as fh:
        plistlib.dump(plist_obj, fh)
    uid = os.getuid()
    domain = "gui/%d" % uid
    subprocess.run(["launchctl", "bootout", domain, plist_path], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    res = subprocess.run(["launchctl", "bootstrap", domain, plist_path], check=False, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if res.returncode != 0:
        print("LaunchAgent 등록 실패: %s" % (res.stdout or "").strip(), file=sys.stderr)
        return 1
    print("LaunchAgent 등록 완료: %s (주기: %d초, 대상 기기: %d대)" % (plist_path, interval, len(devices)))
    print("즉시 테스트: launchctl kickstart -k %s/%s" % (domain, AGENT_LABEL))
    return 0


def uninstall_agent() -> int:
    plist_path = agent_plist_path()
    domain = "gui/%d" % os.getuid()
    subprocess.run(["launchctl", "bootout", domain, plist_path], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if os.path.isfile(plist_path):
        os.unlink(plist_path)
        print("LaunchAgent 해제 및 삭제 완료: %s" % plist_path)
    else:
        print("LaunchAgent 파일이 없습니다: %s" % plist_path)
    return 0


def main(argv: List[str]) -> int:
    if len(argv) < 2:
        print("내부 호출 오류: REPO_ROOT 누락", file=sys.stderr)
        return 2
    repo_root = argv[1]
    parser = argparse.ArgumentParser(prog="auto_reinstall.sh")
    parser.add_argument("--config", default=os.path.join(repo_root, "cwv", "auto_reinstall.conf"))
    parser.add_argument("--state", default=os.path.join(repo_root, "build", "wri_state.json"))
    parser.add_argument("--log-dir", default=os.path.join(repo_root, "build"))
    parser.add_argument("--device", action="append", dest="target_devices", default=[])
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--force", action="store_true")
    parser.add_argument("--install-agent", action="store_true")
    parser.add_argument("--uninstall-agent", action="store_true")
    args = parser.parse_args(argv[2:])

    if args.uninstall_agent:
        return uninstall_agent()
    if args.install_agent:
        try:
            return install_agent(repo_root, args.config, args.state, args.log_dir)
        except ValueError as exc:
            print("설정 오류: %s" % exc, file=sys.stderr)
            return 1

    try:
        settings, devices = parse_config(args.config)
        refresh_after_days = parse_float(settings["REFRESH_AFTER_DAYS"], "REFRESH_AFTER_DAYS", min_val=0.1, max_val=6.9)
        warn_after_days = parse_float(settings["WARN_AFTER_DAYS"], "WARN_AFTER_DAYS", min_val=0.1, max_val=7.0)
        notify_cooldown_hours = parse_float(settings["NOTIFY_COOLDOWN_HOURS"], "NOTIFY_COOLDOWN_HOURS", min_val=0.0)
        bundle_id = settings["BUNDLE_ID"]
        team_id = settings["DEVELOPMENT_TEAM"] or os.environ.get("DEVELOPMENT_TEAM", "")
        if team_id and not TEAM_RE.match(team_id):
            raise ValueError("DEVELOPMENT_TEAM 형식이 올바르지 않습니다 (영숫자 10자리 필요)")
    except ValueError as exc:
        print("설정 오류: %s" % exc, file=sys.stderr)
        return 1

    if args.target_devices:
        wanted = set(args.target_devices)
        selected = [(a, u) for (a, u) in devices if a in wanted]
        missing = sorted(wanted - set(a for (a, _) in selected))
        if missing:
            print("오류: 설정에 없는 기기 별칭: %s" % ", ".join(missing), file=sys.stderr)
            return 1
        devices = selected

    if not devices:
        print("설정 파일에 대상 기기가 없습니다.")
        return 0

    now = get_now()
    history_log = os.path.join(args.log_dir, "wri_history.log")
    state = load_state(args.state)

    if args.dry_run:
        for alias, _udid in devices:
            dev_state = state.get(alias, {})
            due, reason = is_due(dev_state, now, refresh_after_days, args.force)
            warn, warn_reason = should_warn_expiry(dev_state, now, warn_after_days)
            tag = "DUE" if due else "SKIP"
            extra = " [WARN: %s]" % warn_reason if warn else ""
            print("[%s] %s - %s%s" % (tag, alias, reason, extra))
        return 0

    lock_dir = os.environ.get("WRI_LOCK_DIR") or os.path.join(args.log_dir, "wri.lock")
    if not acquire_lock(lock_dir):
        log_line(history_log, "[건너뜀] 다른 auto_reinstall 실행이 진행 중입니다.")
        return 0

    reinstall_script = os.environ.get("WRI_REINSTALL_SCRIPT") or os.path.join(repo_root, "cwv", "reinstall.sh")
    app_path = os.environ.get("WRI_APP_PATH") or os.path.join(
        repo_root, "build", "dev", "Build", "Products", "Debug-iphoneos", "CWV.app"
    )
    timeout_details = int(os.environ.get("WRI_TIMEOUT_DETAILS", "30"))
    had_failure = False

    try:
        for alias, udid in devices:
            dev_state = dict(state.get(alias, {}))
            due, reason = is_due(dev_state, now, refresh_after_days, args.force)
            if not due:
                log_line(history_log, "[건너뜀] %s - %s" % (alias, reason))
                continue

            dev_state["last_attempt"] = int(now)
            connected, conn_msg = check_device_connected(udid, timeout_details)
            if not connected:
                dev_state["last_result"] = "unreachable"
                log_line(history_log, "[미연결] %s - %s" % (alias, conn_msg))
                warn, warn_reason = should_warn_expiry(dev_state, now, warn_after_days)
                if warn:
                    maybe_notify(
                        dev_state,
                        alias,
                        "CWV 만료 임박 (%s)" % alias,
                        "%s - Wi-Fi 연결이 필요합니다." % warn_reason,
                        now,
                        notify_cooldown_hours,
                        history_log,
                    )
                state[alias] = dev_state
                save_state(args.state, state)
                continue

            device_log = os.path.join(args.log_dir, "wri_%s.log" % alias)
            log_line(history_log, "[시작] %s - %s" % (alias, reason))
            try:
                rc, summary = run_reinstall(reinstall_script, udid, team_id, device_log, repo_root, append_log=False)
            except subprocess.TimeoutExpired:
                rc, summary = 124, "reinstall 타임아웃(600s)"

            expires_at = None
            min_fresh_seconds = refresh_after_days * SECONDS_PER_DAY
            if rc == 0:
                expires_at = read_embedded_expiration(app_path)
                if expires_at is None or (expires_at - now) < min_fresh_seconds:
                    rem_str = (
                        "%.2f일" % ((expires_at - now) / SECONDS_PER_DAY)
                        if expires_at is not None
                        else "확인 불가"
                    )
                    log_line(
                        history_log,
                        "[재시도] %s - 만료일 미연장(남은 기간: %s), 캐시 프로파일 삭제 후 1회 재실행" % (alias, rem_str),
                    )
                    remove_cached_profiles(bundle_id, team_id, app_path, history_log)
                    try:
                        rc, summary = run_reinstall(reinstall_script, udid, team_id, device_log, repo_root, append_log=True)
                    except subprocess.TimeoutExpired:
                        rc, summary = 124, "reinstall 재시도 타임아웃(600s)"
                    if rc == 0:
                        expires_at = read_embedded_expiration(app_path)
                        if expires_at is None or (expires_at - now) < min_fresh_seconds:
                            rem_str = (
                                "%.2f일" % ((expires_at - now) / SECONDS_PER_DAY)
                                if expires_at is not None
                                else "확인 불가"
                            )
                            rc = 1
                            summary = "프로파일 만료일 미연장 (남은 기간: %s)" % rem_str

            if rc == 0:
                dev_state["last_success"] = int(now)
                dev_state["expires_at"] = int(expires_at)
                dev_state["last_result"] = "ok"
                dev_state["consecutive_failures"] = 0
                exp_str = datetime.datetime.fromtimestamp(expires_at, tz=datetime.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
                log_line(history_log, "[성공] %s - 만료: %s" % (alias, exp_str))
            else:
                had_failure = True
                dev_state["last_result"] = "failed"
                dev_state["consecutive_failures"] = int(dev_state.get("consecutive_failures", 0) or 0) + 1
                log_line(history_log, "[실패] %s - %s (로그: %s)" % (alias, summary, device_log))
                maybe_notify(
                    dev_state,
                    alias,
                    "CWV 재설치 실패 (%s)" % alias,
                    "%s (연속 %d회)" % (summary[:80], dev_state["consecutive_failures"]),
                    now,
                    notify_cooldown_hours,
                    history_log,
                )

            state[alias] = dev_state
            save_state(args.state, state)
    finally:
        release_lock(lock_dir)

    return 1 if had_failure else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
PY
