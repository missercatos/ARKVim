#!/usr/bin/env python3
"""Extract LeetCode cookies from local Firefox/Chromium profiles.

Prints JSON only; cookie values are never written to stderr.
Browser priority: Firefox-family first, then Chromium-family.
"""
import argparse
import base64
import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
from pathlib import Path

FIREFOX_ROOTS = [
    ".mozilla/firefox",
    ".config/mozilla/firefox",
    "snap/firefox/common/.mozilla/firefox",
    ".var/app/org.mozilla.firefox/.mozilla/firefox",
    ".config/zen",
    ".zen",
    ".config/librewolf",
    "snap/librewolf/common/.librewolf",
    ".var/app/io.gitlab.librewolf-community/.librewolf",
]

CHROMIUM_ROOTS = [
    (".config/chromium", "chromium"),
    (".config/chromium-browser", "chromium"),
    (".config/google-chrome", "chrome"),
    (".config/google-chrome-beta", "chrome"),
    (".config/BraveSoftware/Brave-Browser", "brave"),
    (".config/microsoft-edge", "edge"),
    (".config/vivaldi", "vivaldi"),
    ("snap/chromium/common/chromium", "chromium"),
    (".var/app/org.chromium.Chromium/config/chromium", "chromium"),
    (".var/app/com.google.Chrome/config/google-chrome", "chrome"),
]


def temp_sqlite_copy(path: Path):
    tmpdir = Path(tempfile.mkdtemp(prefix="arkvim-leet-cookie-"))
    dst = tmpdir / path.name
    for suffix in ("", "-wal", "-shm", "-journal"):
        src = Path(str(path) + suffix)
        if src.exists():
            shutil.copy2(src, Path(str(dst) + suffix))
    return tmpdir, dst


def firefox_profile_files():
    root_dirs = []
    for rel in FIREFOX_ROOTS:
        root = Path.home() / rel
        if root.is_dir():
            root_dirs.append(root)

    ranked = []
    for root in root_dirs:
        defaults = set()
        ini = root / "profiles.ini"
        if ini.is_file():
            for line in ini.read_text(errors="ignore").splitlines():
                line = line.strip()
                if line.startswith("Default="):
                    defaults.add(line.split("=", 1)[1].strip())
        for db in root.glob("*/cookies.sqlite"):
            name = db.parent.name
            if name in defaults or "default-release" in name:
                rank = 0
            elif "default" in name:
                rank = 1
            else:
                rank = 2
            ranked.append((rank, str(db), db))
    ranked.sort(key=lambda x: (x[0], x[1]))
    seen = set()
    result = []
    for _, key, db in ranked:
        if key not in seen:
            seen.add(key)
            result.append(db)
    return result


def chromium_profile_files():
    result = []
    for rel, label in CHROMIUM_ROOTS:
        root = Path.home() / rel
        if not root.is_dir():
            continue
        patterns = [
            "Default/Cookies",
            "Profile */Cookies",
            "Guest Profile/Cookies",
            "System Profile/Cookies",
        ]
        for pat in patterns:
            for db in sorted(root.glob(pat)):
                result.append((label, db))
    # Also support user-data-dir style layouts with Local State next to profile dirs
    seen = set()
    final = []
    for label, db in result:
        key = str(db)
        if key not in seen:
            seen.add(key)
            final.append((label, db))
    return final


def firefox_expiry_ok(exp):
    if not exp:
        return True
    now = time.time()
    if exp > 10**11:
        return exp > now * 1000
    return exp > now


def chromium_expiry_ok(expires_utc, has_expires):
    if not expires_utc or not has_expires:
        return True
    # microseconds since 1601-01-01 UTC
    return expires_utc > (time.time() + 11644473600) * 1_000_000


def combine_cookies(rows, domain):
    """rows: list of (host, name, value, path); returns (cookie_str, map)."""
    dotted = "." + domain
    domain_rows = [r for r in rows if r[0] == dotted]
    host_rows = [r for r in rows if r[0] == domain]

    def path_rank(path):
        # more specific path first, "/" last; stable order
        return (-len(path or "/"), path or "/")

    domain_rows.sort(key=lambda r: path_rank(r[3]))
    host_rows.sort(key=lambda r: path_rank(r[3]))

    values = {}
    order = []
    for _, name, value, _ in domain_rows + host_rows:
        if not name or value is None or value == "":
            continue
        if name not in values:
            order.append(name)
        # host-specific cookie overrides same-named domain cookie
        values[name] = value
    cookie = "; ".join(f"{name}={values[name]}" for name in order)
    return cookie, values


def validate_required(values):
    return bool(values.get("LEETCODE_SESSION")) and bool(values.get("csrftoken"))


def read_firefox_cookies(db_path: Path, domain: str):
    tmpdir, dbfile = temp_sqlite_copy(db_path)
    try:
        con = sqlite3.connect(f"file:{dbfile}?mode=ro", uri=True)
        con.execute("PRAGMA busy_timeout=1500")
        query = (
            "SELECT host, name, value, path, expiry FROM moz_cookies "
            "WHERE host IN (?, ?)"
        )
        raw = con.execute(query, (domain, "." + domain)).fetchall()
        con.close()
        rows = []
        for host, name, value, path, expiry in raw:
            if firefox_expiry_ok(expiry):
                rows.append((host, name, value or "", path or "/"))
        cookie, values = combine_cookies(rows, domain)
        return cookie, values
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


_secret_cache = {}


def get_chromium_secret(label):
    if label in _secret_cache:
        return _secret_cache[label]
    names = [label, "chrome", "chromium", "brave", "microsoft-edge", "vivaldi"]
    seen = set()
    secret = None
    for name in names:
        if name in seen:
            continue
        seen.add(name)
        try:
            out = subprocess.run(
                ["secret-tool", "lookup", "application", name],
                capture_output=True,
                timeout=2,
                text=True,
            )
            if out.returncode == 0 and out.stdout.strip():
                secret = out.stdout.strip()
                break
        except Exception:
            pass
    _secret_cache[label] = secret
    return secret


def chromium_decrypt_candidates(enc: bytes, host_key: str):
    """Yield plaintext candidate strings for a Chromium encrypted cookie."""
    if not enc:
        return
    prefix = enc[:3]
    if prefix not in (b"v10", b"v11"):
        # Some values are stored without v10 prefix (rare/plaintext-like)
        try:
            yield enc.decode("utf-8")
        except Exception:
            return
        return
    ciphertext = enc[3:]
    if not ciphertext or len(ciphertext) % 16 != 0:
        return
    try:
        from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
        from cryptography.hazmat.backends import default_backend
    except Exception:
        return

    iv = b" " * 16
    keys = []

    def add_pbkdf2(pw: bytes):
        if not pw:
            return
        key = hashlib.pbkdf2_hmac("sha1", pw, b"saltysalt", 1, 16)
        if key not in keys:
            keys.append(key)

    def add_direct(raw: bytes):
        if len(raw) in (16, 24, 32) and raw not in keys:
            keys.append(raw)

    secret = get_chromium_secret("chrome") or get_chromium_secret("chromium")
    # Try keyring secret both as raw password and base64-decoded direct key.
    if secret:
        add_pbkdf2(secret.encode("utf-8"))
        try:
            add_direct(base64.b64decode(secret))
        except Exception:
            pass
    # Legacy Linux fallback password
    add_pbkdf2(b"peanuts")

    host_hash = hashlib.sha256(host_key.encode("utf-8")).digest()
    for key in keys:
        try:
            if len(key) == 16:
                algo = algorithms.AES(key)
            elif len(key) == 24:
                algo = algorithms.TripleDES(key)
            else:
                continue
            dec = Cipher(algo, modes.CBC(iv), backend=default_backend()).decryptor()
            plain = dec.update(ciphertext) + dec.finalize()
            # PKCS#7 unpad
            pad = plain[-1]
            if pad < 1 or pad > 16 or plain[-pad:] != bytes([pad]) * pad:
                continue
            plain = plain[:-pad]
            if len(plain) >= 32 and plain[:32] == host_hash:
                plain = plain[32:]
            try:
                value = plain.decode("utf-8")
            except Exception:
                continue
            if value:
                yield value
        except Exception:
            continue


def read_chromium_cookies(db_path: Path, domain: str, label: str):
    tmpdir, dbfile = temp_sqlite_copy(db_path)
    try:
        con = sqlite3.connect(f"file:{dbfile}?mode=ro", uri=True)
        con.execute("PRAGMA busy_timeout=1500")
        query = (
            "SELECT host_key, name, value, encrypted_value, path, "
            "expires_utc, has_expires FROM cookies WHERE host_key IN (?, ?)"
        )
        raw = con.execute(query, (domain, "." + domain)).fetchall()
        con.close()
        rows = []
        for host, name, value, encrypted, path, expires_utc, has_expires in raw:
            if not chromium_expiry_ok(expires_utc, has_expires):
                continue
            val = value or ""
            if not val and encrypted:
                for candidate in chromium_decrypt_candidates(bytes(encrypted), host):
                    val = candidate
                    break
            if val:
                rows.append((host, name, val, path or "/"))
        cookie, values = combine_cookies(rows, domain)
        return cookie, values
    finally:
        shutil.rmtree(tmpdir, ignore_errors=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--domain", default="leetcode.cn")
    args = parser.parse_args()
    domain = args.domain.lower()

    candidates = []
    sources = []
    errors = []

    for db in firefox_profile_files():
        try:
            cookie, values = read_firefox_cookies(db, domain)
            logged_in = validate_required(values)
            sources.append(
                {
                    "browser": "firefox",
                    "profile": str(db),
                    "logged_in": logged_in,
                }
            )
            if logged_in:
                candidates.append(
                    {
                        "browser": "firefox",
                        "profile": str(db),
                        "cookie": cookie,
                    }
                )
        except Exception as e:
            errors.append(f"firefox {db}: {e}")

    for label, db in chromium_profile_files():
        try:
            cookie, values = read_chromium_cookies(db, domain, label)
            logged_in = validate_required(values)
            sources.append(
                {
                    "browser": label,
                    "profile": str(db),
                    "logged_in": logged_in,
                }
            )
            if logged_in:
                candidates.append(
                    {
                        "browser": label,
                        "profile": str(db),
                        "cookie": cookie,
                    }
                )
        except Exception as e:
            errors.append(f"{label} {db}: {e}")

    print(
        json.dumps(
            {"candidates": candidates, "sources": sources, "errors": errors},
            ensure_ascii=False,
        )
    )


if __name__ == "__main__":
    main()
