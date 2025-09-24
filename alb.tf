data "aws_acm_certificate" "cert" {
  domain      = "devxcommerce.com"
  statuses    = ["ISSUED"]
  most_recent = true
}

variable "aws_alb_config" {
  description = "Override ALB config"
  type        = any
  default     = {}
}

locals {
  alb_default = {
    name               = "${var.project_name}-alb"
    internal           = false
    load_balancer_type = "application"

    vpc_id  = module.vpc[0].vpc_id
    subnets = module.vpc[0].public_subnets

    enable_deletion_protection = false

    security_groups = [aws_security_group.alb_sg.id]

    listeners = {
      http = {
        port     = 80
        protocol = "HTTP"

        forward = {
          target_group_key = "wordpress_tg"
        }

        rules = {
          default_rule = {
            priority = 100
            actions = [{
              type             = "forward"
              target_group_key = "wordpress_tg"
            }]
            conditions = [{
              path_pattern = {
                values = ["/*"]
              }
            }]
          }
        }
      }

      https = {
        port            = 443
        protocol        = "HTTPS"
        certificate_arn = data.aws_acm_certificate.cert.arn
        ssl_policy      = "ELBSecurityPolicy-2016-08"

        forward = {
          target_group_key = "wordpress_tg"
        }

        rules = {
          default_rule = {
            priority = 100
            actions = [{
              type             = "forward"
              target_group_key = "wordpress_tg"
            }]
            conditions = [{
              path_pattern = {
                values = ["/*"]
              }
            }]
          }
        }
      }
    }

    target_groups = {
      wordpress_tg = {
        backend_protocol = "HTTP"
        backend_port     = 80
        target_type      = "instance"
        health_check = {
          path                = "/wp-admin/install.php"
          interval            = 30
          timeout             = 5
          healthy_threshold   = 2
          unhealthy_threshold = 2
          matcher             = "200-399"
        }
        create_attachment = false
      }
    }
  }

  alb_config = merge(local.alb_default, var.aws_alb_config)
}

module "alb" {
  source  = "terraform-aws-modules/alb/aws"
  version = "9.11.0"

  name               = local.alb_config.name
  internal           = local.alb_config.internal
  load_balancer_type = local.alb_config.load_balancer_type
  vpc_id             = local.alb_config.vpc_id
  subnets            = local.alb_config.subnets
  security_groups    = local.alb_config.security_groups

  enable_deletion_protection = local.alb_config.enable_deletion_protection

  listeners     = local.alb_config.listeners
  target_groups = local.alb_config.target_groups

  tags = {
    project     = var.project_name
    environment = var.environment
    name        = "${var.project_name}-${var.environment}-alb"
  }
}
