# ============================================
# Stage C: Environment Hardening
# Monitoring, Audit, Secrets, Compliance
# ============================================

# S3 bucket for CloudTrail logs (encrypted)
resource "aws_s3_bucket" "cloudtrail_logs" {
  bucket        = "devops-task1-cloudtrail-logs-${data.aws_caller_identity.current.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "cloudtrail_logs" {
  bucket = aws_s3_bucket.cloudtrail_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "cloudtrail_logs" {
  bucket = aws_s3_bucket.cloudtrail_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "cloudtrail_logs" {
  bucket                  = aws_s3_bucket.cloudtrail_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# S3 bucket policy for CloudTrail
resource "aws_s3_bucket_policy" "cloudtrail_logs" {
  bucket = aws_s3_bucket.cloudtrail_logs.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action   = "s3:PutObject"
        Resource = "${aws_s3_bucket.cloudtrail_logs.arn}/AWSLogs/${data.aws_caller_identity.current.account_id}/*"
        Condition = {
          StringEquals = {
            "s3:x-amz-acl" = "bucket-owner-full-control"
          }
        }
      },
      {
        Effect = "Allow"
        Principal = {
          Service = "cloudtrail.amazonaws.com"
        }
        Action   = "s3:GetBucketAcl"
        Resource = aws_s3_bucket.cloudtrail_logs.arn
      }
    ]
  })
}

# CloudTrail for audit logging
resource "aws_cloudtrail" "main" {
  name                          = "devops-task1-trail"
  s3_bucket_name                = aws_s3_bucket.cloudtrail_logs.id
  include_global_service_events = true
  is_multi_region_trail         = true
  enable_log_file_validation    = true
  kms_key_id                    = aws_kms_key.cloudtrail.arn

  advanced_event_selector {
    name = "Management events"
    field_selector {
      field  = "eventCategory"
      equals = ["Management"]
    }
  }
}

# KMS key for CloudTrail encryption
data "aws_iam_policy_document" "cloudtrail_kms" {
  statement {
    sid    = "Enable IAM User Permissions"
    effect = "Allow"
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
    actions   = ["kms:*"]
    resources = ["*"]
  }
  statement {
    sid    = "Allow CloudTrail to encrypt logs"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions = [
      "kms:GenerateDataKey*",
      "kms:Decrypt"
    ]
    resources = ["*"]
    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["arn:aws:cloudtrail:*:${data.aws_caller_identity.current.account_id}:trail/*"]
    }
  }
  statement {
    sid    = "Allow CloudTrail to describe key"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    actions   = ["kms:DescribeKey"]
    resources = ["*"]
  }
}

resource "aws_kms_key" "cloudtrail" {
  description             = "KMS key for CloudTrail log encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.cloudtrail_kms.json
}

resource "aws_kms_alias" "cloudtrail" {
  name          = "alias/cloudtrail-devops-task1"
  target_key_id = aws_kms_key.cloudtrail.key_id
}

# CloudWatch Log Group for OpenSearch
resource "aws_cloudwatch_log_group" "opensearch" {
  name              = "/aws/opensearch/marketplace-search"
  retention_in_days = 30
}

# CloudWatch Dashboard
resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "DevOps-Task1-Marketplace"
  dashboard_body = jsonencode({
    widgets = [
      {
        type = "metric"
        x    = 0
        y    = 0
        width = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/ES", "SearchableDocuments", { stat = "Sum" }],
            ["AWS/ES", "FreeStorageSpace", { stat = "Average" }],
            ["AWS/ES", "CPUUtilization", { stat = "Average" }]
          ]
          period = 300
          stat   = "Average"
          region = var.aws_region
          title  = "OpenSearch Cluster Health"
        }
      },
      {
        type = "metric"
        x    = 12
        y    = 0
        width = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/ES", "SearchRate", { stat = "Sum" }],
            ["AWS/ES", "IndexingRate", { stat = "Sum" }]
          ]
          period = 300
          stat   = "Sum"
          region = var.aws_region
          title  = "Request Rates"
        }
      },
      {
        type = "metric"
        x    = 0
        y    = 6
        width = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/ES", "SearchLatency", { stat = "Average" }],
            ["AWS/ES", "IndexingLatency", { stat = "Average" }]
          ]
          period = 300
          stat   = "Average"
          region = var.aws_region
          title  = "Latency"
        }
      },
      {
        type = "metric"
        x    = 12
        y    = 6
        width = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/ES", "ClusterStatus.red", { stat = "Maximum" }],
            ["AWS/ES", "ClusterStatus.yellow", { stat = "Maximum" }],
            ["AWS/ES", "ClusterStatus.green", { stat = "Maximum" }]
          ]
          period = 300
          stat   = "Maximum"
          region = var.aws_region
          title  = "Cluster Status"
        }
      }
    ]
  })
}

# CloudWatch Alarms
resource "aws_cloudwatch_metric_alarm" "opensearch_cpu" {
  alarm_name          = "opensearch-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/ES"
  period              = 300
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "OpenSearch CPU > 80%"
  dimensions = {
    DomainName = aws_opensearch_domain.search.domain_name
    ClientId   = data.aws_caller_identity.current.account_id
  }
}

resource "aws_cloudwatch_metric_alarm" "opensearch_disk" {
  alarm_name          = "opensearch-low-disk"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 2
  metric_name         = "FreeStorageSpace"
  namespace           = "AWS/ES"
  period              = 300
  statistic           = "Average"
  threshold           = 5120
  alarm_description   = "OpenSearch free disk < 5GB"
  dimensions = {
    DomainName = aws_opensearch_domain.search.domain_name
    ClientId   = data.aws_caller_identity.current.account_id
  }
}

resource "aws_cloudwatch_metric_alarm" "opensearch_search_latency" {
  alarm_name          = "opensearch-high-search-latency"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "SearchLatency"
  namespace           = "AWS/ES"
  period              = 300
  statistic           = "Average"
  threshold           = 1
  alarm_description   = "OpenSearch search latency > 1s"
  dimensions = {
    DomainName = aws_opensearch_domain.search.domain_name
    ClientId   = data.aws_caller_identity.current.account_id
  }
}

# IAM policy for least-privilege OpenSearch access
resource "aws_iam_policy" "opensearch_readonly" {
  name        = "OpenSearchReadOnly"
  description = "Read-only access to marketplace search domain"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "es:ESHttpGet",
          "es:ESHttpPost",
          "es:DescribeElasticsearchDomain",
          "es:DescribeElasticsearchDomains"
        ]
        Resource = "${aws_opensearch_domain.search.arn}/*"
      }
    ]
  })
}

# SNS topic for alarms
resource "aws_sns_topic" "alarms" {
  name = "devops-task1-alarms"
}

# Output alarm details
output "sns_topic_arn" {
  description = "SNS topic ARN for alarm notifications"
  value       = aws_sns_topic.alarms.arn
}

# Secrets Manager for OpenSearch admin password
resource "aws_secretsmanager_secret" "opensearch_password" {
  name = "opensearch-marketplace-search-admin-password"
}

resource "aws_secretsmanager_secret_version" "opensearch_password" {
  secret_id     = aws_secretsmanager_secret.opensearch_password.id
  secret_string = jsonencode({
    username = var.opensearch_admin_user
    password = var.opensearch_admin_password
  })
}

# IAM role for Lambda
resource "aws_iam_role" "opensearch_lambda" {
  name = "opensearch-indexer-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_vpc" {
  role       = aws_iam_role.opensearch_lambda.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "opensearch_lambda" {
  name = "opensearch-indexer-lambda-policy"
  role = aws_iam_role.opensearch_lambda.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret"
        ]
        Resource = aws_secretsmanager_secret.opensearch_password.arn
      },
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "*"
      }
    ]
  })
}

# Lambda security group
resource "aws_security_group" "lambda" {
  name        = "opensearch-indexer-lambda-sg"
  description = "Security group for OpenSearch indexer Lambda"
  vpc_id      = aws_vpc.main.id
}

resource "aws_security_group_rule" "lambda_egress_opensearch" {
  type                     = "egress"
  from_port                = 443
  to_port                  = 443
  protocol                 = "tcp"
  security_group_id        = aws_security_group.lambda.id
  source_security_group_id = aws_security_group.opensearch.id
}

resource "aws_security_group_rule" "lambda_egress_all" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  security_group_id = aws_security_group.lambda.id
  cidr_blocks       = ["0.0.0.0/0"]
}

# Allow Lambda SG to access OpenSearch
resource "aws_security_group_rule" "opensearch_ingress_lambda" {
  type                     = "ingress"
  from_port                = 443
  to_port                  = 443
  protocol                 = "tcp"
  security_group_id        = aws_security_group.opensearch.id
  source_security_group_id = aws_security_group.lambda.id
}

# Lambda function (created via archive_file + aws_lambda_function)
data "archive_file" "lambda_code" {
  type        = "zip"
  source_file = "${path.module}/../scripts/lambda_function.py"
  output_path = "${path.module}/lambda_function.zip"
}

resource "aws_lambda_function" "opensearch_indexer" {
  filename         = data.archive_file.lambda_code.output_path
  function_name    = "opensearch-marketplace-indexer"
  role             = aws_iam_role.opensearch_lambda.arn
  handler          = "lambda_function.lambda_handler"
  runtime          = "python3.12"
  timeout          = 120
  source_code_hash = data.archive_file.lambda_code.output_base64sha256

  vpc_config {
    subnet_ids         = aws_subnet.private[*].id
    security_group_ids = [aws_security_group.lambda.id]
  }

  environment {
    variables = {
      OPENSEARCH_ENDPOINT       = aws_opensearch_domain.search.endpoint
      OPENSEARCH_ADMIN_USER     = var.opensearch_admin_user
      OPENSEARCH_PASSWORD_SECRET = aws_secretsmanager_secret.opensearch_password.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.opensearch_lambda, aws_security_group_rule.opensearch_ingress_lambda]
}

resource "aws_cloudwatch_log_group" "opensearch_lambda" {
  name              = "/aws/lambda/opensearch-marketplace-indexer"
  retention_in_days = 7
}

# Allow Lambda to be invoked for demo
resource "aws_lambda_permission" "invoke_by_demo" {
  statement_id  = "AllowDemoInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.opensearch_indexer.function_name
  principal     = "lambda.amazonaws.com"
}

# VPC Endpoints for Lambda (private subnet access to AWS services)
resource "aws_security_group" "vpc_endpoint" {
  name        = "vpc-endpoint-sg"
  description = "Security group for VPC endpoints"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }
}

resource "aws_vpc_endpoint" "secretsmanager" {
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.aws_region}.secretsmanager"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoint.id]
  private_dns_enabled = true
}

resource "aws_vpc_endpoint" "logs" {
  vpc_id              = aws_vpc.main.id
  service_name        = "com.amazonaws.${var.aws_region}.logs"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = aws_subnet.private[*].id
  security_group_ids  = [aws_security_group.vpc_endpoint.id]
  private_dns_enabled = true
}
