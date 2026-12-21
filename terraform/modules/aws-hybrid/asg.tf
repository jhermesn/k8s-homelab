data "aws_ssm_parameter" "ubuntu" {
  count = local.workers
  name  = "/aws/service/canonical/ubuntu/server/26.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_launch_template" "spot_worker" {
  # checkov:skip=CKV_AWS_88: A public IP avoids NAT, which would cost more than the worker;
  # the security group has no ingress rules.
  count         = local.workers
  name_prefix   = "${var.cluster_name}-spot-"
  image_id      = data.aws_ssm_parameter.ubuntu[0].value
  instance_type = var.spot_workers.instance_types[0] # Overridden by ASG overrides.

  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [aws_security_group.spot_worker[0].id]
    delete_on_termination       = true
  }

  block_device_mappings {
    device_name = "/dev/sda1"
    ebs {
      volume_size           = var.spot_workers.root_volume_gib
      volume_type           = "gp3"
      encrypted             = true
      delete_on_termination = true
    }
  }

  iam_instance_profile {
    arn = aws_iam_instance_profile.spot_worker[0].arn
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2
    http_put_response_hop_limit = 1          # Pods without hostNetwork cannot reach IMDS.
  }

  user_data = base64encode(templatefile("${path.module}/userdata.sh.tpl", {
    k8s_minor                = local.k8s_minor
    k8s_version              = var.kubernetes_version
    region                   = local.region
    tailscale_authkey_param  = aws_ssm_parameter.manual["spot-worker/tailscale-authkey"].name
    join_token_param         = "${var.ssm_prefix}/spot-worker/kubeadm-token"
    ca_cert_hash_param       = "${var.ssm_prefix}/spot-worker/kubeadm-ca-cert-hash"
    api_endpoint             = var.api_endpoint
    tailscale_advertise_tags = var.tailscale_advertise_tags
    dual_stack               = var.dual_stack
  }))

  tag_specifications {
    resource_type = "instance"
    tags          = merge(local.tags, { Name = "${var.cluster_name}-spot-worker" })
  }

  tag_specifications {
    resource_type = "volume"
    tags          = merge(local.tags, { Name = "${var.cluster_name}-spot-worker" })
  }
}

resource "aws_autoscaling_group" "spot_worker" {
  count               = local.workers
  name                = "${var.cluster_name}-spot-worker"
  min_size            = 0
  max_size            = var.spot_workers.max_size
  desired_capacity    = 0
  vpc_zone_identifier = module.vpc.public_subnets
  # Replace the instance when a rebalance recommendation arrives, before the 2-minute notice.
  capacity_rebalance = true

  mixed_instances_policy {
    instances_distribution {
      on_demand_base_capacity                  = 0
      on_demand_percentage_above_base_capacity = 0
      spot_allocation_strategy                 = "price-capacity-optimized"
    }

    launch_template {
      launch_template_specification {
        launch_template_id = aws_launch_template.spot_worker[0].id
        version            = aws_launch_template.spot_worker[0].latest_version
      }

      # More Spot pools improve capacity availability and reduce interruptions.
      dynamic "override" {
        for_each = var.spot_workers.instance_types
        content {
          instance_type = override.value
        }
      }
    }
  }

  dynamic "tag" {
    for_each = merge(local.tags, {
      Name = "${var.cluster_name}-spot-worker"
      # cluster-autoscaler auto-discovery
      "k8s.io/cluster-autoscaler/enabled"             = "true"
      "k8s.io/cluster-autoscaler/${var.cluster_name}" = "owned"
      # Scale from zero: the autoscaler uses these tags to model the node (kubelet labels in user data).
      "k8s.io/cluster-autoscaler/node-template/label/node.kubernetes.io/lifecycle" = "spot"
    })
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = tag.key == "Name"
    }
  }

  instance_refresh {
    strategy = "Rolling"
    preferences {
      min_healthy_percentage = 0
    }
  }

  # desired_capacity is managed by cluster-autoscaler.
  lifecycle {
    ignore_changes = [desired_capacity]
  }
}
