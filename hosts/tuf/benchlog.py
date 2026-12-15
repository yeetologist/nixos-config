"""Durable, fail-closed record of hardware benchmark runs."""
import fcntl
import json
import os
from pathlib import Path
import time


class BenchLog:
    def __init__(self, directory):
        self.directory = Path(directory)
        self.directory.mkdir(parents=True, exist_ok=True, mode=0o700)
        self.lock = (self.directory / 'lock').open('a')
        fcntl.flock(self.lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        self.active = self.directory / 'active.json'
        self.history = self.directory / 'runs.jsonl'

    def sync_dir(self):
        fd = os.open(self.directory, os.O_DIRECTORY | os.O_RDONLY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)

    def event(self, name, **details):
        record = dict(event=name, timestamp=time.time(), **details)
        with self.history.open('a') as f:
            f.write(json.dumps(record) + '\n')
            f.flush()
            os.fsync(f.fileno())
        self.sync_dir()

    def begin(self, **settings):
        if self.active.exists():
            raise RuntimeError(f'Unfinished benchmark: inspect {self.active} before retrying')
        with self.active.open('x') as f:
            json.dump(dict(timestamp=time.time(), boot=Path('/proc/sys/kernel/random/boot_id').read_text().strip(), **settings), f)
            f.flush()
            os.fsync(f.fileno())
        self.sync_dir()
        self.event('started', **settings)

    def finish(self, event='completed', **details):
        self.event(event, **details)
        self.active.unlink(missing_ok=True)
        self.sync_dir()
