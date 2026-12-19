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
import fcntl
import hashlib
import json
import os
import plistlib
import re
import shlex
import signal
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
MIN_FRESH_DAYS = 5.0


def log_line(log_file: str, message: str, echo: bool = True) -> None:
    ts = datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    line = "[%s] %s" % (ts, message)
    if echo:
        print(line, flush=True)
    try:
        os.makedirs(os.path.dirname(log_file) or ".", exist_ok=True)
        with open(log_file, "a", encoding="utf-8") as fh:
            fh.write(line + "\n")
    except OSError:
        pass


def get_now() -> float:
    override = os.environ.get("WRI_NOW")
    if override:
        return float(override)
    return time.time()


def hash_udid(udid: str) -> str:
    return hashlib.sha256(udid.encode("utf-8")).hexdigest()[:16]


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
    seen_aliases_lower = set()
    seen_udids_lower = set()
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
                alias_key = alias.lower()
                udid_key = udid.lower()
                if alias_key in seen_aliases_lower:
                    raise ValueError("설정 파일 %d줄 중복 별칭(대소문자 무시): %s" % (lineno, alias))
                if udid_key in seen_udids_lower:
                    raise ValueError("설정 파일 %d줄 중복 UDID (별칭: %s)" % (lineno, alias))
                seen_aliases_lower.add(alias_key)
                seen_udids_lower.add(udid_key)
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


def sanitize_device_state(raw: object, alias: str, history_log: str) -> dict:
    if not isinstance(raw, dict):
        log_line(history_log, "[상태 복구] %s 항목이 손상되어 초기화합니다." % alias)
        return {}
    clean: dict = {}
    for num_key in ("last_success", "expires_at", "last_attempt", "last_notified"):
        val = raw.get(num_key)
        if val is None:
            continue
        if isinstance(val, bool) or not isinstance(val, (int, float)):
            log_line(history_log, "[상태 복구] %s.%s 값이 유효하지 않아 무시합니다." % (alias, num_key))
            continue
        if val < 0:
            log_line(history_log, "[상태 복구] %s.%s 값이 음수여서 무시합니다." % (alias, num_key))
            continue
        clean[num_key] = val
    cf = raw.get("consecutive_failures")
    if isinstance(cf, int) and not isinstance(cf, bool) and cf >= 0:
        clean["consecutive_failures"] = cf
    elif cf is not None:
        log_line(history_log, "[상태 복구] %s.consecutive_failures 값이 유효하지 않아 0으로 초기화합니다." % alias)
        clean["consecutive_failures"] = 0
    lr = raw.get("last_result")
    if isinstance(lr, str):
        clean["last_result"] = lr
    uh = raw.get("udid_hash")
    if isinstance(uh, str) and uh:
        clean["udid_hash"] = uh
    return clean


def load_state(path: str, history_log: str) -> Dict[str, dict]:
    if not os.path.isfile(path):
        return {}
    try:
        with open(path, "r", encoding="utf-8") as fh:
            data = json.load(fh)
    except (OSError, ValueError) as exc:
        log_line(history_log, "[상태 복구] 상태 파일 로드 실패(%s), 빈 상태로 시작합니다." % type(exc).__name__)
        return {}
    raw_devices = None
    if isinstance(data, dict) and "devices" in data:
        if isinstance(data.get("devices"), dict):
            raw_devices = data["devices"]
        else:
            log_line(history_log, "[상태 복구] 상태 파일 devices 필드가 손상되어 빈 상태로 시작합니다.")
            return {}
    elif isinstance(data, dict):
        raw_devices = data
    else:
        log_line(history_log, "[상태 복구] 상태 파일 최상위 형식이 손상되어 빈 상태로 시작합니다.")
        return {}
    result: Dict[str, dict] = {}
    for alias, entry in raw_devices.items():
        if not isinstance(alias, str):
            continue
        result[alias] = sanitize_device_state(entry, alias, history_log)
    return result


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


def acquire_lock(lock_file: str):
    parent = os.path.dirname(lock_file) or "."
    os.makedirs(parent, exist_ok=True)
    fh = open(lock_file, "a+", encoding="utf-8")
    try:
        fcntl.flock(fh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError:
        fh.close()
        return None
    fh.seek(0)
    fh.truncate()
    fh.write("%d\n" % os.getpid())
    fh.flush()
    return fh


def release_lock(fh) -> None:
    if fh is None:
        return
    try:
        fcntl.flock(fh.fileno(), fcntl.LOCK_UN)
    finally:
        fh.close()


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


def read_embedded_profile_info(app_path: str) -> Tuple[Optional[float], str]:
    prof = os.path.join(app_path, "embedded.mobileprovision")
    pl = decode_profile(prof)
    if not pl:
        return None, ""
    exp = pl.get("ExpirationDate")
    exp_epoch = dt_to_epoch(exp) if isinstance(exp, datetime.datetime) else None
    app_id = str(pl.get("Entitlements", {}).get("application-identifier", ""))
    return exp_epoch, app_id


def resolve_verified_app_id(embedded_app_id: str, bundle_id: str, team_id: str) -> Tuple[Optional[str], str]:
    if not embedded_app_id or "." not in embedded_app_id:
        return None, "임베디드 프로파일의 application-identifier를 확인할 수 없음"
    emb_team, emb_bundle = embedded_app_id.split(".", 1)
    if not emb_team or not TEAM_RE.match(emb_team):
        return None, "임베디드 프로파일의 Team ID 형식이 올바르지 않음"
    if emb_bundle != bundle_id:
        return None, "임베디드 프로파일 번들 ID 불일치 (%s != %s)" % (emb_bundle, bundle_id)
    if team_id and emb_team != team_id:
        return None, "임베디드 프로파일 Team ID 불일치"
    return embedded_app_id, ""


def remove_cached_profiles(exact_app_id: str, app_path: str, log_file: str) -> int:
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
            if app_id == exact_app_id:
                try:
                    os.unlink(path)
                    removed += 1
                    log_line(log_file, "캐시 프로파일 삭제: %s" % name)
                except OSError as exc:
                    log_line(log_file, "캐시 프로파일 삭제 실패: %s (%s)" % (name, type(exc).__name__))
    embedded = os.path.join(app_path, "embedded.mobileprovision")
    if os.path.isfile(embedded):
        try:
            os.unlink(embedded)
            log_line(log_file, "빌드 산출물 embedded.mobileprovision 삭제")
        except OSError:
            pass
    return removed


def send_notification(title: str, body: str, log_file: str) -> bool:
    osascript = os.environ.get("WRI_OSASCRIPT", "/usr/bin/osascript")
    try:
        proc = subprocess.run(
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
        if proc.returncode == 0:
            log_line(log_file, "알림 전송: %s / %s" % (title, body))
            return True
        log_line(log_file, "알림 전송 실패(exit %d): %s" % (proc.returncode, title))
        return False
    except Exception as exc:
        log_line(log_file, "알림 전송 실패(%s): %s" % (type(exc).__name__, title))
        return False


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
    if last_notified > 0 and (now - last_notified) < cooldown_hours * 3600.0:
        log_line(log_file, "[알림 생략] %s (쿨다운 중)" % alias)
        return
    if send_notification(title, body, log_file):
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
        return False, "devicectl 실행 실패: %s" % type(exc).__name__
    if proc.returncode != 0:
        return False, "미연결 (exit %d)" % proc.returncode
    return True, "connected"


def terminate_process_group(proc: subprocess.Popen, grace_sec: float = 5.0) -> None:
    try:
        os.killpg(proc.pid, signal.SIGTERM)
    except ProcessLookupError:
        return
    except OSError:
        pass
    try:
        proc.wait(timeout=grace_sec)
        return
    except subprocess.TimeoutExpired:
        pass
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        return
    except OSError:
        pass
    try:
        proc.wait(timeout=grace_sec)
    except subprocess.TimeoutExpired:
        pass


def run_reinstall(
    reinstall_script: str,
    udid: str,
    team_id: str,
    device_log: str,
    repo_root: str,
    timeout_sec: int = 600,
    append_log: bool = False,
) -> Tuple[int, str]:
    env = os.environ.copy()
    if team_id:
        env["DEVELOPMENT_TEAM"] = team_id
    mode = "a" if append_log else "w"
    os.makedirs(os.path.dirname(device_log) or ".", exist_ok=True)
    reinstall_log = os.path.join(repo_root, "build", "reinstall.log")
    started_at = time.time() - 1.0
    timed_out = False
    with open(device_log, mode, encoding="utf-8") as out:
        if append_log:
            out.write("\n--- 프로파일 캐시 삭제 후 재시도 ---\n")
            out.flush()
        proc = subprocess.Popen(
            ["/bin/sh", reinstall_script, udid],
            env=env,
            cwd=repo_root,
            stdout=out,
            stderr=subprocess.STDOUT,
            start_new_session=True,
        )
        try:
            rc = proc.wait(timeout=timeout_sec)
        except subprocess.TimeoutExpired:
            timed_out = True
            terminate_process_group(proc)
            rc = 124
            out.write("\n[오류] reinstall 타임아웃(%ds)으로 프로세스 그룹을 종료했습니다.\n" % timeout_sec)
        if os.path.isfile(reinstall_log):
            try:
                if os.path.getmtime(reinstall_log) >= started_at:
                    out.write("\n--- reinstall.log ---\n")
                    with open(reinstall_log, "r", encoding="utf-8", errors="replace") as rf:
                        out.write(rf.read())
            except OSError:
                pass
    if timed_out:
        return 124, "재설치 타임아웃"
    if rc != 0:
        return rc, "빌드/설치 실패(exit %d)" % rc
    return 0, "ok"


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


def is_not_loaded_message(output: str) -> bool:
    low = output.lower()
    return (
        "could not find service" in low
        or "no such process" in low
        or "service not found" in low
        or "boot-out failed: 3:" in low
    )


def uninstall_agent() -> int:
    plist_path = agent_plist_path()
    domain = "gui/%d" % os.getuid()
    launchctl_bin = os.environ.get("WRI_LAUNCHCTL", "launchctl")
    res = subprocess.run(
        [launchctl_bin, "bootout", domain, plist_path],
        check=False,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    out = (res.stdout or "").strip()
    if res.returncode != 0 and not is_not_loaded_message(out):
        print("LaunchAgent 해제 실패(exit %d): %s (plist 유지: %s)" % (res.returncode, out, plist_path), file=sys.stderr)
        return 1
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
    device_log_dir = os.path.join(args.log_dir, "wri_devices")

    if args.dry_run:
        state = load_state(args.state, history_log)
        for alias, udid in devices:
            dev_state = dict(state.get(alias, {}))
            uh = hash_udid(udid)
            if dev_state.get("udid_hash") and dev_state["udid_hash"] != uh:
                dev_state = {}
            due, reason = is_due(dev_state, now, refresh_after_days, args.force)
            warn, warn_reason = should_warn_expiry(dev_state, now, warn_after_days)
            tag = "DUE" if due else "SKIP"
            extra = " [WARN: %s]" % warn_reason if warn else ""
            print("[%s] %s - %s%s" % (tag, alias, reason, extra))
        return 0

    lock_file = os.environ.get("WRI_LOCK_FILE") or os.path.join(repo_root, "build", "wri.lock")
    lock_fh = acquire_lock(lock_file)
    if lock_fh is None:
        log_line(history_log, "[건너뜀] 다른 auto_reinstall 실행이 진행 중입니다.")
        return 0

    reinstall_script = os.environ.get("WRI_REINSTALL_SCRIPT") or os.path.join(repo_root, "cwv", "reinstall.sh")
    app_path = os.environ.get("WRI_APP_PATH") or os.path.join(
        repo_root, "build", "dev", "Build", "Products", "Debug-iphoneos", "CWV.app"
    )
    timeout_details = int(os.environ.get("WRI_TIMEOUT_DETAILS", "30"))
    timeout_reinstall = int(os.environ.get("WRI_TIMEOUT_REINSTALL", "600"))
    min_fresh_seconds = MIN_FRESH_DAYS * SECONDS_PER_DAY
    had_failure = False

    try:
        state = load_state(args.state, history_log)
        for alias, udid in devices:
            uh = hash_udid(udid)
            dev_state = dict(state.get(alias, {}))
            if dev_state.get("udid_hash") and dev_state["udid_hash"] != uh:
                log_line(history_log, "[초기화] %s - 등록 UDID가 변경되어 상태를 초기화합니다." % alias)
                dev_state = {}
            dev_state["udid_hash"] = uh

            due, reason = is_due(dev_state, now, refresh_after_days, args.force)
            if not due:
                warn, warn_reason = should_warn_expiry(dev_state, now, warn_after_days)
                if warn:
                    maybe_notify(
                        dev_state,
                        alias,
                        "CWV 만료 임박 (%s)" % alias,
                        "%s - 갱신 주기를 확인하세요." % warn_reason,
                        now,
                        notify_cooldown_hours,
                        history_log,
                    )
                    state[alias] = dev_state
                    save_state(args.state, state)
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

            device_log = os.path.join(device_log_dir, "%s.log" % alias)
            log_line(history_log, "[시작] %s - %s" % (alias, reason))
            rc, summary = run_reinstall(
                reinstall_script,
                udid,
                team_id,
                device_log,
                repo_root,
                timeout_sec=timeout_reinstall,
                append_log=False,
            )

            expires_at = None
            if rc == 0:
                expires_at, embedded_app_id = read_embedded_profile_info(app_path)
                if expires_at is None or (expires_at - now) < min_fresh_seconds:
                    exact_app_id, verify_err = resolve_verified_app_id(embedded_app_id, bundle_id, team_id)
                    if not exact_app_id:
                        rc = 1
                        summary = "프로파일 식별자 검증 실패"
                        log_line(history_log, "[실패] %s - %s" % (alias, verify_err))
                    else:
                        rem_str = (
                            "%.2f일" % ((expires_at - now) / SECONDS_PER_DAY)
                            if expires_at is not None
                            else "확인 불가"
                        )
                        log_line(
                            history_log,
                            "[재시도] %s - 만료일 미연장(남은 기간: %s), 캐시 프로파일 삭제 후 1회 재실행" % (alias, rem_str),
                        )
                        remove_cached_profiles(exact_app_id, app_path, history_log)
                        rc, summary = run_reinstall(
                            reinstall_script,
                            udid,
                            team_id,
                            device_log,
                            repo_root,
                            timeout_sec=timeout_reinstall,
                            append_log=True,
                        )
                        if rc == 0:
                            expires_at, _ = read_embedded_profile_info(app_path)
                            if expires_at is None or (expires_at - now) < min_fresh_seconds:
                                rc = 1
                                summary = "프로파일 만료일 미연장"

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
                    "%s (연속 %d회) - 로컬 로그를 확인하세요." % (summary, dev_state["consecutive_failures"]),
                    now,
                    notify_cooldown_hours,
                    history_log,
                )

            state[alias] = dev_state
            save_state(args.state, state)
    finally:
        release_lock(lock_fh)

    return 1 if had_failure else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
PY
