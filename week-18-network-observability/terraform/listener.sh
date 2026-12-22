#!/bin/bash
# Bind both ports the week tests, so the firewall is the only difference
# between a success and a timeout.
#
# 8080 is permitted by wk18-allow. 8443 is denied by wk18-deny. Both have a
# listener, so a failure on 8443 cannot be a closed port - if the deny rule
# were removed, that connection would succeed in exactly the same way.
#
# This file is embedded with file() and executed by its shebang on the VM, so
# it must reach the instance with LF endings. See .gitattributes at the repo
# root: a trailing carriage return makes the kernel look for an interpreter
# whose name ends in one, and the startup script dies with exit 127 while the
# apply still reports success.
set -eu

for port in 8080 8443; do
  systemd-run --unit="wk18-listen-${port}" --collect \
    /usr/bin/python3 -c "
import socket
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(('0.0.0.0', ${port}))
s.listen(16)
while True:
    c, _ = s.accept()
    c.sendall(b'wk18 port ${port}\n')
    c.close()
"
done
