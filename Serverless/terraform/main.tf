data "terraform_remote_state" "infra" {
  backend = "s3"
  config = {
    bucket = "bb-tfstate-027457927660"
    key    = "iac/terraform.tfstate"
    region = "ap-southeast-2"
  }
}

# The Lambda has no route to Secrets Manager (VPC without NAT), so the DB credentials are read
# at deploy time and passed as environment variables.
data "aws_secretsmanager_secret_version" "postgres" {
  secret_id = var.postgres_secret_name
}

locals {
  infra = data.terraform_remote_state.infra.outputs
  db    = jsondecode(data.aws_secretsmanager_secret_version.postgres.secret_string)
}

resource "aws_sqs_queue" "dlq" {
  name                      = "${var.project_name}-dlq"
  message_retention_seconds = 1209600
}

resource "aws_sqs_queue" "this" {
  name                       = "${var.project_name}-queue"
  visibility_timeout_seconds = 180 # 6x the function timeout

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = 3
  })
}

# Built by the workflow: src/ plus production node_modules.
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_dir  = var.package_dir != "" ? var.package_dir : "${path.module}/../lambda"
  excludes    = ["test", ".gitignore"]
  output_path = "${path.module}/build/lambda.zip"
}

resource "aws_security_group" "lambda" {
  name        = "${var.project_name}-sg"
  description = "Consumer Lambda: outbound to PostgreSQL only"
  vpc_id      = local.infra.vpc_id
}

resource "aws_vpc_security_group_egress_rule" "postgres" {
  security_group_id            = aws_security_group.lambda.id
  referenced_security_group_id = local.infra.postgres_security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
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

# Includes the CloudWatch Logs permissions.
resource "aws_iam_role_policy_attachment" "vpc_access" {
  role       = aws_iam_role.lambda_exec.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}

resource "aws_iam_role_policy" "consumer" {
  name = "${var.project_name}-consumer-policy"
  role = aws_iam_role.lambda_exec.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow"
      Action = [
        "sqs:ReceiveMessage",
        "sqs:DeleteMessage",
        "sqs:GetQueueAttributes",
      ]
      Resource = aws_sqs_queue.this.arn
    }]
  })
}

# Managed here so that destroy removes it too.
resource "aws_cloudwatch_log_group" "consumer" {
  name              = "/aws/lambda/${var.project_name}-fn"
  retention_in_days = 7
}

resource "aws_lambda_function" "consumer" {
  function_name    = "${var.project_name}-fn"
  role             = aws_iam_role.lambda_exec.arn
  handler          = "src/handler.handler"
  runtime          = "nodejs22.x"
  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  timeout          = 30

  vpc_config {
    subnet_ids         = local.infra.public_subnet_ids
    security_group_ids = [aws_security_group.lambda.id]
  }

  environment {
    variables = {
      PGHOST     = local.db.host
      PGPORT     = "5432"
      PGDATABASE = "petclinic"
      PGUSER     = local.db.username
      PGPASSWORD = local.db.password
    }
  }

  depends_on = [aws_cloudwatch_log_group.consumer, aws_iam_role_policy_attachment.vpc_access]
}

resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.this.arn
  function_name    = aws_lambda_function.consumer.arn
  batch_size       = 10

  function_response_types = ["ReportBatchItemFailures"]

  # Keep the number of DB connections small (Postgres runs on a t3.micro).
  scaling_config {
    maximum_concurrency = 2
  }

  depends_on = [aws_iam_role_policy.consumer]
}
