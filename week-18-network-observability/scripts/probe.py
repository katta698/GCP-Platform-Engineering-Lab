#!/usr/bin/python3
"""Run on the wk18 client VM. Measures what the firewall does, not what it says.

    python3 /tmp/probe.py pair          # one connection to each port
    python3 /tmp/probe.py burst 20      # 20 connections to each, for sampling

Prints one line per attempt, UTC-stamped, so the output can be committed as
evidence and compared against the log records the same traffic produced.

A denied port TIMES OUT rather than refusing, because the firewall drops the
packet instead of answering. Both ports have a listener, so a timeout here is
the firewall and nothing else - that is the only reason the comparison in the
post means anything.
"""
import socket
import sys
import time

SERVER = "10.218.0.20"
ALLOWED = 8080
DENIED = 8443
TIMEOUT = 4.0


def attempt(port):
    """Return (outcome, seconds). Outcome is one of ok / refused / timeout."""
    started = time.monotonic()
    s = socket.socket()
    s.settimeout(TIMEOUT)
    try:
        s.connect((SERVER, port))
        s.recv(64)
        return "ok", time.monotonic() - started
    except socket.timeout:
        return "timeout", time.monotonic() - started
    except ConnectionRefusedError:
        return "refused", time.monotonic() - started
    except OSError as exc:
        return "error:%s" % exc.errno, time.monotonic() - started
    finally:
        s.close()


def stamp():
    return time.strftime("%H:%M:%S UTC", time.gmtime())


def pair():
    for port in (ALLOWED, DENIED):
        outcome, secs = attempt(port)
        print("%s %s:%d %s %.2fs" % (stamp(), SERVER, port, outcome, secs))


def burst(n):
    for port in (ALLOWED, DENIED):
        counts = {}
        started = time.time()
        for _ in range(n):
            outcome, _secs = attempt(port)
            counts[outcome] = counts.get(outcome, 0) + 1
        summary = " ".join("%s=%d" % kv for kv in sorted(counts.items()))
        print("%s %s:%d attempts=%d %s elapsed=%.1fs"
              % (stamp(), SERVER, port, n, summary, time.time() - started))


if __name__ == "__main__":
    mode = sys.argv[1] if len(sys.argv) > 1 else "pair"
    if mode == "pair":
        pair()
    elif mode == "burst":
        burst(int(sys.argv[2]) if len(sys.argv) > 2 else 20)
    else:
        sys.exit("usage: probe.py pair | burst N")
