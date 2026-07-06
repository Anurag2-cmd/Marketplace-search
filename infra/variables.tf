variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "availability_zones" {
  description = "Availability zones"
  type        = list(string)
  default     = ["us-east-1a", "us-east-1b"]
}

variable "opensearch_admin_user" {
  description = "OpenSearch master username"
  type        = string
  default     = "admin"
}

variable "opensearch_admin_password" {
  description = "OpenSearch master password (min 8 chars, uppercase, lowercase, digit, symbol)"
  type        = string
  sensitive   = true
}
