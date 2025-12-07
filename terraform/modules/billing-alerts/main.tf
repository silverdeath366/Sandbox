# Billing Alerts Module
# Creates CloudWatch billing alerts for cost monitoring

terraform {
  required_version = ">= 1.5.0"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

# SNS Topic for billing alerts
resource "aws_sns_topic" "billing_alerts" {
  name = "${var.project_name}-billing-alerts"

  tags = var.tags
}

# SNS Topic Subscription (email) - requires confirmation
resource "aws_sns_topic_subscription" "billing_alerts" {
  count     = length(var.alert_emails)
  topic_arn = aws_sns_topic.billing_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_emails[count.index]
}

# CloudWatch Metric Alarm for each threshold
resource "aws_cloudwatch_metric_alarm" "billing_threshold" {
  count               = length(var.thresholds)
  alarm_name          = "${var.project_name}-billing-${var.thresholds[count.index]}-usd"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = "1"
  metric_name         = "EstimatedCharges"
  namespace           = "AWS/Billing"
  period              = "86400"  # 1 day
  statistic           = "Maximum"
  threshold           = var.thresholds[count.index]
  alarm_description   = "Alert when estimated AWS charges exceed $${var.thresholds[count.index]}"
  alarm_actions       = [aws_sns_topic.billing_alerts.arn]

  dimensions = {
    Currency = "USD"
  }

  tags = var.tags
}

# Note: CloudWatch Billing metrics require billing alerts to be enabled in AWS Console
# Go to: Billing > Preferences > Receive Billing Alerts

