###############################################################################
# RDS PostgreSQL — instancia free-tier (db.t3.micro, single-AZ, 20 GB).
# La instancia vive en la subred db_a (AZ-a). El SG_app es el unico autorizado
# a llegar a su puerto 5432. publicly_accessible = false.
###############################################################################

resource "random_password" "db" {
  length           = 20
  special          = true
  override_special = "!#%&*+-_"
}

resource "aws_db_subnet_group" "main" {
  name        = "${var.project_name}-db-subnets"
  description = "Subredes privadas para RDS (sin ruta a Internet)"
  subnet_ids  = [aws_subnet.db_a.id, aws_subnet.db_b.id]
  tags        = merge(local.tags, { Name = "${var.project_name}-db-subnets" })
}

resource "aws_db_instance" "main" {
  identifier        = "${var.project_name}-db"
  engine            = "postgres"
  engine_version    = "16.4"
  instance_class    = "db.t3.micro"  # free tier
  allocated_storage = 20
  storage_type      = "gp2"
  storage_encrypted = true

  db_name  = var.db_name
  username = var.db_username
  password = random_password.db.result
  port     = 5432

  db_subnet_group_name   = aws_db_subnet_group.main.name
  vpc_security_group_ids = [aws_security_group.db.id]

  multi_az            = false  # free tier; el cross-AZ se demuestra a nivel EC2
  publicly_accessible = false
  skip_final_snapshot = true
  deletion_protection = false
  apply_immediately   = true

  tags = merge(local.tags, { Name = "${var.project_name}-db" })
}
