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

  # DB authentication (setting the postgres role password) is out of scope
  # for this PR -- it needs a secret source (Secrets Manager/SSM) which is
  # explicitly excluded from phase 1. pg_hba.conf allows scram-sha-256 auth
  # from the VPC CIDR, but no role has a password yet, so nothing can log in
  # until a follow-up sets one (e.g. via SSM session + `ALTER ROLE ... PASSWORD`).
  user_data = <<-EOF
    #!/bin/bash
    dnf install -y postgresql15-server
    postgresql-setup --initdb
    echo "listen_addresses = '*'" >> /var/lib/pgsql/data/postgresql.conf
    echo "host all all ${var.vpc_cidr} scram-sha-256" >> /var/lib/pgsql/data/pg_hba.conf
    systemctl enable --now postgresql
  EOF

  # AMI is pinned at creation time; the DB lives on this instance's root
  # volume, so a later AMI refresh must not force a replacement.
  lifecycle {
    ignore_changes = [ami]
  }

  tags = {
    Name = "${local.name}-postgres"
  }
}
