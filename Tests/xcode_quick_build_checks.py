"""Exercise xb's keystrokes in a terminal without sending events to Xcode."""

import errno
import fcntl
import os
from pathlib import Path
import pty
import re
import select
import signal
import struct
import subprocess
import termios
import time


FIXTURE = r'''
source Sources/PromptSupport/xcode-quick-build.zsh
function _banana_xcode_query {
    if [[ ${XB_TEST_DEVICES_ONLY-} == 1 ]]; then
        print -ru2 -- 'Unexpected Xcode workspace query'
        return 1
    fi
    case $1 in
        list) printf '%s\0' '/fixture/Beta App.xcodeproj' 'Beta.xcodeproj' 'Beta Debug' 'iPhone 17' \
            '/fixture/Alpha.xcworkspace' 'Alpha.xcworkspace' 'Alpha Debug' 'My Mac' \
            '/fixture/Delta.xcodeproj' 'Delta' 'Delta Debug' 'My Mac · saved' \
            '/fixture/Gamma.xcodeproj' 'Gamma' 'Gamma Debug' '' ;;
        run)
            case $2 in
                '/fixture/Beta App.xcodeproj') /bin/sleep 0.4; printf 'requested\0\0' ;;
                '/fixture/Delta.xcodeproj') printf 'requested\0\0' ;;
                '/fixture/Gamma.xcodeproj') printf '%s\0' failed 'Gamma launch diagnostic' ;;
                *) printf '%s\0' requested "Run workspace $2" ;;
            esac ;;
        build)
            if [[ -n ${XB_TEST_NONINTERACTIVE-} ]]; then
                (( $# == 2 )) || return 1
            else
                [[ -f ${3-} ]] || return 1
                printf %s queued > "$3"
                /bin/sleep 0.4
                printf %s running > "$3"
                /bin/sleep 0.4
            fi
            printf '%s\0' succeeded "Build workspace $2" ;;
        *) return 1 ;;
    esac
}
function _banana_xcode_device_snapshot {
    if [[ ${XB_TEST_DEVICE_SNAPSHOT-} == mixed ]]; then
        printf '%s\0' status unavailable ok ''
    else
        printf '%s\0' status ok ok '' \
            simulator 'iPhone 17' 'iOS 27.0' 'Booted' \
            device 'Test iPhone' 'iOS 26.5' 'Connected'
    fi
}
if (( $# )); then
    xb "$@"
else
    xb
    print -r 'Picker closed'
fi
'''


def main():
    root = Path(__file__).resolve().parents[1]
    pid, master = pty.fork()
    if pid == 0:
        os.chdir(root)
        fcntl.ioctl(0, termios.TIOCSWINSZ, struct.pack('HHHH', 12, 100, 0, 0))
        os.execve('/bin/zsh', ['zsh', '-df', '-c', FIXTURE], dict(os.environ, TERM='screen-256color'))

    pending = bytearray()

    def read_chunk(timeout):
        ready, _, _ = select.select([master], [], [], timeout)
        if not ready:
            return b''
        try:
            return os.read(master, 4096)
        except OSError as error:
            if error.errno == errno.EIO:
                return b''
            raise

    def read_until(*texts):
        markers = tuple(text.encode() for text in texts)
        deadline = time.monotonic() + 5
        while not all(marker in pending for marker in markers) and time.monotonic() < deadline:
            chunk = read_chunk(max(0, deadline - time.monotonic()))
            if not chunk:
                break
            pending.extend(chunk)
        assert all(marker in pending for marker in markers), pending.decode(errors='replace')
        end = max(pending.index(marker) + len(marker) for marker in markers)
        output = pending[:end].decode()
        del pending[:end]
        return output

    def read_after_result():
        deadline = time.monotonic() + 0.15
        while time.monotonic() < deadline:
            chunk = read_chunk(max(0, deadline - time.monotonic()))
            if not chunk:
                break
            pending.extend(chunk)
        output = pending.decode()
        pending.clear()
        return output

    def menu():
        frame = read_until('Esc Quit')
        assert '\x1b[7m' not in frame, frame
        return re.sub(r'\x1b\[[0-9;]*[A-Za-z]', '', frame)

    def selected(frame, name, destination):
        row = next(line for line in frame.splitlines() if line.strip().startswith('❯ '))
        assert row.split() == ['❯', name, *destination.split()], row
        return row.index(destination)

    def device_rows(frame):
        assert 'Xcode Devices' in frame, frame
        simulators, physical = frame.split('Physical devices', 1)
        assert 'Booted simulators' in simulators, frame
        assert all(value in simulators for value in ('iPhone 17', 'iOS 27.0', 'Booted')), frame
        assert all(value in physical for value in ('Test iPhone', 'iOS 26.5', 'Connected')), frame

    try:
        initial = menu()
        assert 'Run in Xcode' in initial
        assert 'Scheme  Alpha Debug' in initial
        assert 'My Mac · saved' in initial
        assert 'Gamma' in initial and 'Destination unavailable' in initial
        target_column = selected(initial, 'Alpha', 'My Mac')
        os.write(master, b'\x1b[B')
        assert selected(menu(), 'Beta', 'iPhone 17') == target_column
        os.write(master, b'\x1bOA')
        selected(menu(), 'Alpha', 'My Mac')
        os.write(master, b'\x1bOB')
        selected(menu(), 'Beta', 'iPhone 17')
        os.write(master, b'\r')
        after_run = read_until('Run requested') + read_after_result()
        assert not re.search(r'\x1b\[[\d;]*J|\x1b\[\?(?:47|1047|1049)[hl]', after_run), after_run
        assert 'Run in Xcode' not in after_run and 'Esc Quit' not in after_run, after_run
        assert 'xb: Requesting Run' not in after_run, after_run
        assert 'xb: Run requested' not in after_run, after_run

        os.write(master, b'd')
        device_rows(read_until('Esc Back', 'r Refresh'))
        os.write(master, b'r')
        device_rows(read_until('Esc Back', 'r Refresh'))
        os.write(master, b'\x1b')
        after_devices = menu()
        selected(after_devices, 'Beta', 'iPhone 17')
        assert 'Scheme  Beta Debug   ·   Run requested' in after_devices, after_devices

        os.write(master, b'b')
        output = menu()
        queued = output.index('Queued')
        building = output.index('Building', queued)
        build_log = output.index('Build workspace /fixture/Beta App.xcodeproj', building)
        assert re.search(r'\b\d{2}:\d{2}\b', output[queued:build_log]), output
        assert 'Beta.xcodeproj succeeded' in output[build_log:], output
        selected(output, 'Beta', 'iPhone 17')

        os.write(master, b'a')
        output = menu()
        last_build = 0
        for position in range(1, 5):
            last_build = output.index(f'{position}/4', last_build) + 1
        assert '4 succeeded, 0 failed' in output[last_build:], output
        selected(output, 'Beta', 'iPhone 17')

        os.write(master, b'\x1bOA')
        selected(menu(), 'Alpha', 'My Mac')
        os.write(master, b'\r')
        after_logged_run = menu()
        assert 'Run workspace /fixture/Alpha.xcworkspace' in after_logged_run, after_logged_run
        assert 'Scheme  Alpha Debug   ·   Run requested' in after_logged_run, after_logged_run
        selected(after_logged_run, 'Alpha', 'My Mac')

        os.write(master, b'\x1b')
        assert '\x1b[J' in read_until('Picker closed')
        _, exit_status = os.waitpid(pid, 0)
        pid = 0
        assert os.waitstatus_to_exitcode(exit_status) == 0
    finally:
        if pid:
            try:
                os.kill(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            os.waitpid(pid, 0)
        os.close(master)

    def run_noninteractive(*args, check=True, **options):
        return subprocess.run(
            ['/bin/zsh', '-df', '-c', FIXTURE, 'xb checks', *args],
            cwd=root,
            env=dict(os.environ, XB_TEST_NONINTERACTIVE='1', **options),
            capture_output=True,
            text=True,
            check=check,
            timeout=5,
        )

    noninteractive = run_noninteractive('build', '2')
    assert 'Build workspace /fixture/Beta App.xcodeproj' in noninteractive.stdout, noninteractive.stdout
    assert 'Beta.xcodeproj succeeded' in noninteractive.stdout, noninteractive.stdout
    assert not noninteractive.stderr, noninteractive.stderr

    quiet_run = run_noninteractive('run', '3')
    assert not (quiet_run.stdout or quiet_run.stderr), (quiet_run.stdout, quiet_run.stderr)
    logged_run = run_noninteractive('run', '1')
    assert logged_run.stdout == 'Run workspace /fixture/Alpha.xcworkspace\n', logged_run.stdout
    assert not logged_run.stderr, logged_run.stderr
    failed_run = run_noninteractive('run', '4', check=False)
    assert failed_run.returncode == 1, failed_run
    assert 'Gamma launch diagnostic' in failed_run.stdout, failed_run.stdout
    assert 'Gamma failed' in failed_run.stderr, failed_run.stderr

    devices = run_noninteractive('devices', XB_TEST_DEVICES_ONLY='1')
    assert not devices.stderr, devices.stderr
    assert '\x1b[' not in devices.stdout, devices.stdout
    device_rows(devices.stdout)
    mixed_devices = run_noninteractive('devices', XB_TEST_DEVICES_ONLY='1', XB_TEST_DEVICE_SNAPSHOT='mixed')
    simulators, physical = mixed_devices.stdout.split('Physical devices', 1)
    assert 'Simulator status unavailable.' in simulators, mixed_devices.stdout
    assert 'No devices reported by Xcode.' in physical, mixed_devices.stdout

    print('Xcode picker checks passed: arrows, quiet Run, devices, build progress, batch order, and terminal cleanup.')


if __name__ == '__main__':
    main()
