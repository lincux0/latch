#!/usr/bin/env python3
"""Local trusted HTTPS update manifest server for Windows W4 verification."""

import argparse
import datetime
import hashlib
import http.server
import ipaddress
import json
import os
import ssl
import threading
import urllib.parse

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID


def build_tls_material(work_dir):
    now = datetime.datetime.now(datetime.timezone.utc)
    ca_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    ca_name = x509.Name(
        [x509.NameAttribute(NameOID.COMMON_NAME, "Latch W4 Test TLS Root")]
    )
    ca_cert = (
        x509.CertificateBuilder()
        .subject_name(ca_name)
        .issuer_name(ca_name)
        .public_key(ca_key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=14))
        .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
        .add_extension(
            x509.KeyUsage(
                digital_signature=True,
                content_commitment=False,
                key_encipherment=False,
                data_encipherment=False,
                key_agreement=False,
                key_cert_sign=True,
                crl_sign=True,
                encipher_only=False,
                decipher_only=False,
            ),
            critical=True,
        )
        .sign(ca_key, hashes.SHA256())
    )

    leaf_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    leaf_name = x509.Name(
        [x509.NameAttribute(NameOID.COMMON_NAME, "127.0.0.1")]
    )
    leaf_cert = (
        x509.CertificateBuilder()
        .subject_name(leaf_name)
        .issuer_name(ca_name)
        .public_key(leaf_key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=14))
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
        .add_extension(
            x509.KeyUsage(
                digital_signature=True,
                content_commitment=False,
                key_encipherment=True,
                data_encipherment=False,
                key_agreement=False,
                key_cert_sign=False,
                crl_sign=False,
                encipher_only=False,
                decipher_only=False,
            ),
            critical=True,
        )
        .add_extension(
            x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), critical=False
        )
        .add_extension(
            x509.SubjectAlternativeName(
                [
                    x509.IPAddress(ipaddress.ip_address("127.0.0.1")),
                    x509.DNSName("localhost"),
                ]
            ),
            critical=False,
        )
        .sign(ca_key, hashes.SHA256())
    )

    ca_path = os.path.join(work_dir, "tls-root.pem")
    leaf_path = os.path.join(work_dir, "tls-leaf.pem")
    leaf_key_path = os.path.join(work_dir, "tls-leaf.key")
    with open(ca_path, "wb") as handle:
        handle.write(ca_cert.public_bytes(serialization.Encoding.PEM))
    with open(leaf_path, "wb") as handle:
        handle.write(leaf_cert.public_bytes(serialization.Encoding.PEM))
    with open(leaf_key_path, "wb") as handle:
        handle.write(
            leaf_key.private_bytes(
                encoding=serialization.Encoding.PEM,
                format=serialization.PrivateFormat.TraditionalOpenSSL,
                encryption_algorithm=serialization.NoEncryption(),
            )
        )
    return ca_path, leaf_path, leaf_key_path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--installer", required=True)
    parser.add_argument("--version", required=True)
    parser.add_argument("--notes", default="Windows W4 test update")
    parser.add_argument("--info-file", required=True)
    parser.add_argument("--manifest-out", required=True)
    args = parser.parse_args()

    installer_path = os.path.abspath(args.installer)
    with open(installer_path, "rb") as handle:
        installer_bytes = handle.read()
    sha256 = hashlib.sha256(installer_bytes).hexdigest()
    size = len(installer_bytes)

    work_dir = os.path.dirname(os.path.abspath(args.info_file))
    ca_path, leaf_path, leaf_key_path = build_tls_material(work_dir)

    manifest_holder = {}

    class Handler(http.server.BaseHTTPRequestHandler):
        def log_message(self, fmt, *params):
            print("w4-update-server:", fmt % params, flush=True)

        def do_GET(self):
            path = urllib.parse.urlsplit(self.path).path
            if path == "/windows.json":
                body = json.dumps(manifest_holder["manifest"]).encode("utf-8")
                content_type = "application/json; charset=utf-8"
            elif path == "/Latch-Setup-x64.exe":
                body = installer_bytes
                content_type = "application/vnd.microsoft.portable-executable"
            else:
                self.send_response(404)
                self.end_headers()
                return
            self.send_response(200)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    manifest = {
        "version": args.version,
        "installerUrl": f"https://127.0.0.1:{port}/Latch-Setup-x64.exe",
        "sha256": sha256,
        "size": size,
        "notes": args.notes,
        "publishedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
    }
    manifest_holder["manifest"] = manifest
    with open(args.manifest_out, "w", encoding="utf-8") as handle:
        json.dump(manifest, handle, ensure_ascii=False, indent=2)

    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(certfile=leaf_path, keyfile=leaf_key_path)
    server.socket = context.wrap_socket(server.socket, server_side=True)

    info = {
        "port": port,
        "manifestUrl": f"https://127.0.0.1:{port}/windows.json",
        "installerUrl": manifest["installerUrl"],
        "caCertPath": ca_path,
        "sha256": sha256,
        "size": size,
        "version": args.version,
    }
    temp_info = args.info_file + ".tmp"
    with open(temp_info, "w", encoding="utf-8") as handle:
        json.dump(info, handle)
    os.replace(temp_info, args.info_file)

    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        thread.join()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
