"""Build the APK, retrying once after a Maven/Gradle HTTP 429.

Keep the actual compiler exit code. Never retry a plain compile/test failure.
Do not rotate IPs, change repositories or remove the Gradle cache.
"""
import re
import subprocess
import time

COMMAND = ["flutter", "build", "apk", "--debug"]
RATE_LIMIT = re.compile(r"(?:status code\s+429\b|HTTP(?:/\d(?:\.\d)?)?\s+429\b|429\s+Too Many Requests)", re.I)
BACKOFF_SECONDS = 120


def attempt():
    limited = False
    with subprocess.Popen(COMMAND, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True,
                          errors="replace", bufsize=1) as process:
        assert process.stdout is not None
        for line in process.stdout:
            print(line, end="", flush=True)
            if RATE_LIMIT.search(line):
                limited = True
        return process.wait(), limited


def build(run=attempt, sleep=time.sleep):
    code, limited = run()
    if code == 0 or not limited:
        return code
    print(f"::warning::HTTP 429 during dependency resolution; backing off for {BACKOFF_SECONDS} seconds before one retry.", flush=True)
    sleep(BACKOFF_SECONDS)
    code, limited = run()
    if code != 0 and limited:
        print("::error::HTTP 429 persists. Stop retrying; rerun manually after the repository rate limit clears.", flush=True)
    return code


if __name__ == "__main__":
    raise SystemExit(build())
