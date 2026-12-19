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
import json
import os
import plistlib
import shutil
import stat
import subprocess
import sys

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
# args: -e ... -e ... -e ... -- body title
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

def make_env(case_dir: str, fake_reinstall: str, now: float = NOW, lock_dir: str = "") -> dict:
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
        "WRI_LOCK_DIR": lock_dir or os.path.join(case_dir, "wri.lock"),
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


# 2) 정상 재설치 + expires_at 저장 + 알림 없음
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
    assert abs(st["expires_at"] - int(NOW + 7 * DAY)) <= 2
    assert not os.path.exists(notify_log), "성공 시 알림이 뜨면 안 됨"


# 3) ExpirationDate 미연장 -> 캐시 삭제 후 1회 재실행 -> 새 프로파일로 성공
def case_stale_profile_retry(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\nBUNDLE_ID=local.saibi.cwv\ndevice=dev1 online-111\n")
    env = make_env(d, "")
    target_prof = os.path.join(d, "profiles", "cwv.mobileprovision")
    other_prof = os.path.join(d, "profiles", "other.mobileprovision")
    other_team_prof = os.path.join(d, "profiles", "other_team.mobileprovision")
    write_plist(target_prof, "ABCDE12345.local.saibi.cwv", NOW + 1 * DAY)
    write_plist(other_prof, "ABCDE12345.local.saibi.other", NOW + 1 * DAY)
    write_plist(other_team_prof, "ZZZZZ99999.local.saibi.cwv", NOW + 1 * DAY)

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
    assert os.path.exists(other_prof), "다른 번들 ID 프로파일은 보존되어야 함"
    assert os.path.exists(other_team_prof), "다른 Team ID 프로파일은 보존되어야 함"
    st = json.load(open(state))["devices"]["dev1"]
    assert st["last_result"] == "ok"
    assert abs(st["expires_at"] - int(NOW + 7 * DAY)) <= 2


# 4) 재시도 후에도 ExpirationDate 미연장 -> 실패 기록 및 알림
def case_stale_profile_fails(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=dev1 online-111\n")
    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    write_plist(app_prof, "ABCDE12345.local.saibi.cwv", NOW + 1 * DAY)
    reinstall = os.path.join(d, "reinstall.sh")
    write_exec(reinstall, '#!/bin/sh\necho "stale"\nexit 0\n')
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall),
    )
    assert res.returncode == 1, res.stdout
    st = json.load(open(state))["devices"]["dev1"]
    assert st["last_result"] == "failed"
    assert st["consecutive_failures"] == 1
    assert os.path.exists(notify_log) and "실패" in open(notify_log).read()


# 5) 미연결 + 만료 임박 -> 1회 알림, 6시간 이내 재실행 시 알림 쿨다운
def case_unreachable_warn_cooldown(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\nNOTIFY_COOLDOWN_HOURS=6\ndevice=dev1 offline-111\n")
    with open(state, "w", encoding="utf-8") as fh:
        json.dump({"devices": {
            "dev1": {"last_success": NOW - 6 * DAY, "expires_at": NOW + 1 * DAY},
        }}, fh)
    res1 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true", now=NOW),
    )
    assert res1.returncode == 0, res1.stdout
    assert len(open(notify_log).read().splitlines()) == 1

    # 1시간 뒤 -> 쿨다운 중이므로 알림 추가 없음
    res2 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true", now=NOW + 3600),
    )
    assert res2.returncode == 0, res2.stdout
    assert len(open(notify_log).read().splitlines()) == 1

    # 7시간 뒤 -> 쿨다운 해제되어 알림 추가됨
    res3 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true", now=NOW + 7 * 3600),
    )
    assert res3.returncode == 0, res3.stdout
    assert len(open(notify_log).read().splitlines()) == 2


# 6) 중복 실행 잠금 (살아 있는 PID -> 건너뜀, 죽은 PID -> 회수 후 실행)
def case_lock(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    lock_dir = os.path.join(d, "wri.lock")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=dev1 online-111\n")
    os.makedirs(lock_dir, exist_ok=True)
    with open(os.path.join(lock_dir, "pid"), "w") as fh:
        fh.write("%d\n" % os.getpid())
    reinstall = os.path.join(d, "reinstall.sh")
    app_prof = os.path.join(d, "CWV.app", "embedded.mobileprovision")
    write_plist(app_prof, "ABCDE12345.local.saibi.cwv", NOW + 7 * DAY)
    write_exec(reinstall, '#!/bin/sh\necho "ran"\nexit 0\n')
    res1 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall, lock_dir=lock_dir),
    )
    assert res1.returncode == 0 and "진행 중" in res1.stdout, res1.stdout
    assert not os.path.exists(state)

    # 죽은 PID로 교체 -> 회수 후 정상 실행
    with open(os.path.join(lock_dir, "pid"), "w") as fh:
        fh.write("999999\n")
    res2 = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, reinstall, lock_dir=lock_dir),
    )
    assert res2.returncode == 0 and "[성공]" in res2.stdout, res2.stdout
    assert not os.path.exists(lock_dir)


# 7) 별칭 경로 탈출 거부
def case_bad_alias(d: str) -> None:
    conf = os.path.join(d, "conf")
    state = os.path.join(d, "state.json")
    with open(conf, "w", encoding="utf-8") as fh:
        fh.write("DEVELOPMENT_TEAM=ABCDE12345\ndevice=../evil AAA-111\n")
    res = subprocess.run(
        ["/bin/sh", script, "--config", conf, "--state", state, "--log-dir", d, "--dry-run"],
        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, env=make_env(d, "/usr/bin/true"),
    )
    assert res.returncode != 0 and "잘못된 별칭" in res.stdout, res.stdout


run_case("dry_run", case_dry_run)
run_case("success", case_success)
run_case("stale_profile_retry", case_stale_profile_retry)
run_case("stale_profile_fails", case_stale_profile_fails)
run_case("unreachable_warn_cooldown", case_unreachable_warn_cooldown)
run_case("lock", case_lock)
run_case("bad_alias", case_bad_alias)
print("ALL WRI TESTS PASSED")
PY
