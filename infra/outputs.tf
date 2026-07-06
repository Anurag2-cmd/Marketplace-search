output "opensearch_domain_endpoint" {
  description = "OpenSearch domain endpoint"
  value       = aws_opensearch_domain.search.endpoint
}

output "opensearch_dashboard_url" {
  description = "OpenSearch Dashboards URL"
  value       = "https://${aws_opensearch_domain.search.endpoint}/_dashboards/"
}

output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.main.id
}

output "lambda_function_arn" {
  description = "Lambda function ARN for indexing"
  value       = aws_lambda_function.opensearch_indexer.arn
}

output "secretsmanager_arn" {
  description = "Secrets Manager ARN for OpenSearch password"
  value       = aws_secretsmanager_secret.opensearch_password.arn
}
