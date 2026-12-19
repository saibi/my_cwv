#!/bin/sh
# cwv/auto_reinstall.sh 자체 검증 (스텁 기반, 실기기/네트워크 없이 동작)
set -e

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPT="$REPO_ROOT/cwv/auto_reinstall.sh"
chmod +x "$SCRIPT"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

/usr/bin/python3 -I - "$SCRIPT" "$TMP" <<'PY'
import datetime
import fcntl
import json
import os
import plistlib
import stat
import subprocess
import sys
import time

script, tmp = sys.argv[1], sys.argv[2]

NOW = 1800000000.0  # 기준 시각 (고정)
DAY = 86400.0


def write_exec(path: str, content: str) -> None:
    with open(path, "w", encoding="utf-8") as fh:
        fh.write(content)
    os.chmod(path, os.stat(path).st_mode | stat.S_IXUSR)


def write_plist(path: str, app_id: str, exp_epoch: float) -> None:
    os.makedirs(os.path.dirname(path), exist_ok=True)
    dt = datetime.datetime.fromtimestamp(exp_epoch, tz=datetime.timezone.utc).replace(tzinfo=None)
    data = {
        "Name": "Test Profile",
        "Entitlements": {"application-identifier": app_id},
        "ExpirationDate": dt,
    }
    with open(path, "wb") as fh:
        plistlib.dump(data, fh)


# 가짜 security: 파일을 그대로 plist XML로 반환 (테스트 전용)
fake_security = os.path.join(tmp, "fake_security.sh")
write_exec(fake_security, '#!/bin/sh\ncat "$4"\n')

# 가짜 osascript: 인자를 로그에 기록
notify_log = os.path.join(tmp, "notify.log")
fake_osascript = os.path.join(tmp, "fake_osascript.sh")
write_exec(fake_osascript, '''#!/bin/sh
if [ "${FAKE_OSASCRIPT_FAIL:-0}" = "1" ]; then exit 1; fi
for a in "$@"; do
  if [ "$seen_dd" = "1" ]; then printf "%s|" "$a"; fi
  if [ "$a" = "--" ]; then seen_dd=1; fi
done >> "''' + notify_log + '''"
echo >> "''' + notify_log + '''"
''')

# 가짜 devicectl: UDID가 offline-* 면 실패, 아니면 성공
fake_devicectl = os.path.join(tmp, "fake_devicectl.sh")
write_exec(fake_devicectl, '''#!/bin/sh
# args: device info details --device UDID
case "$5" in
  offline-*) echo "Device unavailable"; exit 1 ;;
  *) echo "Device State: connected"; exit 0 ;;
esac
''')


def make_env(case_dir: str, fake_reinstall: str, now: float = NOW, lock_file: str = "") -> dict:
    app_dir = os.path.join(case_dir, "CWV.app")
    prof_dir = os.path.join(case_dir, "profiles")
    os.makedirs(app_dir, exist_ok=True)
    os.makedirs(prof_dir, exist_ok=True)
    env = os.environ.copy()
    env.update({
        "WRI_NOW": str(now),
        "WRI_DEVICECTL_CMD": fake_devicectl,
        "WRI_REINSTALL_SCRIPT": fake_reinstall,
        "WRI_APP_PATH": app_dir,
        "WRI_PROFILE_DIRS": prof_dir,
        "WRI_SECURITY": fake_security,
        "WRI_OSASCRIPT": fake_osascript,
        "WRI_LOCK_FILE": lock_file or os.path.join(case_dir, "wri.lock"),
        "DEVELOPMENT_TEAM": "",
    })
    return env


def run_case(name: str, fn) -> None:
    case_dir = os.path.join(tmp, name)
    os.makedirs(case_dir, exist_ok=True)
    if os.path.exists(notify_log):
        os.unlink(notify_log)
    fn(case_dir)
    print("[PASS] %s" % name)


# 1) dry-run 및 기준일 판정
def case_dry_run(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\nREFRESH_AFTER_DAYS=5\nWARN_AFTER_DAYS=5.5\n")
        fh.write("device=fresh AAA-111\ndevice=due BBB-222\ndevice=new CCC-333\n")
    with open(state, "w", encoding="utf-8") as fh:
        json.dump({"devices": {
            "fresh": {"last_success": NOW - 1 * DAY, "expires_at": NOW + 6 * DAY},
            "due": {"last_success": NOW - 5.6 * DAY, "expires_at": NOW + 1.4 * DAY},
        }}, fh)
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d, "--dry-run"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true"),
    )
    assert res.returncode == 0, res.stdout
    assert "[SKIP] fresh" in res.stdout, res.stdout
    assert "[DUE] due" in res.stdout and "WARN:" in res.stdout, res.stdout
    assert "[DUE] new" in res.stdout, res.stdout


# 2) 정상 재설치 + expires_at 저장 + 알림 없음 + udid_hash 저장
def case_success(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=dev1 online-111\n")
    reinstall = os.path.join(d, "reinstall.sh")
    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    write_plist(app_prof, "ABCDE12345.local.saibi.cwv", NOW + 7 * DAY)
    write_exec(reinstall, '#!/bin/sh\necho "ok $1"\nexit 0\n')
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert res.returncode == 0, res.stdout
    st = json.load(open(state))["devices"]["dev1"]
    assert st["last_result"] == "ok"
    assert st["consecutive_failures"] == 0
    assert st.get("udid_hash") and "online-111" not in st["udid_hash"]
    assert abs(st["expires_at"] - int(NOW + 7 * DAY)) <= 2
    assert not os.path.exists(notify_log), "성공 시 알림이 뜨면 안 됨"


# 3) ExpirationDate 미연장 -> 검증된 캐시만 삭제 후 1회 재실행 -> 새 프로파일로 성공 (WRI-R1 포함)
def case_stale_profile_retry(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\nBUNDLE_ID=local.saibi.cwv\ndevice=dev1 online-111\n")
    env = make_env(d, "")
    target_prof = os.path.join(d, "profiles", "cwv.mobileprovision")
    other_prof = os.path.join(d, "profiles", "other.mobileprovision")
    other_team_prof = os.path.join(d, "profiles", "other_team.mobileprovision")
    suffix_prof = os.path.join(d, "profiles", "suffix.mobileprovision")
    write_plist(target_prof, "ABCDE12345.local.saibi.cwv", NOW + 1 * DAY)
    write_plist(other_prof, "ABCDE12345.local.saibi.other", NOW + 1 * DAY)
    write_plist(other_team_prof, "ZZZZZ99999.local.saibi.cwv", NOW + 1 * DAY)
    write_plist(suffix_prof, "ABCDE12345.other.local.saibi.cwv", NOW + 1 * DAY)

    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    fresh_src = os.path.join(d, "fresh.mobileprovision")
    write_plist(app_prof, "ABCDE12345.local.saibi.cwv", NOW + 1 * DAY)
    write_plist(fresh_src, "ABCDE12345.local.saibi.cwv", NOW + 7 * DAY)

    count_file = os.path.join(d, "count")
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '''#!/bin/sh
n=0
[ -f "''' + count_file + '''" ] && n=$(cat "''' + count_file + '''")
n=$((n + 1))
echo "$n" > "''' + count_file + '''"
if [ "$n" -ge 2 ]; then
  cp "''' + fresh_src + '''" "''' + app_prof + '''"
fi
echo "run $n"
exit 0
''')
    env["WRI_REINSTALL_SCRIPT"] = reinstall
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env,
    )
    assert res.returncode == 0, res.stdout
    assert open(count_file).read().strip() == "2"
    assert not os.path.exists(target_prof), "일치하는 CWV 캐시 프로파일이 삭제되어야 함"
    assert os.path.exists(other_prof), "다른 번들 ID 프로파일 보존"
    assert os.path.exists(other_team_prof), "다른 Team ID 프로파일 보존"
    assert os.path.exists(suffix_prof), "유사 접미사 번들 ID 프로파일 보존"
    st = json.load(open(state))["devices"]["dev1"]
    assert st["last_result"] == "ok"


# 4) Team ID 누락 + 유사 접미사 번들 보존 (WRI-R1)
def case_missing_team_safe_delete(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=YOUR_TEAM_ID\nBUNDLE_ID=local.saibi.cwv\ndevice=dev1 online-111\n")
    target_prof = os.path.join(d, "profiles", "cwv.mobileprovision")
    other_team_prof = os.path.join(d, "profiles", "other_team.mobileprovision")
    suffix_prof = os.path.join(d, "profiles", "suffix.mobileprovision")
    write_plist(target_prof, "ABCDE12345.local.saibi.cwv", NOW + 1 * DAY)
    write_plist(other_team_prof, "ZZZZZ99999.local.saibi.cwv", NOW + 1 * DAY)
    write_plist(suffix_prof, "ZZZZZ99999.other.local.saibi.cwv", NOW + 1 * DAY)

    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    fresh_src = os.path.join(d, "fresh.mobileprovision")
    write_plist(app_prof, "ABCDE12345.local.saibi.cwv", NOW + 1 * DAY)
    write_plist(fresh_src, "ABCDE12345.local.saibi.cwv", NOW + 7 * DAY)

    count_file = os.path.join(d, "count")
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '''#!/bin/sh
n=0
[ -f "''' + count_file + '''" ] && n=$(cat "''' + count_file + '''")
n=$((n + 1))
echo "$n" > "''' + count_file + '''"
[ "$n" -ge 2 ] && cp "''' + fresh_src + '''" "''' + app_prof + '''"
exit 0
''')
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert res.returncode == 0, res.stdout
    assert not os.path.exists(target_prof)
    assert os.path.exists(other_team_prof)
    assert os.path.exists(suffix_prof)


# 5) 재시도 시에도 임박 프로파일 재생성 -> 실제 < 5일 검증 후 실패 (WRI-R10)
def case_stale_profile_fails(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=dev1 online-111\n")
    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    stale_src = os.path.join(d, "stale.mobileprovision")
    write_plist(stale_src, "ABCDE12345.local.saibi.cwv", NOW + 1 * DAY)
    count_file = os.path.join(d, "count")
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '''#!/bin/sh
n=0
[ -f "''' + count_file + '''" ] && n=$(cat "''' + count_file + '''")
n=$((n + 1))
echo "$n" > "''' + count_file + '''"
cp "''' + stale_src + '''" "''' + app_prof + '''"
echo "stale $n"
exit 0
''')
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert res.returncode == 1, res.stdout
    assert open(count_file).read().strip() == "2"
    assert "프로파일 만료일 미연장" in res.stdout, res.stdout
    st = json.load(open(state))["devices"]["dev1"]
    assert st["last_result"] == "failed"
    assert st["consecutive_failures"] == 1
    assert os.path.exists(notify_log) and "프로파일 만료일 미연장" in open(notify_log).read()


# 6) 미연결 + 만료 임박 -> 1회 알림, 6시간 이내 쿨다운, 알림 실패 시 쿨다운 미갱신 (WRI-R6)
def case_unreachable_warn_and_notify_fail(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\nNOTIFY_COOLDOWN_HOURS=6\ndevice=dev1 offline-111\n")
    with open(state, "w", encoding="utf-8") as fh:
        json.dump({"devices": {
            "dev1": {"last_success": NOW - 6 * DAY, "expires_at": NOW + 1 * DAY},
        }}, fh)
    # 알림 전송 실패 시 last_notified가 갱신되지 않아야 함
    env_fail = make_env(d, "/usr/bin/true", now=NOW)
    env_fail["FAKE_OSASCRIPT_FAIL"] = "1"
    res0 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env_fail,
    )
    assert res0.returncode == 0 and "알림 전송 실패" in res0.stdout, res0.stdout
    assert "last_notified" not in json.load(open(state))["devices"]["dev1"]

    res1 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true", now=NOW),
    )
    assert res1.returncode == 0, res1.stdout
    assert len(open(notify_log).read().splitlines()) == 1

    res2 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true", now=NOW + 3600),
    )
    assert res2.returncode == 0, res2.stdout
    assert len(open(notify_log).read().splitlines()) == 1

    res3 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true", now=NOW + 7 * 3600),
    )
    assert res3.returncode == 0, res3.stdout
    assert len(open(notify_log).read().splitlines()) == 2


# 7) flock 배타 잠금 (점유 중이면 건너뜀, 해제 후 실행) (WRI-R2)
def case_lock(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    lock_file = os.path.join(d, "wri.lock")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=dev1 online-111\n")
    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    write_plist(app_prof, "ABCDE12345.local.saibi.cwv", NOW + 7 * DAY)
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '#!/bin/sh\necho "ran"\nexit 0\n')

    with open(lock_file, "a+") as lfh:
        fcntl.flock(lfh.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
        res1 = subprocess.run(
            ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall, lock_file=lock_file),
        )
        assert res1.returncode == 0 and "진행 중" in res1.stdout, res1.stdout
        assert not os.path.exists(state)

    res2 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall, lock_file=lock_file),
    )
    assert res2.returncode == 0 and "[성공]" in res2.stdout, res2.stdout


# 8) 타임아웃 시 하위 프로세스 그룹 종료 (WRI-R3)
def case_timeout_kills_pg(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=dev1 online-111\n")
    child_pid_file = os.path.join(d, "child.pid")
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, 'sleep 30 &\necho $! > "' + child_pid_file + '"\nwait\n')
    env = make_env(d, reinstall)
    env["WRI_TIMEOUT_REINSTALL"] = "1"
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env,
    )
    assert res.returncode == 1 and "타임아웃" in res.stdout, res.stdout
    time.sleep(0.3)
    cpid = int(open(child_pid_file).read().strip())
    alive = True
    try:
        os.kill(cpid, 0)
    except OSError:
        alive = False
    assert not alive, "타임아웃 후 하위 프로세스(%d)가 남아 있으면 안 됨" % cpid


# 9) 실패 알림에 CLI 출력의 개인정보가 노출되지 않음 (WRI-R5)
def case_notify_no_secret_leak(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=dev1 online-111\n")
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '#!/bin/sh\necho "error UDID=SECRET-UDID-999 TEAM=ZZZTEAM999"\nexit 1\n')
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert res.returncode == 1, res.stdout
    note = open(notify_log).read()
    assert "SECRET-UDID-999" not in note and "ZZZTEAM999" not in note, note
    assert "빌드/설치 실패" in note, note


# 10) 기기 교체(동일 별칭 + 다른 UDID) 시 상태 초기화, 중복 UDID 거부 (WRI-R4)
def case_udid_change_and_dup(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    write_plist(app_prof, "ABCDE12345.local.saibi.cwv", NOW + 7 * DAY)
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '#!/bin/sh\necho "ok $1"\nexit 0\n')
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=phone online-OLD\n")
    subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        check=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=make_env(d, reinstall),
    )
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=phone online-NEW\n")
    dry = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d, "--dry-run"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert dry.returncode == 0 and "[DUE] phone" in dry.stdout, dry.stdout

    # 중복 UDID 거부
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=p1 online-SAME\ndevice=p2 online-same\n")
    dup = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d, "--dry-run"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert dup.returncode != 0 and "중복 UDID" in dup.stdout, dup.stdout


# 11) 손상된 상태 항목 격리 (WRI-R7)
def case_corrupt_state_isolation(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=broken online-111\ndevice=healthy online-222\n")
    with open(state, "w", encoding="utf-8") as fh:
        json.dump({"devices": {"broken": None, "healthy": {"last_success": NOW - 1 * DAY, "expires_at": NOW + 6 * DAY}}}, fh)
    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    write_plist(app_prof, "ABCDE12345.local.saibi.cwv", NOW + 7 * DAY)
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '#!/bin/sh\necho "ok"\nexit 0\n')
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert res.returncode == 0, res.stdout
    assert "[성공] broken" in res.stdout and "[건너뜀] healthy" in res.stdout, res.stdout


# 12) 별칭 경로 탈출, 대소문자 중복, 공용 로그 보존 (WRI-R12)
def case_alias_and_log_isolation(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=../evil AAA-111\n")
    r1 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d, "--dry-run"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true"),
    )
    assert r1.returncode != 0 and "잘못된 별칭" in r1.stdout, r1.stdout

    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=Phone AAA-111\ndevice=phone BBB-222\n")
    r2 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d, "--dry-run"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true"),
    )
    assert r2.returncode != 0 and "중복 별칭" in r2.stdout, r2.stdout

    # 별칭 history가 공용 wri_history.log를 덮어쓰지 않아야 함
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=history online-111\n")
    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    write_plist(app_prof, "ABCDE12345.local.saibi.cwv", NOW + 7 * DAY)
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '#!/bin/sh\necho "device-only"\nexit 0\n')
    r3 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert r3.returncode == 0, r3.stdout
    assert "[성공] history" in open(os.path.join(d, "wri_history.log")).read()
    assert "device-only" in open(os.path.join(d, "wri_devices", "history.log")).read()


# 13) bootout 실패 시 오류 반환 및 plist 보존 (WRI-R11)
def case_uninstall_bootout_fail(d: str) -> None:
    fake_home = os.path.join(d, "home")
    plist_dir = os.path.join(fake_home, "Library", "LaunchAgents")
    os.makedirs(plist_dir, exist_ok=True)
    plist_path = os.path.join(plist_dir, "local.cwv.auto-reinstall.plist")
    with open(plist_path, "w", encoding="utf-8") as fh:
        fh.write("dummy")
    fake_lc = os.path.join(d, "fake_launchctl.sh")
    write_exec(fake_lc, '#!/bin/sh\necho "permission denied"\nexit 1\n')
    env = make_env(d, "/usr/bin/true")
    env["HOME"] = fake_home
    env["WRI_LAUNCHCTL"] = fake_lc
    res = subprocess.run(
        ["/bin/sh", script, "--uninstall-agent"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=env,
    )
    assert res.returncode == 1 and "해제 실패" in res.stdout, res.stdout
    assert os.path.isfile(plist_path), "해제 실패 시 plist를 유지해야 함"


run_case("dry_run", case_dry_run)
run_case("success", case_success)
run_case("stale_profile_retry", case_stale_profile_retry)
run_case("missing_team_safe_delete", case_missing_team_safe_delete)
run_case("stale_profile_fails", case_stale_profile_fails)
run_case("unreachable_warn_and_notify_fail", case_unreachable_warn_and_notify_fail)
run_case("lock", case_lock)
run_case("timeout_kills_pg", case_timeout_kills_pg)
run_case("notify_no_secret_leak", case_notify_no_secret_leak)
run_case("udid_change_and_dup", case_udid_change_and_dup)
run_case("corrupt_state_isolation", case_corrupt_state_isolation)
run_case("alias_and_log_isolation", case_alias_and_log_isolation)
# 14) 갱신 주기/최소 잔여기간(5일)/경고 시점 분리 (WRI-R8 / D1)
def case_separated_thresholds(d: str) -> None:
    # (a) REFRESH_AFTER_DAYS=3 이어도 3.5일짜리 프로파일은 미연장으로 판정해 재시도 후 실패
    conf = os.path.join(d, "conf_a")
    state = os.path.join(d, "state_a.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\nREFRESH_AFTER_DAYS=3\ndevice=dev1 online-111\n")
    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    mid_src = os.path.join(d, "mid.mobileprovision")
    write_plist(mid_src, "ABCDE12345.local.saibi.cwv", NOW + 3.5 * DAY)
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '#!/bin/sh\ncp "' + mid_src + '" "' + app_prof + '"\nexit 0\n')
    r1 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert r1.returncode == 1 and "프로파일 만료일 미연장" in r1.stdout, r1.stdout

    # (b) REFRESH_AFTER_DAYS=6, WARN_AFTER_DAYS=5.5 -> due가 아니어도 경고 알림 전송
    conf_b = os.path.join(d, "conf_b")
    state_b = os.path.join(d, "state_b.json")
    with open(conf_b, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\nREFRESH_AFTER_DAYS=6\nWARN_AFTER_DAYS=5.5\ndevice=dev2 online-222\n")
    with open(state_b, "w", encoding="utf-8") as fh:
        json.dump({"devices": {
            "dev2": {"last_success": NOW - 5.6 * DAY, "expires_at": NOW + 1.4 * DAY},
        }}, fh)
    r2 = subprocess.run(
        ["/bin/sh", script, "--config", conf_b, "--state", state_b, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true"),
    )
    assert r2.returncode == 0 and "[건너뜀] dev2" in r2.stdout, r2.stdout
    assert os.path.exists(notify_log) and "만료 임박" in open(notify_log).read(), r2.stdout


run_case("uninstall_bootout_fail", case_uninstall_bootout_fail)
run_case("separated_thresholds", case_separated_thresholds)
print("ALL WRI TESTS PASSED (14/14)")
PY
