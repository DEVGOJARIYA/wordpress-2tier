
variable "wordpress_db_name" {
  type    = string
  default = "mydb"
}

variable "wordpress_db_user" {
  type    = string
  default = "admin"
}

variable "wordpress_db_password" {
  type    = string
  default = "admin123"
}

# Get latest Amazon Linux 2 AMI
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }
}

variable "rds_endpoint" {
  type    = string
  default = "cbd-dev-postgresql.cocou40rpyv5.ap-south-1.rds.amazonaws.com"
}

variable "wp_admin_user" {
  type    = string
  default = "admin"
}

variable "wp_admin_password" {
  type    = string
  default = "admin123"
}

variable "wp_admin_email" {
  type    = string
  default = "devgopalpatel@gmail.com"
}

variable "wp_title" {
  type    = string
  default = "Wordpress title"
}
locals {
  user_data = templatefile("${path.module}/wordpress-install.sh", {
    db_endpoint       = module.db.db_instance_endpoint #var.rds_endpoint 
    db_name           = var.wordpress_db_name
    db_user           = var.wordpress_db_user
    db_password       = var.wordpress_db_password
    wp_admin_user     = var.wp_admin_user
    wp_admin_password = var.wp_admin_password
    wp_admin_email    = var.wp_admin_email
    wp_title          = var.wp_title
  })
}


resource "aws_launch_template" "wordpress" {
  name_prefix   = "wordpress-lt"
  image_id      = data.aws_ami.amazon_linux.id
  instance_type = "t3.micro"
  user_data     = base64encode(local.user_data)
  ebs_optimized = true


  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [aws_security_group.alb_sg.id]
    delete_on_termination       = true
    device_index                = 0
  }
}

# module "wordpress_asg" {
#   source  = "terraform-aws-modules/autoscaling/aws"
#   version = "~> 9.0" #"~> 6.10"

#   name                = "wordpress-asg"
#   min_size            = 2
#   max_size            = 4
#   desired_capacity    = 2
#   vpc_zone_identifier = module.vpc[0].private_subnets
#   health_check_type = "ELB"

#   create_launch_template  = false
#   launch_template_name         = "wordpress-lt" #aws_launch_template.wordpress.name
#   #launch_template_version = true

#   launch_template_version = "$Latest"



#   #target_group_arns = [module.alb.target_groups["wordpress_tg"].arn]

#   security_groups   = [aws_security_group.alb_sg.id]

#   scaling_policies = {
#     scale_up = {
#       policy_type = "TargetTrackingScaling"
#       target_tracking_configuration = {
#         predefined_metric_specification = {
#           predefined_metric_type = "ASGAverageCPUUtilization"
#         }
#         target_value = 70.0
#       }
#     }
#   }

#   tags = {
#    project = var.project_name
#    environment = var.environment
#    name = "${var.project_name}-${var.environment}-vpc"
#   }
# }

module "wordpress_asg" {
  source  = "terraform-aws-modules/autoscaling/aws"
  version = "~> 9.0"

  name                = "wordpress-asg"
  min_size            = 2
  max_size            = 2
  desired_capacity    = 2
  vpc_zone_identifier = module.vpc[0].public_subnets
  health_check_type   = "ELB"

  create_launch_template  = false
  launch_template_id      = aws_launch_template.wordpress.id
  launch_template_version = "$Latest"

  # network_interfaces = [{
  #   associate_public_ip_address = true
  # }]

  traffic_source_attachments = {
    wordpress_tg = {
      traffic_source_identifier = module.alb.target_groups["wordpress_tg"].arn
      # traffic_source_type optional, but default is "elbv2"
    }
  }
  security_groups = [aws_security_group.alb_sg.id]

  scaling_policies = {
    scale_up = {
      policy_type = "TargetTrackingScaling"
      target_tracking_configuration = {
        predefined_metric_specification = {
          predefined_metric_type = "ASGAverageCPUUtilization"
        }
        target_value = 70.0
      }
    }
  }

  tags = {
    project     = var.project_name
    environment = var.environment
    name        = "${var.project_name}-${var.environment}-vpc"
  }
}
