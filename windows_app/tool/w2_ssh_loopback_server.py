#!/usr/bin/env python3
"""Loopback password-auth SSH server used only by Windows W2 verification."""

import argparse
import json
import os
import socket
import threading
import time

import paramiko


class LoopbackServer(paramiko.ServerInterface):
    def __init__(self, username, password):
        self.username = username
        self.password = password
        self.authenticated = False

    def check_auth_password(self, username, password):
        if username == self.username and password == self.password:
            self.authenticated = True
            return paramiko.AUTH_SUCCESSFUL
        return paramiko.AUTH_FAILED

    def get_allowed_auths(self, username):
        return "password"

    def check_channel_request(self, kind, chanid):
        if kind == "session":
            return paramiko.OPEN_SUCCEEDED
        return paramiko.OPEN_FAILED_ADMINISTRATIVELY_PROHIBITED

    def check_channel_exec_request(self, channel, command):
        try:
            channel.sendall(b"ok\n")
            channel.send_exit_status(0)
        finally:
            channel.close()
        return True


def handle_client(sock, host_key, username, password, stop):
    transport = paramiko.Transport(sock)
    transport.add_server_key(host_key)
    server = LoopbackServer(username, password)
    try:
        transport.start_server(server=server)
    except Exception:
        try:
            transport.close()
        except Exception:
            pass
        return
    try:
        while not stop.is_set() and transport.is_active():
            channel = transport.accept(timeout=0.5)
            if channel is not None:
                time.sleep(0.1)
                try:
                    channel.close()
                except Exception:
                    pass
    finally:
        try:
            transport.close()
        except Exception:
            pass


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--port-file", required=True)
    parser.add_argument("--username", default="latch")
    parser.add_argument("--password", default="latch-test-pass")
    args = parser.parse_args()

    host_key = paramiko.RSAKey.generate(2048)
    listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    listener.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    listener.bind(("127.0.0.1", 0))
    listener.listen(8)
    port = listener.getsockname()[1]

    info = {
        "port": port,
        "username": args.username,
        "password": args.password,
        "host_key": host_key.get_name(),
    }
    temp_path = args.port_file + ".tmp"
    with open(temp_path, "w", encoding="utf-8") as handle:
        json.dump(info, handle)
    os.replace(temp_path, args.port_file)

    stop = threading.Event()
    try:
        while not stop.is_set():
            try:
                conn, _ = listener.accept()
            except OSError:
                break
            threading.Thread(
                target=handle_client,
                args=(conn, host_key, args.username, args.password, stop),
                daemon=True,
            ).start()
    except KeyboardInterrupt:
        pass
    finally:
        stop.set()
        listener.close()


if __name__ == "__main__":
    main()
