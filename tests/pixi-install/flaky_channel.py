#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 CERN for the benefit of the SHiP Collaboration
#
# SPDX-License-Identifier: LGPL-3.0-or-later

"""Serve a conda channel with one package whose first downloads break off.

usage: flaky_channel.py PORT DIRECTORY [FAILURES]

Writes a pixi workspace using the channel to DIRECTORY, then serves it. The
first FAILURES downloads of the package stop halfway, like the dropped
connections that fail real jobs. Without FAILURES, they do so for as long as
there is a file called "broken" in DIRECTORY.
"""

import hashlib
import http.server
import io
import json
import pathlib
import sys
import tarfile

PACKAGE = "flaky-1.0-0.tar.bz2"


def make_package():
    """A conda package holding one incompressible file."""
    index = {"name": "flaky", "version": "1.0", "build": "0", "build_number": 0,
             "depends": [], "subdir": "noarch", "noarch": "generic"}
    data = b"".join(hashlib.sha256(bytes([i % 256, i // 256])).digest() for i in range(20000))
    paths = {"paths_version": 1, "paths": [
        {"_path": "share/flaky", "path_type": "hardlink",
         "sha256": hashlib.sha256(data).hexdigest(), "size_in_bytes": len(data)}]}
    files = {"info/index.json": json.dumps(index).encode(),
             "info/paths.json": json.dumps(paths).encode(),
             "info/files": b"share/flaky\n", "share/flaky": data}
    buffer = io.BytesIO()
    with tarfile.open(fileobj=buffer, mode="w:bz2") as tar:
        for name, content in files.items():
            info = tarfile.TarInfo(name)
            info.size = len(content)
            tar.addfile(info, io.BytesIO(content))
    return index, buffer.getvalue()


def main():
    port, directory = int(sys.argv[1]), pathlib.Path(sys.argv[2])
    left = int(sys.argv[3]) if len(sys.argv) > 3 else None
    index, package = make_package()
    record = index | {"size": len(package), "sha256": hashlib.sha256(package).hexdigest(),
                      "md5": hashlib.md5(package).hexdigest()}
    repodata = {"info": {"subdir": "noarch"}, "packages": {PACKAGE: record},
                "packages.conda": {}, "repodata_version": 1}

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_HEAD(self):
            self.reply(body=False)

        def do_GET(self):
            self.reply(body=True)

        def reply(self, body):
            nonlocal left
            if self.path.endswith("noarch/repodata.json"):
                content = json.dumps(repodata).encode()
            elif self.path.endswith("/repodata.json"):
                content = json.dumps({"packages": {}, "packages.conda": {}}).encode()
            elif self.path.endswith(PACKAGE):
                content = package
            else:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            broken = (directory / "broken").exists() if left is None else left > 0
            if body and self.path.endswith(PACKAGE) and broken:
                if left is not None:
                    left -= 1
                print("breaking off a download", flush=True)
                content = content[:len(content) // 2]
                self.close_connection = True
            if body:
                self.wfile.write(content)

    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler)
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "pixi.toml").write_text(f"""[workspace]
name = "flaky-test"
channels = ["http://127.0.0.1:{port}/channel"]
platforms = ["linux-64"]

[dependencies]
flaky = "*"
""")
    print("serving", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
