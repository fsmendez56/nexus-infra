###############################################################################
# Nexus · Despliegue de evaluación — red base
# Crea VPC + IGW + 2 subredes públicas (para EC2/ALB) + 2 subredes DB (para RDS).
# Mantiene la red lo más simple posible: sin NAT GW, sin subredes privadas APP.
# Las EC2 viven en subredes públicas para evitar costos extra; la RDS NO es
# públicamente accesible (filtrado a nivel de SG y propiedad publicly_accessible=false).
###############################################################################

terraform {
  required_version = ">= 1.6.0"
  required_providers {
    aws    = { source = "hashicorp/aws", version = "~> 5.0" }
    random = { source = "hashicorp/random", version = "~> 3.6" }
  }
}

provider "aws" {
  region = var.region
}

data "aws_availability_zones" "available" {
  state = "available"
}

locals {
  az_a = data.aws_availability_zones.available.names[0]
  az_b = data.aws_availability_zones.available.names[1]
  tags = {
    Project = var.project_name
    Owner   = "nexus-team"
    Env     = "eval"
  }
}

# --- VPC ---------------------------------------------------------------------
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags = merge(local.tags, { Name = "${var.project_name}-vpc" })
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags   = merge(local.tags, { Name = "${var.project_name}-igw" })
}

# --- Subredes públicas (ALB + EC2) -------------------------------------------
resource "aws_subnet" "public_a" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = local.az_a
  map_public_ip_on_launch = true
  tags = merge(local.tags, { Name = "${var.project_name}-public-a" })
}

resource "aws_subnet" "public_b" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.2.0/24"
  availability_zone       = local.az_b
  map_public_ip_on_launch = true
  tags = merge(local.tags, { Name = "${var.project_name}-public-b" })
}

# --- Subredes privadas DATA (RDS) --------------------------------------------
# RDS requiere un DB Subnet Group con subredes en ≥2 AZs aunque la instancia
# viva en solo una. Estas dos subredes NO tienen ruta a Internet.
resource "aws_subnet" "db_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.11.0/24"
  availability_zone = local.az_a
  tags = merge(local.tags, { Name = "${var.project_name}-db-a" })
}

resource "aws_subnet" "db_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.12.0/24"
  availability_zone = local.az_b
  tags = merge(local.tags, { Name = "${var.project_name}-db-b" })
}

# --- Route table pública: ruta default → IGW ---------------------------------
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = merge(local.tags, { Name = "${var.project_name}-rt-public" })
}

resource "aws_route_table_association" "public_a" {
  subnet_id      = aws_subnet.public_a.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public_b" {
  subnet_id      = aws_subnet.public_b.id
  route_table_id = aws_route_table.public.id
}

# Las subredes DB usan la route table principal de la VPC (sin ruta 0.0.0.0/0).
# No se asocia ninguna — quedan aisladas de Internet por diseño.
