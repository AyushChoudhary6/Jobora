# Local AWS infrastructure with Terraform

This configuration provisions a private, versioned S3 bucket in LocalStack. Terraform uses dummy AWS credentials and an explicit LocalStack endpoint; it does not create resources in AWS.

## Prerequisites

- Docker Desktop with Compose
- Terraform 1.5 or later
- A LocalStack auth token (the current image requires one; use a free plan if available to your account)

## Start LocalStack

Get a token from your LocalStack account. LocalStack has its own account and licensing terms; this setup avoids AWS cloud usage and AWS charges. Put the token in the ignored file `infra/terraform/.env`:

```dotenv
LOCALSTACK_AUTH_TOKEN=<your-localstack-token>
```

Do not commit or share this file. Compose loads it for the LocalStack container.

```bash
docker compose up -d localstack
```

Check that the service is ready:

```bash
docker compose logs -f localstack
```

Stop following the logs with Ctrl+C; this does not stop the container.

## Run Terraform against LocalStack

From the repository root:

```bash
terraform -chdir=infra/terraform init
terraform -chdir=infra/terraform fmt -check -recursive
terraform -chdir=infra/terraform validate
terraform -chdir=infra/terraform plan
terraform -chdir=infra/terraform apply
```

Confirm the bucket exists locally:

```bash
AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_DEFAULT_REGION=us-east-1 \
  aws --endpoint-url=http://localhost:4566 s3 ls
```

To remove the local Terraform-managed resources, while LocalStack is running:

```bash
terraform -chdir=infra/terraform destroy
```

Do not remove the `endpoints` configuration or replace the dummy credentials with real AWS credentials unless intentionally adapting this configuration for AWS. No AWS credentials or billable AWS infrastructure are needed for this LocalStack exercise.
