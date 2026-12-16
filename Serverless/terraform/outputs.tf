output "sqs_queue_arn" {
  value = aws_sqs_queue.this.arn
}

output "sqs_queue_url" {
  value = aws_sqs_queue.this.url
}

output "dlq_url" {
  value = aws_sqs_queue.dlq.url
}

output "lambda_function_arn" {
  value = aws_lambda_function.consumer.arn
}
