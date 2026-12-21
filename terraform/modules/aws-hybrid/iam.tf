resource "aws_iam_role" "spot_worker" {
  count = local.workers
  name  = "${var.cluster_name}-spot-worker"
  tags  = local.tags

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

# Access only the node bootstrap parameters, not the rest of SSM.
data "aws_iam_policy_document" "spot_worker" {
  count = local.workers

  statement {
    effect  = "Allow"
    actions = ["ssm:GetParameter"]
    resources = [
      aws_ssm_parameter.manual["spot-worker/tailscale-authkey"].arn,
      "${local.ssm_arn}/spot-worker/kubeadm-token",
      "${local.ssm_arn}/spot-worker/kubeadm-ca-cert-hash",
    ]
  }

  statement {
    effect    = "Allow"
    actions   = ["kms:Decrypt"]
    resources = [var.kms_key_arn]
  }
}

resource "aws_iam_role_policy" "spot_worker" {
  count  = local.workers
  name   = "read-bootstrap-params"
  role   = aws_iam_role.spot_worker[0].id
  policy = data.aws_iam_policy_document.spot_worker[0].json
}

resource "aws_iam_instance_profile" "spot_worker" {
  count = local.workers
  name  = "${var.cluster_name}-spot-worker"
  role  = aws_iam_role.spot_worker[0].name
}

# ---- cluster-autoscaler (IRSA, see irsa.tf)
data "aws_iam_policy_document" "cluster_autoscaler" {
  count = local.workers

  statement {
    sid    = "Describe"
    effect = "Allow"
    actions = [
      "autoscaling:DescribeAutoScalingGroups",
      "autoscaling:DescribeAutoScalingInstances",
      "autoscaling:DescribeLaunchConfigurations",
      "autoscaling:DescribeScalingActivities",
      "autoscaling:DescribeTags",
      "ec2:DescribeImages",
      "ec2:DescribeInstanceTypes",
      "ec2:DescribeLaunchTemplateVersions",
      "ec2:GetInstanceTypesFromInstanceRequirements",
    ]
    resources = ["*"] # Describe actions do not support resource-level permissions.
  }

  statement {
    sid    = "ScaleOwnASG"
    effect = "Allow"
    actions = [
      "autoscaling:SetDesiredCapacity",
      "autoscaling:TerminateInstanceInAutoScalingGroup",
    ]
    resources = [aws_autoscaling_group.spot_worker[0].arn]
  }
}
