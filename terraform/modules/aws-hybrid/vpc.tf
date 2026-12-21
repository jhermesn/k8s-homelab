locals {
  workers = var.spot_workers.enabled ? 1 : 0
}

data "aws_availability_zones" "available" {
  state = "available"
}

# checkov:skip=CKV2_AWS_11: Flow logs (CloudWatch/S3 plus storage) would cost more
# than the worker they protect. The security group denies all ingress, leaving
# nothing to investigate on a single Spot instance with no ingress.
resource "aws_vpc" "this" {
  count                = local.workers
  cidr_block           = "10.60.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags                 = merge(local.tags, { Name = "${var.cluster_name}-spot" })
}

resource "aws_default_security_group" "this" {
  count  = local.workers
  vpc_id = aws_vpc.this[0].id
  # Intentionally has no rules. Resources must not use the default security group;
  # the worker launch template explicitly uses aws_security_group.spot_worker[0].
}

resource "aws_internet_gateway" "this" {
  count  = local.workers
  vpc_id = aws_vpc.this[0].id
  tags   = merge(local.tags, { Name = "${var.cluster_name}-spot" })
}

resource "aws_subnet" "public" {
  count             = 2 * local.workers
  vpc_id            = aws_vpc.this[0].id
  cidr_block        = cidrsubnet(aws_vpc.this[0].cidr_block, 8, count.index)
  availability_zone = data.aws_availability_zones.available.names[count.index]
  # Only the Spot worker launch template (network_interfaces) assigns a public IP;
  # instances launched in this subnet do not get one by default.
  tags = merge(local.tags, { Name = "${var.cluster_name}-spot-${count.index}" })
}

resource "aws_route_table" "public" {
  count  = local.workers
  vpc_id = aws_vpc.this[0].id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this[0].id
  }

  tags = merge(local.tags, { Name = "${var.cluster_name}-spot" })
}

resource "aws_route_table_association" "public" {
  count          = 2 * local.workers
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public[0].id
}

# checkov:skip=CKV2_AWS_5: Attached through network_interfaces.security_groups
# in the launch template (asg.tf). Checkov does not follow the reference through
# the ASG's nested mixed_instances_policy/launch_template.
resource "aws_security_group" "spot_worker" {
  count       = local.workers
  name_prefix = "${var.cluster_name}-spot-"
  vpc_id      = aws_vpc.this[0].id
  description = "Spot worker with no ingress rules; outbound connections only (Tailscale)"

  egress {
    description = "DNS"
    from_port   = 53
    to_port     = 53
    protocol    = "udp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "DNS (fallback TCP)"
    from_port   = 53
    to_port     = 53
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "HTTP (mirrors apt)"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "HTTPS (apt, SSM, Tailscale DERP fallback)"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Direct Tailscale WireGuard"
    from_port   = 41641
    to_port     = 41641
    protocol    = "udp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags, { Name = "${var.cluster_name}-spot" })
}
