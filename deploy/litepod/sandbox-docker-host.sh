#!/bin/bash
# Run as root on the Litepod host. Sets up a rootless Docker, reachable only from the app network,
# for HackerAI sandboxes. The sandbox user cannot reach private networks or the cloud metadata.
# Then build the image as hk-docker: docker build -t hackerai/sandbox:latest -f docker/Dockerfile docker
set -euo pipefail
U=hk-docker; # Gateway and subnet of the app's private network (podman network inspect <app>_private).
BIND=${BIND:-10.89.4.1}; NET=${NET:-10.89.4.0/24}
id $U >/dev/null 2>&1 || useradd --create-home --shell /bin/bash $U
grep -q "^$U:" /etc/subuid || usermod --add-subuids 500000-565535 --add-subgids 500000-565535 $U
ID=$(id -u $U)
mkdir -p /etc/systemd/system/user@.service.d
printf '[Service]\nDelegate=cpu cpuset io memory pids\n' > /etc/systemd/system/user@.service.d/delegate.conf
systemctl daemon-reload
loginctl enable-linger $U
for i in $(seq 1 20); do [ -S /run/user/$ID/bus ] && break; sleep 1; done
AS="sudo -u $U XDG_RUNTIME_DIR=/run/user/$ID DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$ID/bus HOME=/home/$U PATH=/usr/bin:/bin:/usr/sbin:/sbin"
cd /home/$U
$AS dockerd-rootless-setuptool.sh install --force >/tmp/hk-rootless-install.log 2>&1 || { tail -20 /tmp/hk-rootless-install.log; exit 1; }
install -d -o $U -g $U /home/$U/.config/systemd/user/docker.service.d
cat > /home/$U/.config/systemd/user/docker.service.d/api.conf <<UNIT
[Service]
ExecStart=
ExecStart=/usr/bin/dockerd-rootless.sh -H unix:///run/user/$ID/docker.sock -H tcp://$BIND:2375 --tls=false
UNIT
chown $U:$U /home/$U/.config/systemd/user/docker.service.d/api.conf

# Firewall: only the app network reaches the API; the sandbox user cannot reach private networks.
cat > /usr/local/sbin/hk-docker-firewall.sh <<FW
#!/bin/sh
set -eu
sysctl -qw net.ipv4.ip_nonlocal_bind=1
iptables -C INPUT -p tcp -s $NET -d $BIND --dport 2375 -j ACCEPT 2>/dev/null || iptables -I INPUT 1 -p tcp -s $NET -d $BIND --dport 2375 -j ACCEPT
iptables -N HK_EGRESS 2>/dev/null || iptables -F HK_EGRESS
iptables -A HK_EGRESS -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN
for p in udp tcp; do iptables -A HK_EGRESS -p \$p -d 169.254.169.254 --dport 53 -j RETURN; done
for d in 10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 100.64.0.0/10; do iptables -A HK_EGRESS -d \$d -j REJECT; done
iptables -C OUTPUT -m owner --uid-owner $ID -j HK_EGRESS 2>/dev/null || iptables -I OUTPUT 1 -m owner --uid-owner $ID -j HK_EGRESS
FW
chmod 755 /usr/local/sbin/hk-docker-firewall.sh
cat > /etc/systemd/system/hk-docker-firewall.service <<UNIT
[Unit]
Description=Firewall for rootless sandbox Docker
After=network-online.target
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/hk-docker-firewall.sh
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable --now hk-docker-firewall.service >/dev/null 2>&1
$AS systemctl --user daemon-reload
$AS systemctl --user enable docker >/dev/null 2>&1
$AS systemctl --user restart docker
sleep 25
$AS systemctl --user is-active docker
$AS docker -H unix:///run/user/$ID/docker.sock info --format 'server={{.ServerVersion}} driver={{.Driver}} cgroup={{.CgroupDriver}}/{{.CgroupVersion}} sec={{.SecurityOptions}}'
ss -ltnp | grep 2375 || echo NO_LISTEN
