# desc: Terraform (HashiCorp)
# aliases: tf
# hosts: hashicorp.com terraform.io
# check: terraform version
V=$(curl -fsSL https://checkpoint-api.hashicorp.com/v1/check/terraform | jq -r .current_version)
curl -fsSL -o /tmp/tf.zip "https://releases.hashicorp.com/terraform/$V/terraform_${V}_linux_$ARCH.zip"
unzip -o -q /tmp/tf.zip terraform -d /usr/local/bin && rm /tmp/tf.zip
