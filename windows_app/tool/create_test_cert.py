#!/usr/bin/env python3
"""Generate an ephemeral trusted test Authenticode certificate chain for CI."""

import argparse
import datetime

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import rsa
from cryptography.hazmat.primitives.serialization import pkcs12
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--pfx", required=True)
    parser.add_argument("--password", required=True)
    parser.add_argument("--root-cert", required=True)
    parser.add_argument("--leaf-cert", required=True)
    parser.add_argument("--leaf-cn", default="Latch W4 Test Signer")
    args = parser.parse_args()

    now = datetime.datetime.now(datetime.timezone.utc)
    root_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    root_name = x509.Name(
        [x509.NameAttribute(NameOID.COMMON_NAME, "Latch W4 Test Code Signing Root")]
    )
    root_cert = (
        x509.CertificateBuilder()
        .subject_name(root_name)
        .issuer_name(root_name)
        .public_key(root_key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=14))
        .add_extension(x509.BasicConstraints(ca=True, path_length=0), critical=True)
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
        .sign(root_key, hashes.SHA256())
    )

    leaf_key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    leaf_name = x509.Name(
        [x509.NameAttribute(NameOID.COMMON_NAME, args.leaf_cn)]
    )
    leaf_cert = (
        x509.CertificateBuilder()
        .subject_name(leaf_name)
        .issuer_name(root_name)
        .public_key(leaf_key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=14))
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), critical=True)
        .add_extension(
            x509.KeyUsage(
                digital_signature=True,
                content_commitment=False,
                key_encipherment=False,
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
            x509.ExtendedKeyUsage([ExtendedKeyUsageOID.CODE_SIGNING]), critical=False
        )
        .sign(root_key, hashes.SHA256())
    )

    pfx_bytes = pkcs12.serialize_key_and_certificates(
        name=b"Latch W4 Test Signer",
        key=leaf_key,
        cert=leaf_cert,
        cas=[root_cert],
        encryption_algorithm=serialization.BestAvailableEncryption(
            args.password.encode("utf-8")
        ),
    )
    with open(args.pfx, "wb") as handle:
        handle.write(pfx_bytes)
    with open(args.root_cert, "wb") as handle:
        handle.write(root_cert.public_bytes(serialization.Encoding.DER))
    with open(args.leaf_cert, "wb") as handle:
        handle.write(leaf_cert.public_bytes(serialization.Encoding.DER))
    print(f"Generated test code signing chain: leaf={leaf_cert.serial_number}")


if __name__ == "__main__":
    main()
