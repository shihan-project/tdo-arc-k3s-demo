import http.client
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path


class BackendHTTP(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.site = Path(tmp.name)
        shutil.copyfile(Path(__file__).with_name("app.py"), self.site / "app.py")
        self.revision = self.site / "REVISION"
        self.revision.write_text("abc123\n")
        with socket.socket() as sock:
            sock.bind(("127.0.0.1", 0))
            self.port = sock.getsockname()[1]

    def start(self, delay=0):
        self.process = subprocess.Popen(
            [sys.executable, "-c", f"import app; app.main('127.0.0.1', {self.port})"],
            cwd=self.site,
            env={**os.environ, "TMPDIR": str(self.site), "MESSAGE": "lab",
                 "STARTUP_DELAY_SECONDS": str(delay), "PYTHONDONTWRITEBYTECODE": "1"},
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
        )
        self.addCleanup(self.stop)
        self.assertIn("Starting HTTP", self.process.stdout.readline())

    def stop(self):
        self.process.terminate()
        self.process.wait(timeout=3)
        self.process.stdout.close()

    def get(self, path):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=1)
        try:
            conn.request("GET", path)
            response = conn.getresponse()
            return response.status, response.read()
        finally:
            conn.close()

    def wait_for_http(self):
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            try:
                self.get("/healthz")
                return
            except ConnectionRefusedError:
                time.sleep(0.03)
        self.fail("backend never started listening")

    def test_version_and_revision_dependency(self):
        self.start()
        self.wait_for_http()
        status, body = self.get("/version")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body), {"component": "backend", "git_sha": "abc123",
                                             "hostname": socket.gethostname(), "message": "lab"})
        self.assertEqual(self.get("/unknown")[0], 404)
        self.revision.unlink()
        for path, code in [("/readyz", 503), ("/version", 503), ("/healthz", 200)]:
            self.assertEqual(self.get(path)[0], code, path)

    def test_independent_failures_and_recovery(self):
        (self.site / "fail-healthz").touch()  # emptyDir po restarcie kontenera
        self.start()
        self.wait_for_http()
        self.assertEqual(self.get("/healthz")[0], 200)
        for marker, other in [("readyz", "healthz"), ("healthz", "readyz")]:
            flag = self.site / f"fail-{marker}"
            flag.touch()
            self.assertEqual(self.get(f"/{marker}")[0], 503)
            self.assertEqual(self.get(f"/{other}")[0], 200)
            self.assertEqual(self.get("/version")[0], 200)
            flag.unlink()
            self.assertEqual(self.get(f"/{marker}")[0], 200)

    def test_slow_start_precedes_listen(self):
        self.start(delay=1)
        with self.assertRaises(ConnectionRefusedError):
            self.get("/healthz")
        self.wait_for_http()
        self.assertEqual(self.get("/readyz")[0], 200)


if __name__ == "__main__":
    unittest.main()
