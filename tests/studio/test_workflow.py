from hashlib import sha256
import io
from pathlib import Path
import shutil
import sys
import tempfile
from types import SimpleNamespace
import unittest
from urllib.parse import urlencode
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "ext-kit/werkzeuge"))
from kit.studio import handler_fuer


class Request:
    """Run the actual HTTP request handler without opening a socket."""

    def __init__(self, data):
        self.input = io.BytesIO(data)
        self.output = bytearray()

    def settimeout(self, timeout):
        pass

    def makefile(self, mode, size):
        return self.input

    def sendall(self, data):
        self.output.extend(data)


class StudioWorkflow(unittest.TestCase):
    def setUp(self):
        temp = self.enterContext(tempfile.TemporaryDirectory())
        self.project = Path(temp) / "Arbeitsordner"
        shutil.copytree(ROOT / "ext-kit/beispiel/Meine-Erweiterung", self.project)
        self.handler = handler_fuer(self.project, "test-token")
        self.server = SimpleNamespace(server_port=8199)

    def send(self, method, route, host="127.0.0.1:8199", **fields):
        form = urlencode(fields).encode()
        header = (
            f"{method} {route} HTTP/1.1\r\nHost: {host}\r\n"
            "Content-Type: application/x-www-form-urlencoded\r\n"
            f"Content-Length: {len(form)}\r\nConnection: close\r\n\r\n"
        )
        request = Request(header.encode() + form)
        self.handler(request, ("127.0.0.1", 55000), self.server)
        return bytes(request.output).split(b"\r\n\r\n", 1)

    def test_build_export_and_keep_the_last_valid_download(self):
        self.assertIn(b"404 Not Found", self.send("GET", "/export.zip")[0])
        self.assertIn(b"403 Forbidden", self.send("POST", "/export")[0])
        self.assertIn(b"200 OK", self.send("POST", "/bauen", token="test-token")[0])
        self.assertTrue((self.project / "_bau/paket/MistriaTogetherExt/manifest.json").is_file())
        self.assertEqual(len(list((self.project / "Sicherungen").glob("*.zip"))), 1)

        header, page = self.send("POST", "/export", token="test-token")
        self.assertIn(b"400 Bad Request", header)
        self.assertIn(b"Spielinhalte geholt", page)
        catalog = self.project / "spielinhalte/ids/pruefsummen.txt"
        catalog.parent.mkdir(parents=True)
        catalog.write_text("0" * 40 + "\t" + "1" * 40 + "\tanimations/x.png\n", encoding="utf-8")
        self.assertIn(b"200 OK", self.send("POST", "/export", token="test-token")[0])
        self.assertIn(b"403 Forbidden", self.send("GET", "/export.zip", host="other.invalid")[0])

        header, zipped = self.send("GET", "/export.zip")
        self.assertIn(b"Content-Type: application/zip", header)
        with ZipFile(io.BytesIO(zipped)) as bundle:
            self.assertIsNone(bundle.testzip())
            self.assertTrue(any(p.endswith("/SHA256SUMS.txt") for p in bundle.namelist()))
            self.assertTrue(any(p.endswith("/MistriaTogetherExt/manifest.json") for p in bundle.namelist()))

        (self.project / "erweiterung.toml").write_text("kaputt = [", encoding="utf-8")
        self.assertIn(b"400 Bad Request", self.send("POST", "/bauen", token="test-token")[0])
        self.assertIn(b"400 Bad Request", self.send("POST", "/export", token="test-token")[0])
        self.assertEqual(self.send("GET", "/export.zip")[1], zipped)

    def test_edit_source_and_refuse_stale_revisions_and_other_paths(self):
        name = "tabellen/story.toml"
        source = self.project / name
        route = "/datei?" + urlencode({"name": name})
        original = source.read_bytes()
        revision = sha256(original).hexdigest()

        header, page = self.send("GET", route)
        self.assertIn(b"200 OK", header)
        self.assertIn(revision.encode(), page)
        text = original.decode("utf-8-sig") + "\n# </textarea><script>draft</script>\n"
        header, page = self.send("POST", "/speichern", token="test-token", datei=name, fassung=revision, inhalt=text)
        self.assertIn(b"200 OK", header)
        self.assertIn(b"&lt;/textarea&gt;&lt;script&gt;draft", page)
        self.assertEqual(source.read_text(encoding="utf-8-sig"), text)

        draft = "my unsaved draft"
        header, page = self.send("POST", "/speichern", token="test-token", datei=name, fassung=revision, inhalt=draft)
        self.assertIn(b"400 Bad Request", header)
        self.assertIn(draft.encode(), page)
        self.assertEqual(source.read_text(encoding="utf-8-sig"), text)

        outside = self.project.parent / "outside.toml"
        outside.write_text("a = 1", encoding="utf-8")
        for path in ("../outside.toml", "_bau/paket/manifest.json"):
            self.assertIn(b"404 Not Found", self.send("GET", "/datei?" + urlencode({"name": path}))[0])
            self.assertIn(b"404 Not Found", self.send("POST", "/speichern", token="test-token", datei=path, fassung="", inhalt="a = 2")[0])
        self.assertEqual(outside.read_text(encoding="utf-8"), "a = 1")
