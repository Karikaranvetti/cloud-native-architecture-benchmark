# Terraform configuration for Monolithic Architecture on EC2
# Uses t2.micro (free tier eligible)

terraform {
  required_version = ">= 1.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# Variables
variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "us-east-1"
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t3.micro"
}

variable "key_name" {
  description = "SSH key pair name (optional)"
  type        = string
  default     = ""
}

# Data sources
data "aws_ami" "amazon_linux_2" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# Security Group
resource "aws_security_group" "monolithic" {
  name        = "benchmark-monolithic-sg"
  description = "Security group for monolithic benchmark application"
  vpc_id      = data.aws_vpc.default.id

  # HTTP access for the application
  ingress {
    from_port   = 3000
    to_port     = 3000
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Application port"
  }

  # SSH access (optional, for debugging)
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "SSH access"
  }

  # All outbound traffic
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "benchmark-monolithic-sg"
    Project = "cloud-benchmark"
  }
}

# IAM Role for EC2 (CloudWatch access)
resource "aws_iam_role" "ec2_role" {
  name = "benchmark-monolithic-ec2-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })

  tags = {
    Project = "cloud-benchmark"
  }
}

resource "aws_iam_role_policy_attachment" "cloudwatch" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "s3_read" {
  role       = aws_iam_role.ec2_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonS3ReadOnlyAccess"
}

resource "aws_iam_instance_profile" "ec2_profile" {
  name = "benchmark-monolithic-profile"
  role = aws_iam_role.ec2_role.name
}

# EC2 Instance
resource "aws_instance" "monolithic" {
  ami                    = data.aws_ami.amazon_linux_2.id
  instance_type          = var.instance_type
  key_name               = var.key_name != "" ? var.key_name : null
  vpc_security_group_ids = [aws_security_group.monolithic.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2_profile.name
  subnet_id              = data.aws_subnets.default.ids[0]

  # Enable detailed monitoring for CloudWatch
  monitoring = true

  # Use unlimited CPU credits to avoid throttling during benchmarks
  # t3.micro baseline is only 10% CPU - benchmarks need burst capacity
  credit_specification {
    cpu_credits = "unlimited"
  }

  user_data = <<-EOF
              #!/bin/bash
              exec > /var/log/user-data.log 2>&1
              set -ex

              # Update system
              yum update -y

              # Install Docker
              amazon-linux-extras install docker -y
              systemctl start docker
              systemctl enable docker

              # Install CloudWatch agent
              yum install amazon-cloudwatch-agent -y

              # Pull and run the monolithic app from Docker Hub
              docker pull karikaranmsc/benchmark-monolithic:latest
              docker run -d --name benchmark-app --restart always -p 3000:3000 karikaranmsc/benchmark-monolithic:latest

              # Signal that instance is ready
              touch /tmp/instance-ready

              echo "Instance initialization complete"
              EOF

  root_block_device {
    volume_size           = 8
    volume_type           = "gp2"
    delete_on_termination = true
  }

  tags = {
    Name    = "benchmark-monolithic"
    Project = "cloud-benchmark"
  }
}

# Elastic IP for consistent endpoint
resource "aws_eip" "monolithic" {
  instance = aws_instance.monolithic.id
  domain   = "vpc"

  tags = {
    Name    = "benchmark-monolithic-eip"
    Project = "cloud-benchmark"
  }
}

# Outputs
output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.monolithic.id
}

output "public_ip" {
  description = "Public IP address"
  value       = aws_eip.monolithic.public_ip
}

output "public_dns" {
  description = "Public DNS name"
  value       = aws_instance.monolithic.public_dns
}

output "endpoint" {
  description = "Application endpoint URL"
  value       = "http://${aws_eip.monolithic.public_ip}:3000"
}

output "ssh_command" {
  description = "SSH command to connect"
  value       = var.key_name != "" ? "ssh -i ${var.key_name}.pem ec2-user@${aws_eip.monolithic.public_ip}" : "No SSH key configured"
}
