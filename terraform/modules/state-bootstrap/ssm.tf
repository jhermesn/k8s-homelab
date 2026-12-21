# Token da Cloudflare usado pelo workflow de Terraform (stack cloudflare/).
# Valor real entra fora do Terraform (não passa por tfvars nem pelo state):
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
