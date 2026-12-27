#!/usr/bin/env python3
"""Stands in for the two Google services Grafana's Cloud Monitoring data source calls: the metadata
server (port 80), which hands out a token, and the Monitoring API (port 443), whose PromQL endpoint is
answered by a Prometheus. A project named acme-denied is refused, as if the role were missing, and
the connection is dropped for one named acme-offline. It also takes the webhooks and lists who got what
at /hooks.
"""

import http.server
import json
import re
import ssl
import threading
import urllib.error
import urllib.parse
import urllib.request

# Metrics that Google writes for one resource type only. A query on any other must say which it means,
# or Google refuses it (docs.cloud.google.com/monitoring/promql/promql-mapping).
SINGLE = re.compile(
    r"(cloudsql|pubsub|router)_googleapis_com:|logging_googleapis_com:(exports|billing)_"
)
METRIC = re.compile(r"([a-z_]+_googleapis_com:\w+)(\{[^}]*\})?")
HOOKS = {}
PROMETHEUS = "http://prometheus:9090/api/v1/query_range"


class Handler(http.server.BaseHTTPRequestHandler):
    def reply(self, code, body, kind="application/json"):
        body = body if isinstance(body, bytes) else body.encode()
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Metadata-Flavor", "Google")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path == "/hooks":
            return self.reply(200, json.dumps(HOOKS))
        path = self.path.split("?")[0]
        if path.endswith("/token"):
            return self.reply(
                200,
                json.dumps(
                    {"access_token": "fake", "expires_in": 3600, "token_type": "Bearer"}
                ),
            )
        if path.endswith("/project/project-id"):
            return self.reply(200, "acme-monitoring", "text/plain")
        if path.endswith("/universe-domain") or path.endswith("/universe_domain"):
            return self.reply(200, "googleapis.com", "text/plain")
        return self.reply(200, "{}")

    def body(self):
        if self.headers.get("Transfer-Encoding") != "chunked":
            return self.rfile.read(int(self.headers.get("Content-Length", 0)))
        data = b""
        while size := int(self.rfile.readline().split(b";")[0], 16):
            data += self.rfile.read(size)
            self.rfile.readline()
        self.rfile.readline()
        return data

    def do_POST(self):
        body = json.loads(self.body() or b"{}")
        if self.path.startswith("/hook/"):
            seen = HOOKS.setdefault(self.path.removeprefix("/hook/"), [])
            seen += [
                [
                    a["labels"].get("service", ""),
                    a["labels"].get("alert", a["labels"]["alertname"]),
                ]
                for a in body.get("alerts", [])
            ]
            return self.reply(200, "{}")
        parts = self.path.split("/")
        if self.headers.get("Authorization") != "Bearer fake":
            return self.reply(
                401, json.dumps({"error": {"code": 401, "status": "UNAUTHENTICATED"}})
            )
        if "projects" not in parts or not self.path.endswith(
            "/location/global/prometheus/api/v1/query_range"
        ):
            return self.reply(
                404, json.dumps({"error": {"code": 404, "status": "NOT_FOUND"}})
            )
        if parts[parts.index("projects") + 1] == "acme-offline":
            return self.connection.close()
        if parts[parts.index("projects") + 1] == "acme-denied":
            return self.reply(
                403,
                json.dumps(
                    {
                        "error": {
                            "code": 403,
                            "message": "Permission denied",
                            "status": "PERMISSION_DENIED",
                        }
                    }
                ),
            )
        for metric, labels in METRIC.findall(body["query"]):
            if not SINGLE.match(metric) and "monitored_resource=" not in labels:
                return self.reply(
                    400,
                    json.dumps(
                        {
                            "status": "error",
                            "errorType": "bad_data",
                            "error": f"{metric} maps to more than one monitored resource type",
                        }
                    ),
                )
        data = urllib.parse.urlencode(
            {k: body[k] for k in ("query", "start", "end", "step")}
        ).encode()
        try:
            with urllib.request.urlopen(PROMETHEUS, data) as r:
                self.reply(200, r.read())
        except urllib.error.HTTPError as e:
            self.reply(e.code, e.read())

    def log_message(self, *_):
        pass


plain = http.server.ThreadingHTTPServer(("", 80), Handler)
secure = http.server.ThreadingHTTPServer(("", 443), Handler)
ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
ctx.load_cert_chain("/tls/cert.pem", "/tls/key.pem")
secure.socket = ctx.wrap_socket(secure.socket, server_side=True)
threading.Thread(target=plain.serve_forever, daemon=True).start()
secure.serve_forever()
