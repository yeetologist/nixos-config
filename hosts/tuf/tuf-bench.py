"""Short, fixed-work CPU efficiency comparison for the TUF A15."""
import argparse
import fcntl
from benchlog import BenchLog
import hashlib
import os
from pathlib import Path
import signal
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

RAPL = Path('/sys/class/powercap/intel-rapl:0')
AC = Path('/sys/class/power_supply/ACAD/online')
PROFILE = Path('/sys/firmware/acpi/platform_profile')
BOOST = Path('/sys/devices/system/cpu/cpufreq/boost')
EXPECTED = '8dccb952f0703d20ed08de2b619d6d75a96549f0b61d68e93892758fc9a723f1'


def work():
    # CPython releases the GIL for this OpenSSL operation.
    result = hashlib.pbkdf2_hmac('sha256', b'tuf', b'benchmark', 500000)
    if result.hex() != EXPECTED:
        raise RuntimeError('Incorrect CPU result; stop testing this offset')


def set_curve(binary, steps):
    # Hawk Point MP1 0x4C: signed 20-bit all-core steps, not millivolts.
    value = steps & 0xfffff
    proc = subprocess.run([binary, f'--set-coall={value}'], text=True,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=8)
    if proc.returncode or f'Successfully set coall to {value}' not in proc.stdout.splitlines():
        raise RuntimeError(f'CO {steps} not confirmed: {proc.stdout.strip()}')
    print(f'SMU accepted CO {steps} (no offset readback).')


def environment():
    return tuple(p.read_text().strip() for p in (AC, PROFILE, BOOST))


def temperature():
    for path in Path('/sys/class/hwmon').glob('hwmon*'):
        if (path / 'name').read_text().strip() == 'k10temp':
            return path / 'temp1_input'
    raise RuntimeError('No k10temp sensor')


def measure(label, threads, batches, sensor, state):
    def temp():
        return int(sensor.read_text()) / 1000

    def energy():
        return int((RAPL / 'energy_uj').read_text())

    meter = os.access(RAPL / 'energy_uj', os.R_OK)
    if meter:
        wrap = int((RAPL / 'max_energy_range_uj').read_text())
    peak = start_temp = temp()
    total = 0
    print(f'{label}: {threads} threads × {batches} batches, start {start_temp:.1f}°C')
    with ThreadPoolExecutor(max_workers=threads) as pool:
        previous = energy() if meter else 0
        start = time.monotonic()
        for _ in range(batches):
            if environment() != state:
                raise RuntimeError('AC, platform profile or CPU boost changed')
            if temp() >= 92:
                raise RuntimeError('Reached 92°C cutoff')
            for job in [pool.submit(work) for _ in range(threads)]:
                job.result()
            peak = max(peak, temp())
            if peak >= 92:
                raise RuntimeError('Reached 92°C cutoff')
            if meter:
                current = energy()
                total += (current - previous) % wrap
                previous = current
        elapsed = time.monotonic() - start
    joules = total / 1e6
    detail = f'{joules:.2f} J, {joules/elapsed:.2f} W package' if joules else 'energy unavailable'
    print(f'{label}: {elapsed:.3f} s, {threads*batches/elapsed:.2f} jobs/s, '
          f'{peak:.1f}°C sampled peak, {detail}, all results correct')
    return elapsed, joules


def interrupted(signum, frame):
    raise KeyboardInterrupt


def main(binary, args):
    parser = argparse.ArgumentParser(prog='tuf-bench', description=__doc__)
    parser.add_argument('mode', nargs='?', default='baseline', choices=['baseline', 'compare', 'reset'],
                        help='baseline leaves CO untouched; compare writes 0, offset, then 0; reset writes 0')
    parser.add_argument('--offset', type=int, choices=[-5, -10, -15, -20, -25, -30, -35, -40, -45, -50])
    parser.add_argument('--threads', type=int, default=len(os.sched_getaffinity(0)))
    parser.add_argument('--batches', type=int, default=100)
    opts = parser.parse_args(args)
    if (opts.mode == 'compare') != (opts.offset is not None):
        parser.error('provide --offset only in compare mode, where it is required')
    if not 1 <= opts.threads <= len(os.sched_getaffinity(0)) or not 1 <= opts.batches <= 500:
        parser.error('use 1 to available CPU count threads and 1 to 500 batches')
    directory = Path('/var/lib/tuf-bench') if os.geteuid() == 0 else Path.home() / '.local/state/tuf-bench'
    log = BenchLog(directory)
    if not os.geteuid() and opts.mode != 'reset' and log.active.exists():
        action = 'sudo tuf-bench reset'
        parser.error(f'Interrupted benchmark: {log.active.read_text()}. Inspect {log.history}; run {action} before retrying.')
    if opts.mode != 'baseline':
        if os.geteuid() or '8945H' not in Path('/proc/cpuinfo').read_text() or not Path('/sys/module/ryzen_smu').exists():
            parser.error('requires sudo, Ryzen 9 8945H and ryzen_smu')
        if opts.mode == 'reset':
            set_curve(binary, 0)
            log.finish('manual-reset', offset=0)
            return
    state = environment()
    print('AC={}, profile={}, boost={}'.format(*state))
    sensor = temperature()

    def run(label):
        elapsed, joules = measure(label, opts.threads, opts.batches, sensor, state)
        log.event('measurement', label=label, elapsed=elapsed, joules=joules, boost=state[2])
        return elapsed, joules

    if opts.mode == 'baseline':
        run('Current settings')
        return
    if state[0] != '1' or not os.access(RAPL / 'energy_uj', os.R_OK):
        parser.error('compare requires AC power and readable package energy')
    print('Save work first: unstable offsets can crash the machine. This replaces any prior CO with 0.')
    if input(f'Type {opts.offset} to compare against CO 0: ').strip() != str(opts.offset):
        parser.error('cancelled, no changes made')
    for sig in (signal.SIGTERM, signal.SIGHUP):
        signal.signal(sig, interrupted)
    log.begin(mode='compare', requested_offset=opts.offset, boost=state[2], profile=state[1],
              threads=opts.threads, batches=opts.batches)
    set_curve(binary, 0)
    initial = int(sensor.read_text())
    base_time, base_energy = run('CO 0')
    print('Cooling down...')
    deadline = time.monotonic() + 120
    while int(sensor.read_text()) > initial + 3000:
        if time.monotonic() >= deadline:
            raise RuntimeError('Cooldown timed out; retry on an idle machine')
        time.sleep(1)
    if environment() != state:
        raise RuntimeError('Power settings changed')
    try:
        log.event('applying', offset=opts.offset)
        set_curve(binary, opts.offset)
        elapsed, energy = run(f'CO {opts.offset}')
    finally:
        for sig in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            signal.signal(sig, signal.SIG_IGN)
        try:
            set_curve(binary, 0)
        except Exception:
            print('RESET FAILED. Reboot before doing other work.', file=sys.stderr)
            raise
    log.finish(reset_offset=0)
    print(f'Time change: {elapsed/base_time-1:+.1%}')
    if energy and base_energy:
        print(f'Package energy change: {energy/base_energy-1:+.1%}')
    print('One synthetic test does not establish stability or prove voltage changed.')


if __name__ == '__main__':
    try:
        # The system coordinator and this root benchmark share an exclusive lease.
        if os.geteuid() == 0:
            with open('/run/tuf-control.lock', 'a') as lease:
                fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
                main(sys.argv[1], sys.argv[2:])
        else:
            main(sys.argv[1], sys.argv[2:])
    except (KeyboardInterrupt, EOFError, OSError, RuntimeError, subprocess.TimeoutExpired) as exc:
        sys.exit(f'Stopped: {exc or type(exc).__name__}')
