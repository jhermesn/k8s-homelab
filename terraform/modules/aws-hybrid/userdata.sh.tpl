#!/bin/bash
# Spot worker bootstrap: matches the Ansible role baseline (kernel, containerd,
# pinned kubeadm), then joins the tailnet and cluster. Secrets are read from
# SSM through the instance profile.
set -euo pipefail
exec > >(tee -a /var/log/k8s-bootstrap.log) 2>&1

export DEBIAN_FRONTEND=noninteractive
CODENAME="$(. /etc/os-release && echo "$VERSION_CODENAME")"

# --- kernel (igual ao role kernel)
swapoff -a
printf 'overlay\nbr_netfilter\n' > /etc/modules-load.d/k8s.conf
modprobe overlay
modprobe br_netfilter
cat > /etc/sysctl.d/90-k8s.conf <<'SYSCTL'
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward = 1
net.ipv6.conf.all.forwarding = 1
vm.overcommit_memory = 1
vm.panic_on_oom = 0
kernel.panic = 10
kernel.panic_on_oops = 1
kernel.keys.root_maxkeys = 1000000
kernel.keys.root_maxbytes = 25000000
fs.inotify.max_user_instances = 8192
fs.inotify.max_user_watches = 524288
SYSCTL
echo 'net.ipv4.conf.default.accept_local = 1' > /etc/sysctl.d/99-cilium-gateway.conf
sysctl --system >/dev/null

# --- pacotes (repos assinados)
apt-get update -q
apt-get install -y -q containerd apt-transport-https ca-certificates curl gpg
mkdir -p /etc/containerd
cat > /etc/containerd/config.toml <<'TOML'
version = 3

[plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.runc.options]
  SystemdCgroup = true
TOML
systemctl restart containerd

install -d -m 0755 /etc/apt/keyrings
curl -fsSL "https://pkgs.k8s.io/core:/stable:/v${k8s_minor}/deb/Release.key" -o /etc/apt/keyrings/kubernetes-${k8s_minor}.asc
echo "deb [signed-by=/etc/apt/keyrings/kubernetes-${k8s_minor}.asc] https://pkgs.k8s.io/core:/stable:/v${k8s_minor}/deb/ /" > /etc/apt/sources.list.d/kubernetes.list
curl -fsSL "https://pkgs.tailscale.com/stable/ubuntu/$${CODENAME}.noarmor.gpg" -o /usr/share/keyrings/tailscale-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/tailscale-archive-keyring.gpg] https://pkgs.tailscale.com/stable/ubuntu $${CODENAME} main" > /etc/apt/sources.list.d/tailscale.list
apt-get update -q
apt-get install -y -q "kubelet=${k8s_version}-*" "kubeadm=${k8s_version}-*" tailscale
apt-mark hold kubelet kubeadm
snap install aws-cli --classic

ssm() { /snap/bin/aws ssm get-parameter --region "${region}" --name "$1" --with-decryption --query Parameter.Value --output text; }

# --- instance identity (IMDSv2)
IMDS_TOKEN="$(curl -fsS -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 300')"
imds() { curl -fsS -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" "http://169.254.169.254/latest/meta-data/$1"; }
INSTANCE_ID="$(imds instance-id)"
AZ="$(imds placement/availability-zone)"

# --- tailnet. Use an ephemeral, pre-approved auth key (the node is removed from
# the tailnet when it terminates) or an OAuth client secret (does not expire).
# Both require a tag.
AUTHKEY="$(ssm "${tailscale_authkey_param}")"
case "$AUTHKEY" in
  tskey-client-*) AUTHKEY="$${AUTHKEY}?ephemeral=true&preauthorized=true" ;;
esac
tailscale up --authkey "$AUTHKEY" --advertise-tags "${tailscale_advertise_tags}" --hostname "spot-$${INSTANCE_ID}"
unset AUTHKEY
NODE_IP="$(tailscale ip -4)"
%{ if dual_stack ~}
NODE_IP="$${NODE_IP},$(tailscale ip -6)"
%{ endif ~}

# Set node-ip to the tailnet address (Cilium VXLAN to the control plane) and set providerID:
# without providerID, cluster-autoscaler cannot match the Node to its ASG instance
# and terminates it as "unregistered" after about 15 minutes.
cat > /etc/default/kubelet <<KUBELET
KUBELET_EXTRA_ARGS="--node-ip=$${NODE_IP} --provider-id=aws:///$${AZ}/$${INSTANCE_ID} --node-labels=node.kubernetes.io/lifecycle=spot"
KUBELET

# --- join: token rotated by the join-token CronJob and CA hash (Ansible).
# The hash validates discovery and prevents the worker from trusting a fake API server.
kubeadm join "${api_endpoint}:6443" \
  --token "$(ssm "${join_token_param}")" \
  --discovery-token-ca-cert-hash "$(ssm "${ca_cert_hash_param}")"
