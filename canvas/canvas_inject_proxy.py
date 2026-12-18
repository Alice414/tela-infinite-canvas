# -*- coding: utf-8 -*-
"""Independent Tela canvas injection proxy.

This file is intentionally outside Tela's integrity-managed frontend files.
It reverse-proxies the official Tela worker and injects the canvas entry into
the HTML response only. The on-disk index.html/main.js remain untouched.
"""
from __future__ import annotations

import gzip
import http.client
import json
import os
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
import urllib.request
import zlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

ROOT = Path(__file__).resolve().parent
LISTEN_HOST = "127.0.0.1"
LISTEN_PORT = int(os.environ.get("TELA_CANVAS_PROXY_PORT", "17860"))
UPSTREAM_HOST = "127.0.0.1"
UPSTREAM_PORT = int(os.environ.get("TELA_INTERNAL_PORT", "17862"))
CANVAS_VERSION = "20261217q"
STARTED_AT = time.monotonic()
_NO_PROXY_OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))

try:
    sys.stdout.reconfigure(line_buffering=True)
    sys.stderr.reconfigure(line_buffering=True)
except Exception:
    pass


def _log(message: str) -> None:
    print(f"[canvas-proxy {time.monotonic() - STARTED_AT:6.1f}s] {message}", flush=True)

HOP_BY_HOP = {
    "connection", "keep-alive", "proxy-authenticate", "proxy-authorization",
    "te", "trailers", "transfer-encoding", "upgrade", "host", "content-length",
}

CANVAS_CSS = f'<link rel="stylesheet" href="/static/tela-canvas.css?v={CANVAS_VERSION}">'
CANVAS_JS = f'<script src="/static/tela-canvas.js?v={CANVAS_VERSION}" defer></script>'
CANVAS_BUTTON = (
    '<button class="task-tab" id="tab-canvas" title="LibTV 风格无限画布" '
    'onclick="if (typeof window.openTelaCanvas === \'function\') window.openTelaCanvas();">'
    '∞ 无限画布</button>'
)
CANVAS_BOOT = r'''
<script>
(function () {
  function canvasIsOpen() {
    var overlay = document.getElementById('telaCanvasOverlay');
    return !!overlay && getComputedStyle(overlay).display !== 'none';
  }

  function navButtonIsVisible() {
    var btn = document.getElementById('tab-canvas');
    if (!btn) return false;
    var rect = btn.getBoundingClientRect();
    var style = getComputedStyle(btn);
    return rect.width > 0 && rect.height > 0 &&
      style.display !== 'none' && style.visibility !== 'hidden' && style.opacity !== '0';
  }

  function ensureFloatingButton() {
    var fab = document.getElementById('tc-floating-entry');
    if (!fab) {
      fab = document.createElement('button');
      fab.id = 'tc-floating-entry';
      fab.type = 'button';
      fab.title = '打开 Tela 无限画布';
      fab.textContent = '∞ 画布';
      fab.setAttribute('aria-label', '打开 Tela 无限画布');
      fab.style.cssText = [
        'position:fixed', 'right:18px', 'bottom:18px', 'z-index:2147483646',
        'padding:11px 18px', 'border-radius:999px',
        'border:1px solid rgba(151,166,255,.55)',
        'background:linear-gradient(135deg,#5b6cff,#8a5cff)',
        'color:#fff', 'font:700 14px/1 system-ui,"Microsoft YaHei",sans-serif',
        'box-shadow:0 12px 34px rgba(65,75,220,.42)', 'cursor:pointer',
        'display:none', 'align-items:center', 'gap:6px'
      ].join(';');
      fab.addEventListener('click', function () {
        if (typeof window.openTelaCanvas === 'function') {
          window.openTelaCanvas();
        } else {
          location.reload();
        }
      });
      (document.body || document.documentElement).appendChild(fab);
    }

    var shouldShow = !canvasIsOpen() && !navButtonIsVisible();
    fab.style.display = shouldShow ? 'inline-flex' : 'none';
  }

  function ensureCanvasButton() {
    var nav = document.querySelector('.task-tabs');
    if (nav && !document.getElementById('tab-canvas')) {
      var btn = document.createElement('button');
      btn.className = 'task-tab';
      btn.id = 'tab-canvas';
      btn.title = 'LibTV 风格无限画布';
      btn.textContent = '∞ 无限画布';
      btn.addEventListener('click', function () {
        if (typeof window.openTelaCanvas === 'function') window.openTelaCanvas();
      });
      nav.appendChild(btn);
    }
    ensureFloatingButton();
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', ensureCanvasButton, { once: true });
  } else {
    ensureCanvasButton();
  }
  setInterval(ensureFloatingButton, 500);
  new MutationObserver(ensureCanvasButton).observe(document.documentElement, {
    childList: true, subtree: true, attributes: true, attributeFilter: ['style', 'class']
  });
})();
</script>
'''


_upstream_lock = threading.Lock()
_upstream_cache = {"port": None, "checked_at": 0.0}
_tela_child = None
_tela_start_lock = threading.Lock()


def _port_open(host: str, port: int, timeout: float = 0.5) -> bool:
    try:
        with socket.create_connection((host, port), timeout=timeout):
            return True
    except OSError:
        return False


def _is_tela_port(port: int, timeout: float = 1.5) -> bool:
    if not _port_open(UPSTREAM_HOST, port, timeout=0.25):
        return False
    try:
        with _NO_PROXY_OPENER.open(
            f"http://{UPSTREAM_HOST}:{port}/api/status", timeout=timeout
        ) as resp:
            body = resp.read(4096)
            return resp.status == 200 and (b'"version"' in body or b'"boot_id"' in body)
    except Exception:
        pass

    # 不同 Tela 版本的状态接口字段可能不同；首页能返回 Tela 前端也可作为兜底。
    try:
        with _NO_PROXY_OPENER.open(
            f"http://{UPSTREAM_HOST}:{port}/", timeout=timeout
        ) as resp:
            body = resp.read(8192).lower()
            return resp.status == 200 and (b'id="root"' in body or b'tela' in body)
    except Exception:
        return False


def _discover_upstream_port(fast: bool = False) -> int | None:
    candidates = []
    env_port = int(os.environ.get("TELA_INTERNAL_PORT", "0") or 0)
    if env_port:
        candidates.append(env_port)
    candidates.append(UPSTREAM_PORT)
    candidates.append(17860)
    if not fast:
        candidates.extend(range(17861, 17890))
    seen = set()
    for port in candidates:
        if port in seen or port == LISTEN_PORT:
            continue
        seen.add(port)
        if _is_tela_port(port):
            return port
    return None


def _invalidate_upstream_cache() -> None:
    with _upstream_lock:
        _upstream_cache["port"] = None
        _upstream_cache["checked_at"] = 0.0


def _resolve_upstream_port(force: bool = False) -> int:
    now = time.monotonic()
    with _upstream_lock:
        if not force and _upstream_cache["port"] and now - _upstream_cache["checked_at"] < 5:
            return int(_upstream_cache["port"])
        port = _discover_upstream_port(fast=not force)
        if port is None:
            port = UPSTREAM_PORT
        _upstream_cache["port"] = port
        _upstream_cache["checked_at"] = now
        return port


def _start_tela_worker() -> subprocess.Popen | None:
    if _discover_upstream_port(fast=True):
        return None
    python = ROOT / "python_embeded" / "python.exe"
    if not python.exists():
        python = Path(sys.executable)
    log_dir = ROOT / "outputs" / "logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    log = open(log_dir / "canvas-proxy-tela.log", "ab")
    env = os.environ.copy()
    env["TELA_PORT"] = str(UPSTREAM_PORT)
    env["TELA_INTERNAL_PORT"] = str(UPSTREAM_PORT)
    env["TELA_NO_BROWSER"] = "1"
    env["PYTHONUTF8"] = "1"
    env["PYTHONIOENCODING"] = "utf-8"
    env["PYTHONUNBUFFERED"] = "1"
    _log(f"starting Tela worker: {python} {ROOT / 'run_tela.py'} --worker")
    return subprocess.Popen(
        [str(python), str(ROOT / "run_tela.py"), "--worker"],
        cwd=str(ROOT), env=env, stdout=log, stderr=subprocess.STDOUT,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )


def wait_for_tela(timeout: float = 45.0) -> bool:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if _discover_upstream_port(fast=True):
            return True
        time.sleep(1.0)
    return _discover_upstream_port(fast=False) is not None


def ensure_tela_worker() -> subprocess.Popen | None:
    global _tela_child
    with _tela_start_lock:
        if _discover_upstream_port(fast=True):
            return None
        if _tela_child is not None and _tela_child.poll() is None:
            return _tela_child
        _tela_child = _start_tela_worker()
        if _tela_child is not None:
            _log(f"Tela worker pid={_tela_child.pid} on {UPSTREAM_PORT}")
        return _tela_child


def _decode_html(body: bytes, encoding: str) -> bytes:
    encoding = (encoding or "").lower()
    if encoding == "gzip":
        return gzip.decompress(body)
    if encoding == "deflate":
        try:
            return zlib.decompress(body)
        except zlib.error:
            return zlib.decompress(body, -zlib.MAX_WBITS)
    if encoding == "br":
        try:
            import brotli  # type: ignore
            return brotli.decompress(body)
        except Exception:
            return body
    return body


def _inject_html(body: bytes) -> bytes:
    html = body.decode("utf-8", errors="replace")

    # 旧版本可能已经把带版本号的资源标签写进页面；强制更新查询参数，避免浏览器继续使用旧缓存。
    html = re.sub(
        r'(tela-canvas\.css\?v=)[^"\'&\s>]+',
        lambda match: match.group(1) + CANVAS_VERSION,
        html,
        flags=re.IGNORECASE,
    )
    html = re.sub(
        r'(tela-canvas\.js\?v=)[^"\'&\s>]+',
        lambda match: match.group(1) + CANVAS_VERSION,
        html,
        flags=re.IGNORECASE,
    )

    if 'id="tab-canvas"' not in html:
        nav_close_pattern = re.compile(r"(</nav>)", re.IGNORECASE)
        if nav_close_pattern.search(html):
            html = nav_close_pattern.sub(rf"{CANVAS_BUTTON}\1", html, count=1)
        else:
            html = f"{html}\n{CANVAS_BUTTON}"
    if "tela-canvas.css" not in html:
        if "</head>" in html.lower():
            html = html.replace("</head>", f"{CANVAS_CSS}\n</head>", 1)
        else:
            html = f"{CANVAS_CSS}\n{html}"
    if "tela-canvas.js" not in html:
        if "</body>" in html.lower():
            html = html.replace("</body>", f"{CANVAS_BOOT}\n{CANVAS_JS}\n</body>", 1)
        else:
            html = f"{html}\n{CANVAS_BOOT}\n{CANVAS_JS}"
    return html.encode("utf-8")


class CanvasProxyHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    server_version = "TelaCanvasProxy/1.0"

    def log_message(self, fmt: str, *args) -> None:
        print(f"[canvas-proxy] {self.address_string()} - {fmt % args}", flush=True)

    def end_headers(self) -> None:
        self.close_connection = True
        self.send_header("Connection", "close")
        super().end_headers()

    def _send_json(self, status: int, payload: dict) -> None:
        raw = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(raw)

    def _open_local_path(self) -> None:
        length = int(self.headers.get("Content-Length", "0") or 0)
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            data = json.loads(raw.decode("utf-8") or "{}")
        except json.JSONDecodeError:
            self._send_json(400, {"ok": False, "detail": "无效请求"})
            return
        target_text = str(data.get("path") or "").strip()
        if not target_text:
            self._send_json(400, {"ok": False, "detail": "缺少文件路径"})
            return
        try:
            target = Path(target_text).resolve()
            root = ROOT.resolve()
            if not target.is_file() or not target.is_relative_to(root):
                self._send_json(403, {"ok": False, "detail": "只能打开 Tela 目录内的文件"})
                return
        except (OSError, ValueError):
            self._send_json(400, {"ok": False, "detail": "文件路径无效"})
            return

        try:
            if os.name == "nt":
                subprocess.Popen(
                    ["explorer", "/select,", str(target)],
                    creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
                )
            else:
                subprocess.Popen(["xdg-open", str(target.parent)])
        except OSError as exc:
            self._send_json(500, {"ok": False, "detail": f"无法打开目录：{exc}"})
            return
        self._send_json(200, {"ok": True, "path": str(target)})

    def _choose_export_location(self) -> None:
        length = int(self.headers.get("Content-Length", "0") or 0)
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            data = json.loads(raw.decode("utf-8") or "{}")
        except json.JSONDecodeError:
            data = {}
        mode = "folder" if data.get("mode") == "folder" else "file"
        default_name = str(data.get("default_name") or f"Tela素材_{time.strftime('%Y%m%d_%H%M%S')}")
        extension = str(data.get("extension") or "").strip().lower().lstrip(".")
        if not extension:
            extension = "mp4"
        filter_text = f"{extension.upper()} 文件 (*.{extension})|*.{extension}|所有文件 (*.*)|*.*"
        script = r"""
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$owner = New-Object System.Windows.Forms.Form
$owner.TopMost = $true
$owner.ShowInTaskbar = $false
$owner.WindowState = [System.Windows.Forms.FormWindowState]::Minimized
try {
  if ($env:TC_DIALOG_MODE -eq 'folder') {
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = '选择素材导出文件夹'
    $dialog.ShowNewFolderButton = $true
    if ($dialog.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) {
      [Console]::Out.Write($dialog.SelectedPath)
    }
  } else {
    $dialog = New-Object System.Windows.Forms.SaveFileDialog
    $dialog.Title = '选择素材保存位置'
    $dialog.Filter = $env:TC_EXPORT_FILTER
    $dialog.DefaultExt = $env:TC_EXPORT_EXT
    $dialog.FileName = $env:TC_EXPORT_NAME
    if ($dialog.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) {
      [Console]::Out.Write($dialog.FileName)
    }
  }
} finally {
  $owner.Dispose()
  if ($dialog) { $dialog.Dispose() }
}
"""
        env = os.environ.copy()
        env["TC_DIALOG_MODE"] = mode
        env["TC_EXPORT_NAME"] = default_name
        env["TC_EXPORT_EXT"] = extension
        env["TC_EXPORT_FILTER"] = filter_text
        try:
            result = subprocess.run(
                ["powershell.exe", "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-Command", script],
                env=env,
                capture_output=True,
                text=True,
                timeout=300,
                creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
            )
        except (OSError, subprocess.SubprocessError) as exc:
            self._send_json(500, {"ok": False, "detail": f"无法打开保存对话框：{exc}"})
            return
        path = (result.stdout or "").strip()
        if result.returncode != 0 and not path:
            detail = (result.stderr or "").strip() or "保存对话框打开失败"
            self._send_json(500, {"ok": False, "detail": detail})
            return
        self._send_json(200, {"ok": True, "path": path, "canceled": not path, "mode": mode})

    def _collect_export_entries(self, files) -> list[tuple[Path, str]]:
        root = ROOT.resolve()
        entries = []
        used_names: set[str] = set()
        for item in files[:200]:
            if not isinstance(item, dict):
                continue
            try:
                target = Path(str(item.get("path") or "")).resolve()
                if not target.is_file() or not target.is_relative_to(root):
                    continue
                base_name = Path(str(item.get("name") or target.name)).name or target.name
                name = base_name
                stem = Path(name).stem
                suffix = Path(name).suffix
                index = 1
                while name.lower() in used_names:
                    name = f"{stem}_{index}{suffix}"
                    index += 1
                used_names.add(name.lower())
                entries.append((target, name))
            except (OSError, ValueError):
                continue
        return entries

    def _export_assets(self) -> None:
        length = int(self.headers.get("Content-Length", "0") or 0)
        raw = self.rfile.read(length) if length > 0 else b"{}"
        try:
            data = json.loads(raw.decode("utf-8") or "{}")
        except json.JSONDecodeError:
            self._send_json(400, {"ok": False, "detail": "无效请求"})
            return
        files = data.get("files")
        if not isinstance(files, list) or not files:
            self._send_json(400, {"ok": False, "detail": "没有选择要导出的素材"})
            return
        entries = self._collect_export_entries(files)
        if not entries:
            self._send_json(404, {"ok": False, "detail": "没有可导出的本地文件"})
            return

        destination = str(data.get("destination") or data.get("save_path") or "").strip()
        destination_type = str(data.get("destination_type") or "").strip().lower()
        if not destination:
            self._send_json(400, {"ok": False, "detail": "未选择保存位置"})
            return

        try:
            dest_path = Path(destination).expanduser().resolve()
            is_folder = destination_type == "folder" or dest_path.is_dir() or len(entries) > 1
            copied = []
            if is_folder:
                if not dest_path.is_dir():
                    self._send_json(400, {"ok": False, "detail": "导出文件夹不存在"})
                    return
                used_dest_names: set[str] = set()
                for source, arcname in entries:
                    target = dest_path / arcname
                    stem = target.stem
                    suffix = target.suffix
                    index = 1
                    while target.name.lower() in used_dest_names or target.exists():
                        target = dest_path / f"{stem}_{index}{suffix}"
                        index += 1
                    used_dest_names.add(target.name.lower())
                    shutil.copy2(source, target)
                    copied.append(str(target))
            else:
                if len(entries) != 1:
                    self._send_json(400, {"ok": False, "detail": "多个素材请选择导出文件夹"})
                    return
                source, arcname = entries[0]
                if dest_path.parent and not dest_path.parent.is_dir():
                    self._send_json(400, {"ok": False, "detail": "保存目录不存在"})
                    return
                if not dest_path.suffix:
                    dest_path = dest_path.with_suffix(Path(arcname).suffix)
                shutil.copy2(source, dest_path)
                copied.append(str(dest_path))
        except (OSError, ValueError) as exc:
            self._send_json(500, {"ok": False, "detail": f"复制素材失败：{exc}"})
            return

        self._send_json(200, {
            "ok": True,
            "path": copied[0] if len(copied) == 1 else str(dest_path),
            "folder": str(dest_path) if is_folder else "",
            "files": copied,
            "count": len(copied),
        })

    def _proxy(self) -> None:
        route = self.path.split("?", 1)[0]
        if self.command == "POST" and route == "/canvas/open-path":
            self._open_local_path()
            return
        if self.command == "POST" and route in {"/canvas/choose-export-location", "/canvas/choose-save-path"}:
            self._choose_export_location()
            return
        if self.command == "POST" and route == "/canvas/export-assets":
            self._export_assets()
            return

        length = int(self.headers.get("Content-Length", "0") or 0)
        body = self.rfile.read(length) if length > 0 else None
        if self.command == "POST" and route == "/api/gallery/delete":
            print(f"[canvas-proxy] gallery delete request: {(body or b'').decode('utf-8', 'replace')}", flush=True)

        forward_headers = {}
        for key, value in self.headers.items():
            if key.lower() in HOP_BY_HOP:
                continue
            forward_headers[key] = value

        last_exc: Exception | None = None
        for attempt in range(2):
            upstream_port = _resolve_upstream_port(force=attempt == 1)
            conn = http.client.HTTPConnection(UPSTREAM_HOST, upstream_port, timeout=300)
            try:
                conn.request(self.command, self.path, body=body, headers=forward_headers)
                resp = conn.getresponse()
                content_type = resp.getheader("Content-Type", "") or ""
                content_encoding = resp.getheader("Content-Encoding", "") or ""
                route = self.path.split("?", 1)[0]
                is_html = "text/html" in content_type.lower() and not route.startswith("/api/")

                if is_html:
                    raw = resp.read()
                    decoded = _decode_html(raw, content_encoding)
                    injected = _inject_html(decoded)
                    self.send_response(resp.status, resp.reason)
                    for key, value in resp.getheaders():
                        lower_key = key.lower()
                        if lower_key in HOP_BY_HOP or lower_key in {"content-encoding", "content-length"}:
                            continue
                        if lower_key in {"content-security-policy", "content-security-policy-report-only"}:
                            continue
                        self.send_header(key, value)
                    self.send_header("Content-Length", str(len(injected)))
                    self.send_header("Cache-Control", "no-store")
                    self.end_headers()
                    self.wfile.write(injected)
                    return

                self.send_response(resp.status, resp.reason)
                for key, value in resp.getheaders():
                    lower_key = key.lower()
                    if lower_key in HOP_BY_HOP:
                        continue
                    if lower_key in {"content-security-policy", "content-security-policy-report-only"}:
                        continue
                    self.send_header(key, value)
                self.end_headers()

                while True:
                    chunk = resp.read(65536)
                    if not chunk:
                        break
                    self.wfile.write(chunk)
                    self.wfile.flush()
                return
            except (ConnectionError, OSError, http.client.HTTPException) as exc:
                last_exc = exc
                try:
                    conn.close()
                except Exception:
                    pass
                if attempt == 0:
                    _invalidate_upstream_cache()
                    child = ensure_tela_worker()
                    if child is not None:
                        _log(f"waiting for Tela worker pid={child.pid}")
                    wait_for_tela(45.0)
                    continue
                break
            finally:
                try:
                    conn.close()
                except Exception:
                    pass

        try:
            self.send_error(502, f"Tela upstream unavailable: {last_exc}")
        except Exception:
            pass

    do_GET = _proxy
    do_POST = _proxy
    do_PUT = _proxy
    do_DELETE = _proxy
    do_PATCH = _proxy
    do_HEAD = _proxy
    do_OPTIONS = _proxy


def main() -> int:
    _log(f"canvas proxy starting on {LISTEN_HOST}:{LISTEN_PORT}, upstream={UPSTREAM_HOST}:{UPSTREAM_PORT}")
    child = ensure_tela_worker()
    upstream_port = _resolve_upstream_port(force=False)

    ThreadingHTTPServer.daemon_threads = True
    server = ThreadingHTTPServer((LISTEN_HOST, LISTEN_PORT), CanvasProxyHandler)
    _log(f"canvas entry ready: http://{LISTEN_HOST}:{LISTEN_PORT}/")
    _log(f"upstream target: http://{UPSTREAM_HOST}:{upstream_port}/")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
        if child is not None and child.poll() is None:
            child.terminate()
            try:
                child.wait(timeout=5)
            except subprocess.TimeoutExpired:
                child.kill()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
