# Stub only: resources are defined but not applied. No AWS account is connected yet.
# TODO(account-link): add a DLQ (redrive_policy) before this handles production traffic.

resource "aws_sqs_queue" "this" {
  name                       = "${var.project_name}-queue"
  visibility_timeout_seconds = 60
}

# TODO(account-link): replace this placeholder zip with a real build step (e.g. esbuild/sam build)
# that bundles node_modules; `archive_file` here only packages the handler source for the stub.
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/src"
  output_path = "${path.module}/build/lambda.zip"
}

resource "aws_iam_role" "lambda_exec" {
  name = "${var.project_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "lambda.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "basic_execution" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy_attachment" "vpc_access" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

data "aws_caller_identity" "current" {}

resource "aws_iam_role_policy" "consumer" {
  name = "${var.project_name}-consumer-policy"
  role = aws_iam_role.lambda_exec.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
        ]
        Resource = aws_sqs_queue.this.arn
      },
      {
        Effect = "Allow"
        Action = "secretsmanager:GetSecretValue"
        # TODO(account-link): set var.postgres_secret_arn to the real secret once it exists;
        # until then this stays scoped to this project's naming prefix, never account-wide.
        Resource = var.postgres_secret_arn != "" ? var.postgres_secret_arn : "arn:aws:secretsmanager:${var.aws_region}:${data.aws_caller_identity.current.account_id}:secret:${var.project_name}/*"
      },
    ]
  })
}

resource "aws_lambda_function" "consumer" {
  function_name    = "${var.project_name}-fn"
  role             = aws_iam_role.lambda_exec.arn
  handler          = "handler.handler"
  runtime          = "nodejs20.x"
  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  timeout          = 30

  vpc_config {
    subnet_ids         = var.vpc_subnet_ids
    security_group_ids = var.vpc_security_group_ids
  }

  environment {
    variables = {
      # TODO(account-link): populate from var.postgres_secret_arn (Secrets Manager) once the
      # EC2 PostgreSQL instance exists; do not hardcode host/user/password here.
      PGHOST     = ""
      PGPORT     = "5432"
      PGDATABASE = ""
      PGUSER     = ""
      PGPASSWORD = ""
    }
  }
}

resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.this.arn
  function_name    = aws_lambda_function.consumer.arn
  batch_size       = 10

  function_response_types = ["ReportBatchItemFailures"]
}
