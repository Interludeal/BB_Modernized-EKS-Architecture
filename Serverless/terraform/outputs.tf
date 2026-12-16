output "sqs_queue_arn" {
  value = aws_sqs_queue.this.arn
}

output "lambda_function_arn" {
  value = aws_lambda_function.consumer.arn
}
