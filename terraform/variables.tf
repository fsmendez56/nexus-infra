variable "region" {
  description = "Region AWS donde se despliega"
  type        = string
  default     = "sa-east-1"
}

variable "project_name" {
  description = "Prefijo de nombre para todos los recursos"
  type        = string
  default     = "nexus-eval"
}

variable "db_name" {
  description = "Nombre de la base de datos inicial"
  type        = string
  default     = "nexusdb"
}

variable "db_username" {
  description = "Usuario maestro de PostgreSQL"
  type        = string
  default     = "nexusadmin"
}
