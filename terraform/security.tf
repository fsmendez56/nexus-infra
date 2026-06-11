###############################################################################
# Security Groups — tres SGs en cadena (defensa en profundidad)
#
# Internet ─ HTTP/80 ─> sg_alb ─ HTTP/8080 ─> sg_app ─ Postgres/5432 ─> sg_db
#
# Cada SG referencia al SG anterior por ID, no por CIDR, para que la cadena
# sea estricta. Egress permitido a 0.0.0.0/0 en sg_alb y sg_app (para que las
# EC2 puedan instalar paquetes). sg_db sin egress libre.
###############################################################################

# --- SG del Load Balancer ---------------------------------------------------
resource "aws_security_group" "alb" {
  name        = "${var.project_name}-sg-alb"
  description = "Permite HTTP desde Internet al ALB"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP desde Internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "Salida al backend EC2 (8080)"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags, { Name = "${var.project_name}-sg-alb" })
}

# --- SG de las EC2 (app) ----------------------------------------------------
resource "aws_security_group" "app" {
  name        = "${var.project_name}-sg-app"
  description = "Permite 8080 desde el ALB unicamente"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "App 8080 solo desde SG del ALB"
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    description = "Salida libre para instalar paquetes y hablar con RDS"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(local.tags, { Name = "${var.project_name}-sg-app" })
}

# --- SG de la BD ------------------------------------------------------------
resource "aws_security_group" "db" {
  name        = "${var.project_name}-sg-db"
  description = "Permite Postgres 5432 solo desde SG de la app"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "Postgres 5432 solo desde SG de la app"
    from_port       = 5432
    to_port         = 5432
    protocol        = "tcp"
    security_groups = [aws_security_group.app.id]
  }

  # Sin egress explícito = solo respuestas a conexiones establecidas.
  egress {
    description = "Sin salida"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["127.0.0.1/32"]
  }

  tags = merge(local.tags, { Name = "${var.project_name}-sg-db" })
}
