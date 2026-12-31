output "resume_bucket_name" {
  description = "Name of the private, versioned resume bucket in LocalStack."
  value       = aws_s3_bucket.resumes.bucket
}

output "s3_endpoint" {
  description = "LocalStack S3 endpoint used by this Terraform configuration."
  value       = "http://localhost:4566"
}
