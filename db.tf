
variable "aws_db_config" {
  description = "Override ALB config"
  type        = any
  default     = {}
}

locals {
  db_default = {

    engine               = "mysql"
    engine_version       = "8.0"
    major_engine_version = "8.0"
    family               = "mysql8.0" # DB parameter group
    instance_class       = "db.t3.micro"


    allocated_storage     = 20
    max_allocated_storage = 100

    db_name  = "mydb"
    username = "admin"
    port     = 3306
    password = "admin123"

    manage_master_user_password = false

    multi_az = false
    subnet_ids = module.vpc[0].private_subnets
    #db_subnet_group_name   = module.vpc[0].database_subnet_group
    vpc_security_group_ids = [aws_security_group.rds_sg.id]
    create_db_subnet_group = true

  }
  aws_db_main = merge(local.db_default, var.aws_db_config)
}

module "db" {
  source     = "terraform-aws-modules/rds/aws"
  identifier = "demodb"

  engine               = local.aws_db_main.engine
  engine_version       = local.aws_db_main.engine_version
  family               = local.aws_db_main.family
  major_engine_version = local.aws_db_main.major_engine_version
  instance_class       = local.aws_db_main.instance_class

  allocated_storage     = local.aws_db_main.allocated_storage
  max_allocated_storage = local.aws_db_main.max_allocated_storage
  create_db_subnet_group = local.aws_db_main.create_db_subnet_group
  #db_subnet_group_name  = local.aws_db_main.db_subnet_group_name

  db_name  = local.aws_db_main.db_name
  username = local.aws_db_main.username
  port     = local.aws_db_main.port
  password = local.aws_db_main.password

  manage_master_user_password = local.aws_db_main.manage_master_user_password

  multi_az               = local.aws_db_main.multi_az
  subnet_ids             = local.aws_db_main.subnet_ids
  vpc_security_group_ids = local.aws_db_main.vpc_security_group_ids

}