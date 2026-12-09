"""Priority admission for the server's one heavy job, held by an inherited flock."""

from __future__ import annotations

import argparse
import fcntl
import json
import os
import select
import struct
import sys
import time
from collections.abc import Callable, Iterator
from contextlib import ExitStack, contextmanager, suppress
from pathlib import Path
from typing import TypedDict

WAIT_SECONDS = 14400
# The build helper publishes its phase and the server's monotonic start time to
# the workbench supervisor through an inherited, anonymous file.
BUILD_PHASE = struct.Struct("?d")
PRIORITIES = ("site-update", "workbench", "download-data", "build", "tests", "cleanup")


class Identity(TypedDict):
    pid: int
    start: str | None
    label: str


class Waiter(TypedDict):
    slot: int
    priority: str


class State(TypedDict):
    holder: Identity | None
    waiters: list[Waiter]


def _read(path: Path) -> str:
    with suppress(FileNotFoundError):
        return path.read_text(encoding="utf-8")
    return ""


def _process(pid: int) -> list[str]:
    # Field 3 (state) through field 22 (start ticks). The command name may contain ')'.
    with suppress(FileNotFoundError, ProcessLookupError, PermissionError):
        stat = Path(f"/proc/{pid}/stat").read_text(encoding="utf-8", errors="replace")
        return stat.rpartition(")")[2].split()
    return []


def identity(label: str, pid: int) -> Identity:
    process = _process(pid)
    return {"pid": pid, "start": process[19] if process else None, "label": label}


def _alive(entry: Identity) -> bool:
    try:
        os.kill(entry["pid"], 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        pass
    if entry["start"] is None:  # /proc is unavailable on some development machines.
        return True
    process = _process(entry["pid"])
    return bool(process and process[0] not in ("Z", "X") and process[19] == entry["start"])


def _priority(waiter: Waiter) -> int:
    return PRIORITIES.index(waiter["priority"])


def ordered(waiters: list[Waiter]) -> list[Waiter]:
    # Python's sort is stable, so ties keep the order of registration.
    return sorted(waiters, key=_priority)


def _try_lock(fd: int) -> bool:
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return False
    return True


class Queue:
    def __init__(self, path: Path) -> None:
        self.path = path.resolve()
        self.queue = self.path.with_name(self.path.name + ".queue.v2")
        # The shared directory already has the group's permissions. Its flock guards
        # only registration and admission, independently of the running job's flock.
        self.guard = self.path.parent
        self.temp = self.path.with_name(self.queue.name + ".tmp")

    def lease(self, slot: int) -> Path:
        return self.path.with_name(f"{self.path.name}.wait-{slot}")

    def waiting(self, entry: Waiter) -> bool:
        with self.lease(entry["slot"]).open("rb") as lease:
            return not _try_lock(lease.fileno())

    @contextmanager
    def state(self) -> Iterator[State]:
        guard = os.open(self.guard, os.O_RDONLY | os.O_DIRECTORY)
        try:
            fcntl.flock(guard, fcntl.LOCK_EX | fcntl.LOCK_NB)
            before = _read(self.queue)
            state: State = json.loads(before) if before else {"holder": None, "waiters": []}
            state["waiters"] = [w for w in state["waiters"] if self.waiting(w)]
            yield state
            after = json.dumps(state)
            if after != before:
                self.temp.unlink(missing_ok=True)
                with self.temp.open("x", encoding="utf-8") as temp:
                    temp.write(after)
                    os.fchmod(temp.fileno(), 0o640)
                self.temp.replace(self.queue)
        finally:
            os.close(guard)

    def set_holder(self, label: str) -> None:
        """Best-effort label when a detached keeper takes over the descriptor."""
        with suppress(BlockingIOError), self.state() as state:
            state["holder"] = identity(label, os.getpid())

    def register(self, state: State, priority: str, stack: ExitStack) -> Waiter:
        occupied = {w["slot"] for w in state["waiters"]}
        slot = next(n for n in range(len(occupied) + 1) if n not in occupied)
        # Recycle idle slots atomically. Until the rename even a crash under umask
        # 077 leaves the previous published lease readable by the group.
        self.temp.unlink(missing_ok=True)
        lease = stack.enter_context(self.temp.open("x"))
        os.fchmod(lease.fileno(), 0o640)
        fcntl.flock(lease, fcntl.LOCK_EX)
        self.temp.replace(self.lease(slot))
        entry: Waiter = {"slot": slot, "priority": priority}
        state["waiters"] = ordered([*state["waiters"], entry])
        return entry

    def acquire(
        self,
        fd: int,
        priority: str,
        label: str,
        wait: float = WAIT_SECONDS,
        *,
        owner: int | None = None,
        report: Callable[[str], None] = print,
        pause: Callable[[float], None] = time.sleep,
    ) -> None:
        deadline = time.monotonic() + wait
        entry = None
        last_line, next_report = "", 0.0
        with ExitStack() as stack:
            while True:
                who, higher = "unknown", "unknown"
                with suppress(BlockingIOError), self.state() as state:
                    if entry is None:
                        entry = self.register(state, priority, stack)
                    if wait > 0 and time.monotonic() >= deadline:
                        break
                    if state["waiters"][0] == entry and _try_lock(fd):
                        state["holder"] = identity(label, owner or os.getpid())
                        state["waiters"].remove(entry)
                        return
                    holder = state["holder"]
                    if holder and _alive(holder):
                        who = holder["label"]
                    higher = str(sum(_priority(w) < _priority(entry) for w in state["waiters"]))
                line = (
                    f"Waiting for agent lock {self.path} "
                    f"holder={who} priority={priority} higher waiters={higher}"
                )
                now = time.monotonic()
                if line != last_line or now >= next_report:
                    report(line)
                    last_line, next_report = line, now + 30
                pause(max(0, min(0.25, deadline - now)))
                if time.monotonic() >= deadline:
                    break
        raise TimeoutError(f"the lock {self.path} was not free within {wait:g} s")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("path", type=Path)
    parser.add_argument("priority", choices=PRIORITIES)
    parser.add_argument("label")
    parser.add_argument("fd", type=int, help="lock file descriptor opened by the calling shell")
    parser.add_argument("--wait", type=float, default=WAIT_SECONDS)
    args = parser.parse_args(argv)
    parent = os.getppid()

    clock = os.environ.get("WORKBENCH_BUILD_CLOCK")
    admission = os.environ.get("WORKBENCH_ADMISSION_FD")

    def phase(acquired: bool) -> None:
        if clock is not None:
            os.pwrite(int(clock), BUILD_PHASE.pack(acquired, time.monotonic()), 0)

    def pause(seconds: float) -> None:
        if admission is None:
            time.sleep(seconds)
        elif select.select([int(admission)], [], [], seconds)[0]:
            raise InterruptedError("the caller went away while waiting for the agent lock")
        if os.getppid() != parent:
            raise InterruptedError("the calling shell ended while waiting for the agent lock")

    try:
        pause(0)
        phase(False)
        Queue(args.path).acquire(
            args.fd,
            args.priority,
            args.label,
            min(args.wait, float(os.environ.get("WORKBENCH_LOCK_WAIT", args.wait))),
            owner=parent,
            report=lambda line: print(line, file=sys.stderr, flush=True),
            pause=pause,
        )
        pause(0)
        phase(True)
    except OSError as error:
        print(f"E: {error}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
