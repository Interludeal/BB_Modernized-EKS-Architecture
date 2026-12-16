data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-20*-kernel-*-x86_64"]
  }
}

resource "aws_kms_key" "postgres" {
  description         = "CMK for the ${local.name} Postgres EC2 root volume"
  enable_key_rotation = true
}

resource "aws_kms_alias" "postgres" {
  name          = "alias/${local.name}-postgres-ebs"
  target_key_id = aws_kms_key.postgres.key_id
}

resource "aws_security_group" "postgres" {
  name        = "${local.name}-postgres-sg"
  description = "Postgres EC2 host: 5432 from inside the VPC, optional SSH from allow-listed CIDRs"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "PostgreSQL from VPC"
    from_port   = 5432
    to_port     = 5432
    protocol    = "tcp"
    cidr_blocks = [var.vpc_cidr]
  }

  dynamic "ingress" {
    for_each = length(var.allowed_ssh_cidrs) > 0 ? [1] : []
    content {
      description = "SSH (allow-listed)"
      from_port   = 22
      to_port     = 22
      protocol    = "tcp"
      cidr_blocks = var.allowed_ssh_cidrs
    }
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${local.name}-postgres-sg"
  }
}

# SSM Session Manager instead of SSH keys: no key material to generate/store,
# and allowed_ssh_cidrs can stay empty by default.
data "aws_iam_policy_document" "postgres_ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "postgres_ec2" {
  name               = "${local.name}-postgres-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.postgres_ec2_assume.json
}

resource "aws_iam_role_policy_attachment" "postgres_ec2_ssm" {
  role       = aws_iam_role.postgres_ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# --- DB credentials: generated here, consumed by the EC2 host, ESO and the Lambda deploy ---

resource "random_password" "postgres" {
  length  = 32
  special = false # safe to embed in SQL and shell without quoting rules
}

resource "aws_secretsmanager_secret" "postgres" {
  name                    = "${local.name}/app/postgres"
  recovery_window_in_days = 0 # re-creatable under the same name right after a destroy
}

resource "aws_secretsmanager_secret_version" "postgres" {
  secret_id = aws_secretsmanager_secret.postgres.id
  secret_string = jsonencode({
    username = "petclinic"
    password = random_password.postgres.result
    host     = aws_instance.postgres.private_ip
    url      = "jdbc:postgresql://${aws_instance.postgres.private_ip}:5432/petclinic"
  })
}

resource "aws_iam_role_policy" "postgres_read_secret" {
  name = "${local.name}-postgres-read-secret"
  role = aws_iam_role.postgres_ec2.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "secretsmanager:GetSecretValue"
      Resource = aws_secretsmanager_secret.postgres.arn
    }]
  })
}

resource "aws_iam_instance_profile" "postgres_ec2" {
  name = "${local.name}-postgres-ec2-profile"
  role = aws_iam_role.postgres_ec2.name
}

resource "aws_instance" "postgres" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = var.postgres_instance_type
  subnet_id              = aws_subnet.public[0].id
  vpc_security_group_ids = [aws_security_group.postgres.id]
  iam_instance_profile   = aws_iam_instance_profile.postgres_ec2.name

  root_block_device {
    volume_type = "gp3"
    volume_size = var.postgres_volume_size_gb
    encrypted   = true
    kms_key_id  = aws_kms_key.postgres.arn
  }

  # Reads the one DB secret with the instance role; the password never appears in user_data or logs
  # (no `set -x`, SQL goes through stdin, server-side statement logging is off for that session).
  user_data = <<-EOF
    #!/bin/bash
    set -euo pipefail
    for i in $(seq 1 30); do dnf install -y postgresql15-server jq && break; sleep 10; done
    postgresql-setup --initdb
    echo "listen_addresses = '*'" >> /var/lib/pgsql/data/postgresql.conf
    echo "password_encryption = 'scram-sha-256'" >> /var/lib/pgsql/data/postgresql.conf
    echo "host petclinic petclinic ${var.vpc_cidr} scram-sha-256" >> /var/lib/pgsql/data/pg_hba.conf
    systemctl enable --now postgresql

    # The secret value is written after this instance exists (it contains its private IP), so retry.
    secret=""
    for i in $(seq 1 90); do
      secret=$(aws secretsmanager get-secret-value --region ${var.aws_region} --secret-id ${aws_secretsmanager_secret.postgres.arn} --query SecretString --output text) && break
      sleep 10
    done
    [ -n "$secret" ]
    pw=$(jq -er .password <<< "$secret")
    sudo -u postgres psql -q -v ON_ERROR_STOP=1 <<SQL
    SET log_min_error_statement = panic;
    CREATE ROLE petclinic LOGIN PASSWORD '$pw';
    CREATE DATABASE petclinic OWNER petclinic;
    SQL
  EOF

  # Needs a route to the internet (dnf) and permission to read the secret before first boot.
  depends_on = [aws_route_table_association.public, aws_iam_role_policy.postgres_read_secret]

  # AMI is pinned at creation time; the DB lives on this instance's root
  # volume, so a later AMI refresh must not force a replacement.
  lifecycle {
    ignore_changes = [ami]
  }

  tags = {
    Name = "${local.name}-postgres"
  }
}
