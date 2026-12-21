locals {
  workers = var.spot_workers.enabled ? 1 : 0
}

data "aws_availability_zones" "available" {
  state = "available"
}

# checkov:skip=CKV2_AWS_11: Flow logs (CloudWatch/S3 plus storage) would cost more
# than the worker they protect. The security group denies all ingress, leaving
# nothing to investigate on a single Spot instance with no ingress.
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "6.9.0"

  create_vpc = local.workers == 1
  name       = "${var.cluster_name}-spot"
  cidr       = "10.60.0.0/16"
  azs        = slice(data.aws_availability_zones.available.names, 0, 2)
  # Subnets do not map public IPs; only the Spot launch template asks for one.
  public_subnets = [for index in range(2) : cidrsubnet("10.60.0.0/16", 8, index)]

  tags = local.tags
}

# checkov:skip=CKV2_AWS_5: Attached through network_interfaces.security_groups
# in the launch template (asg.tf). Checkov does not follow the reference through
# the ASG's nested mixed_instances_policy/launch_template.
resource "aws_security_group" "spot_worker" {
  count       = local.workers
  name_prefix = "${var.cluster_name}-spot-"
  vpc_id      = module.vpc.vpc_id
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
