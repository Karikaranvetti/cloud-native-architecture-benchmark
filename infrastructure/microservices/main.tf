# Terraform configuration for Microservices Architecture
# Uses Docker Compose on a single EC2 instance (free tier eligible)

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

variable "docker_hub_user" {
  description = "Docker Hub username"
  type        = string
  default     = "karikaranmsc"
}

# Data sources
data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# Get latest Amazon Linux 2023 AMI
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Security Group
resource "aws_security_group" "microservices" {
  name        = "benchmark-microservices-sg"
  description = "Security group for microservices benchmark"
  vpc_id      = data.aws_vpc.default.id

  # HTTP access for all services via nginx reverse proxy
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP - Nginx reverse proxy"
  }

  # Direct access to catalog service (for testing)
  ingress {
    from_port   = 8081
    to_port     = 8081
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Catalog service"
  }

  # Direct access to cart service (for testing)
  ingress {
    from_port   = 8082
    to_port     = 8082
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Cart service"
  }

  # Direct access to order service (for testing)
  ingress {
    from_port   = 8083
    to_port     = 8083
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Order service"
  }

  # SSH access (optional, for debugging)
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "SSH"
  }

  # Allow all outbound traffic
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name    = "benchmark-microservices-sg"
    Project = "cloud-benchmark"
  }
}

# IAM Role for EC2 (CloudWatch metrics)
resource "aws_iam_role" "ec2_role" {
  name = "benchmark-microservices-ec2-role"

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

resource "aws_iam_instance_profile" "ec2_profile" {
  name = "benchmark-microservices-profile"
  role = aws_iam_role.ec2_role.name
}

# EC2 Instance
resource "aws_instance" "microservices" {
  ami                    = data.aws_ami.amazon_linux.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.microservices.id]
  iam_instance_profile   = aws_iam_instance_profile.ec2_profile.name
  subnet_id              = data.aws_subnets.default.ids[0]

  # Enable detailed monitoring for CloudWatch
  monitoring = true

  # Use unlimited CPU credits to avoid throttling during benchmarks
  credit_specification {
    cpu_credits = "unlimited"
  }

  user_data = base64encode(<<-EOF
    #!/bin/bash
    set -ex

    # Update system
    dnf update -y

    # Install Docker
    dnf install -y docker
    systemctl enable docker
    systemctl start docker

    # Install Docker Compose v2
    mkdir -p /usr/local/lib/docker/cli-plugins
    curl -SL "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-x86_64" \
      -o /usr/local/lib/docker/cli-plugins/docker-compose
    chmod +x /usr/local/lib/docker/cli-plugins/docker-compose

    # Create app directory
    mkdir -p /app
    cd /app

    # Create docker-compose.yml
    cat > /app/docker-compose.yml << 'COMPOSE'
    version: '3.8'

    services:
      catalog-service:
        image: ${var.docker_hub_user}/benchmark-catalog:latest
        container_name: catalog
        ports:
          - "8081:8081"
        environment:
          - PORT=8081
          - SERVICE_NAME=catalog
          - NODE_ENV=production
        networks:
          - benchmark-net
        restart: unless-stopped
        healthcheck:
          test: ["CMD", "wget", "-q", "--spider", "http://localhost:8081/health"]
          interval: 10s
          timeout: 5s
          retries: 3
          start_period: 30s

      cart-service:
        image: ${var.docker_hub_user}/benchmark-cart:latest
        container_name: cart
        ports:
          - "8082:8082"
        environment:
          - PORT=8082
          - SERVICE_NAME=cart
          - NODE_ENV=production
          - CATALOG_URL=http://catalog-service:8081
        depends_on:
          catalog-service:
            condition: service_healthy
        networks:
          - benchmark-net
        restart: unless-stopped
        healthcheck:
          test: ["CMD", "wget", "-q", "--spider", "http://localhost:8082/health"]
          interval: 10s
          timeout: 5s
          retries: 3
          start_period: 30s

      order-service:
        image: ${var.docker_hub_user}/benchmark-order:latest
        container_name: order
        ports:
          - "8083:8083"
        environment:
          - PORT=8083
          - SERVICE_NAME=orders
          - NODE_ENV=production
          - CART_URL=http://cart-service:8082
        depends_on:
          cart-service:
            condition: service_healthy
        networks:
          - benchmark-net
        restart: unless-stopped
        healthcheck:
          test: ["CMD", "wget", "-q", "--spider", "http://localhost:8083/health"]
          interval: 10s
          timeout: 5s
          retries: 3
          start_period: 30s

      # Nginx reverse proxy to unify endpoints (like monolithic)
      nginx:
        image: nginx:alpine
        container_name: nginx
        ports:
          - "80:80"
        volumes:
          - /app/nginx.conf:/etc/nginx/nginx.conf:ro
        depends_on:
          - catalog-service
          - cart-service
          - order-service
        networks:
          - benchmark-net
        restart: unless-stopped

    networks:
      benchmark-net:
        driver: bridge
    COMPOSE

    # Create nginx.conf for routing
    cat > /app/nginx.conf << 'NGINX'
    events {
        worker_connections 1024;
    }

    http {
        upstream catalog {
            server catalog-service:8081;
        }
        upstream cart {
            server cart-service:8082;
        }
        upstream order {
            server order-service:8083;
        }

        server {
            listen 80;

            # Health check endpoint
            location /health {
                return 200 '{"status":"healthy","service":"nginx-proxy"}';
                add_header Content-Type application/json;
            }

            # Catalog service routes
            location /products {
                proxy_pass http://catalog;
                proxy_set_header Host $host;
                proxy_set_header X-Real-IP $remote_addr;
            }

            # Cart service routes
            location /cart {
                proxy_pass http://cart;
                proxy_set_header Host $host;
                proxy_set_header X-Real-IP $remote_addr;
            }

            # Order service routes
            location /orders {
                proxy_pass http://order;
                proxy_set_header Host $host;
                proxy_set_header X-Real-IP $remote_addr;
            }
        }
    }
    NGINX

    # Pull images and start services
    cd /app
    docker compose pull
    docker compose up -d

    # Create health check script
    cat > /app/check-health.sh << 'HEALTH'
    #!/bin/bash
    echo "Checking service health..."
    curl -s http://localhost/health && echo ""
    curl -s http://localhost/products | head -c 200 && echo ""
    curl -s http://localhost/cart/test-user | head -c 200 && echo ""
    curl -s http://localhost/orders/user/test-user | head -c 200 && echo ""
    HEALTH
    chmod +x /app/check-health.sh

    # Signal completion
    echo "MICROSERVICES_READY" > /app/ready.txt
  EOF
  )

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
  }

  tags = {
    Name    = "benchmark-microservices"
    Project = "cloud-benchmark"
  }
}

# Outputs
output "instance_id" {
  description = "EC2 instance ID"
  value       = aws_instance.microservices.id
}

output "public_ip" {
  description = "Public IP address"
  value       = aws_instance.microservices.public_ip
}

output "endpoint" {
  description = "Application endpoint (via Nginx)"
  value       = "http://${aws_instance.microservices.public_ip}"
}

output "direct_endpoints" {
  description = "Direct service endpoints (for debugging)"
  value = {
    catalog = "http://${aws_instance.microservices.public_ip}:8081"
    cart    = "http://${aws_instance.microservices.public_ip}:8082"
    order   = "http://${aws_instance.microservices.public_ip}:8083"
  }
}
