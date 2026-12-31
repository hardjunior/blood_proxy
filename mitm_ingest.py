"""mitmproxy addon that forwards captured HTTP/HTTPS flows to the blood_proxy portal.

Usage:
    mitmweb -s mitm_ingest.py --set blood_ingest_url=http://127.0.0.1:8080/api/ingest
"""

from __future__ import annotations

import json
import threading
import urllib.error
import urllib.request
from mitmproxy import ctx, http


def _send_async(url: str, payload: dict) -> None:
    def _post() -> None:
        try:
            data = json.dumps(payload).encode("utf-8")
            req = urllib.request.Request(
                url,
                data=data,
                headers={"Content-Type": "application/json"},
                method="POST",
            )
            with urllib.request.urlopen(req, timeout=1.5):
                pass
        except (urllib.error.URLError, TimeoutError, OSError):
            # Portal may be closed; never interrupt browsing traffic.
            pass

    threading.Thread(target=_post, daemon=True).start()


def _format_request(flow: http.HTTPFlow) -> tuple[str, int, bool]:
    req = flow.request
    lines = [f"{req.method} {req.scheme}://{req.pretty_host}:{req.port}{req.path} {req.http_version}"]
    for k, v in req.headers.items(multi=True):
        lines.append(f"{k}: {v}")
    head = "\r\n".join(lines) + "\r\n\r\n"
    raw_body = req.raw_content or b""
    is_bin = False
    try:
        body_text = raw_body.decode("utf-8")
    except UnicodeDecodeError:
        is_bin = True
        body_text = raw_body.decode("utf-8", errors="replace")
    return head + body_text, len(head.encode("utf-8")) + len(raw_body), is_bin


def _format_response(flow: http.HTTPFlow) -> tuple[int, str, int, bool]:
    resp = flow.response
    if resp is None:
        return 0, "", 0, False
    reason = resp.reason or ""
    lines = [f"{resp.http_version} {resp.status_code} {reason}".rstrip()]
    for k, v in resp.headers.items(multi=True):
        lines.append(f"{k}: {v}")
    head = "\r\n".join(lines) + "\r\n\r\n"
    try:
        decoded = resp.content or b""
    except ValueError:
        decoded = resp.raw_content or b""
    is_bin = False
    try:
        body_text = decoded.decode("utf-8")
    except UnicodeDecodeError:
        is_bin = True
        body_text = decoded.decode("utf-8", errors="replace")
    return resp.status_code, head + body_text, len(head.encode("utf-8")) + len(decoded), is_bin


class BloodIngestAddon:
    def load(self, loader) -> None:
        loader.add_option(
            name="blood_ingest_url",
            typespec=str,
            default="http://127.0.0.1:8080/api/ingest",
            help="blood_proxy local ingest endpoint URL",
        )

    def response(self, flow: http.HTTPFlow) -> None:
        if flow.request.pretty_host in ("127.0.0.1", "localhost") and flow.request.port == 8080:
            return
        if flow.request.pretty_host == "mitm.it":
            return
        url = ctx.options.blood_ingest_url.strip()
        if not url:
            return
        raw_req, req_len, req_bin = _format_request(flow)
        status, raw_resp, resp_len, resp_bin = _format_response(flow)
        payload = {
            "method": flow.request.method,
            "host": flow.request.pretty_host,
            "port": int(flow.request.port),
            "target": flow.request.path,
            "status": int(status),
            "req_bytes": int(req_len),
            "resp_bytes": int(resp_len),
            "is_binary": bool(req_bin or resp_bin),
            "decoded_chunked": "chunked" in (flow.response.headers.get("transfer-encoding", "").lower() if flow.response else ""),
            "raw_request": raw_req[:65536],
            "raw_response": raw_resp[:131072],
        }
        _send_async(url, payload)


addons = [BloodIngestAddon()]
