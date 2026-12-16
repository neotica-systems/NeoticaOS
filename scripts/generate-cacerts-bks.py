#!/usr/bin/env python3
"""
Generates an Android 1.5/1.6 compatible BouncyCastle KeyStore v1 (BKS-V1)
root CA bundle (/system/etc/security/cacerts.bks) from a PEM CA bundle.

Why pure Python BKS-V1?
  - Android 1.6 (dalvik/libcore/security JDKKeyStore.java) strictly requires
    STORE_VERSION == 1 and uses BouncyCastle 1.34's 20-bit (2-byte) PKCS#12
    HMAC-SHA1 key derivation with password "changeit".
  - Android 1.6 lacks ECDSA/ECC support in BouncyCastle, so only RSA root
    certificates (rsaEncryption) are included to avoid trust-store load errors.

Usage:
  ./scripts/generate-cacerts-bks.py [target] [--pem /etc/ssl/certs/ca-certificates.crt]
"""
import argparse
import hashlib
import hmac
import os
import re
import struct
import subprocess
import sys

STORE_VERSION = 1
STORE_SALT = hashlib.sha256(b"NeoticaOS-BKS-V1-CA-Salt").digest()[:20]
STORE_ITERATIONS = 1024
STORE_PASSWORD = "changeit"
ENTRY_TYPE_CERT = 1
ENTRY_TYPE_NULL = 0
FIXED_DATE_MS = 1767225600000  # 2026-01-01T00:00:00Z (deterministic output)


def pkcs12_derive_bks_v1_mac_key(password: str, salt: bytes, iterations: int) -> bytes:
    """Derive BKS-V1 HMAC-SHA1 key matching Android 1.6 JDKKeyStore.java.

    Android 1.6 BouncyCastle passes hMac.getMacSize() (20) to
    generateDerivedMacParameters(int keySizeBits), yielding 20 // 8 = 2 bytes.
    """
    key_bytes = 20 // 8
    v = 64
    D = bytes([3]) * v
    pw = (password.encode("utf-16-be") + b"\x00\x00") if password else b""
    S = (salt * ((v + len(salt) - 1) // len(salt)))[:((len(salt) + v - 1) // v) * v] if salt else b""
    P = (pw * ((v + len(pw) - 1) // len(pw)))[:((len(pw) + v - 1) // v) * v] if pw else b""
    I = bytes(S + P)
    A = hashlib.sha1(D + I).digest()
    for _ in range(iterations - 1):
        A = hashlib.sha1(A).digest()
    return A[:key_bytes]


def write_java_utf(buf: bytearray, s: str) -> None:
    enc = s.encode("utf-8")
    buf.extend(struct.pack(">H", len(enc)))
    buf.extend(enc)


def load_rsa_root_certs(pem_path: str):
    with open(pem_path, "r", encoding="utf-8", errors="replace") as f:
        pem_all = f.read()

    blocks = re.findall(r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----", pem_all, re.S)
    certs = []
    skipped = 0
    seen_fp = set()

    for block in blocks:
        pem_bytes = (block + "\n").encode("utf-8")
        info = subprocess.check_output(
            ["openssl", "x509", "-noout", "-text"],
            input=pem_bytes,
            stderr=subprocess.DEVNULL,
        ).decode("utf-8", errors="replace")

        if "Public Key Algorithm: rsaEncryption" not in info:
            skipped += 1
            continue

        der = subprocess.check_output(
            ["openssl", "x509", "-outform", "DER"],
            input=pem_bytes,
            stderr=subprocess.DEVNULL,
        )
        fp = hashlib.sha256(der).hexdigest()
        if fp in seen_fp:
            continue
        seen_fp.add(fp)
        certs.append((fp, der))

    certs.sort(key=lambda item: item[0])
    return certs, skipped


def build_bks_v1(certs) -> bytes:
    body = bytearray()
    for idx, (_fp, der) in enumerate(certs):
        body.append(ENTRY_TYPE_CERT)
        write_java_utf(body, str(idx))
        body.extend(struct.pack(">q", FIXED_DATE_MS))
        body.extend(struct.pack(">I", 0))  # empty certificate chain
        write_java_utf(body, "X.509")
        body.extend(struct.pack(">I", len(der)))
        body.extend(der)
    body.append(ENTRY_TYPE_NULL)

    mac_key = pkcs12_derive_bks_v1_mac_key(STORE_PASSWORD, STORE_SALT, STORE_ITERATIONS)
    mac = hmac.new(mac_key, bytes(body), hashlib.sha1).digest()

    out = bytearray()
    out.extend(struct.pack(">I", STORE_VERSION))
    out.extend(struct.pack(">I", len(STORE_SALT)))
    out.extend(STORE_SALT)
    out.extend(struct.pack(">I", STORE_ITERATIONS))
    out.extend(body)
    out.extend(mac)
    return bytes(out)


def verify_bks_v1(path: str) -> int:
    data = open(path, "rb").read()
    pos = 0
    ver, salt_len = struct.unpack_from(">II", data, pos); pos += 8
    assert ver == 1, f"Expected BKS version 1, got {ver}"
    salt = data[pos:pos + salt_len]; pos += salt_len
    iters = struct.unpack_from(">I", data, pos)[0]; pos += 4
    body_start = pos

    count = 0
    while pos < len(data) - 20:
        typ = data[pos]; pos += 1
        if typ == ENTRY_TYPE_NULL:
            break
        assert typ == ENTRY_TYPE_CERT, f"Unexpected BKS entry type {typ}"
        alen = struct.unpack_from(">H", data, pos)[0]; pos += 2
        pos += alen + 8  # alias + timestamp
        chain_len = struct.unpack_from(">I", data, pos)[0]; pos += 4
        assert chain_len == 0
        ctlen = struct.unpack_from(">H", data, pos)[0]; pos += 2
        ct = data[pos:pos + ctlen].decode("utf-8"); pos += ctlen
        assert ct == "X.509", f"Unexpected cert type {ct}"
        dlen = struct.unpack_from(">I", data, pos)[0]; pos += 4
        assert dlen > 0
        pos += dlen
        count += 1

    body = data[body_start:pos]
    trailer = data[pos:]
    assert len(trailer) == 20, f"Expected 20-byte HMAC trailer, got {len(trailer)}"
    mac_key = pkcs12_derive_bks_v1_mac_key(STORE_PASSWORD, salt, iters)
    expected_mac = hmac.new(mac_key, body, hashlib.sha1).digest()
    assert hmac.compare_digest(expected_mac, trailer), "BKS-V1 HMAC verification failed"
    return count


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate Android 1.6 compatible BKS-V1 cacerts.bks")
    ap.add_argument("target", nargs="?", default="donut-1.6")
    ap.add_argument("--pem", default="/etc/ssl/certs/ca-certificates.crt")
    args = ap.parse_args()

    root = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
    out_path = os.path.join(
        root, "targets", args.target, "overlay",
        "dalvik", "libcore", "security", "src", "main", "files", "cacerts.bks",
    )
    os.makedirs(os.path.dirname(out_path), exist_ok=True)

    certs, skipped = load_rsa_root_certs(args.pem)
    assert len(certs) > 0, f"No RSA certificates found in {args.pem}"
    bks = build_bks_v1(certs)
    with open(out_path, "wb") as f:
        f.write(bks)

    verified = verify_bks_v1(out_path)
    print(f"Wrote {out_path} ({len(bks):,} B): {verified} RSA root CAs verified (skipped {skipped} non-RSA CAs)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
