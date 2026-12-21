# Cloudflare token used by the Terraform workflow (cloudflare/ stack).
# Set the real value outside Terraform. value_wo is write-only: with `value`, every
# refresh would copy the real token into the state.
#   aws ssm put-parameter --overwrite --type SecureString \
#     --name <ssm_prefix>/terraform/cloudflare-api-token --value '<token>'
resource "aws_ssm_parameter" "cloudflare_api_token" {
  name             = "${var.ssm_prefix}/terraform/cloudflare-api-token"
  type             = "SecureString"
  value_wo         = "CHANGE_ME"
  value_wo_version = 1
  key_id           = aws_kms_key.this.arn

  lifecycle {
    # Never write the placeholder over a real value.
    ignore_changes = [value_wo_version]
  }
}
