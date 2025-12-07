variable "project_name" {
  description = "Project name for resource naming"
  type        = string
}

variable "thresholds" {
  description = "List of billing thresholds in USD"
  type        = list(number)
  default     = [100, 200, 300]
}

variable "alert_emails" {
  description = "List of email addresses to receive billing alerts"
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

