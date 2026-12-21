# Cloudflare token used by the Terraform workflow (cloudflare/ stack).
# Set the real value outside Terraform (it does not pass through tfvars or state):
#   aws ssm put-parameter --overwrite --type SecureString \
#     --name <ssm_prefix>/terraform/cloudflare-api-token --value '<token>'
resource "aws_ssm_parameter" "cloudflare_api_token" {
  name   = "${var.ssm_prefix}/terraform/cloudflare-api-token"
  type   = "SecureString"
  value  = "CHANGE_ME"
  key_id = aws_kms_key.this.arn

  lifecycle {
    ignore_changes = [value]
  }
}
