output "alb_dns_name" {
  description = "URL del ALB — pegar en navegador o curl"
  value       = "http://${aws_lb.main.dns_name}"
}

output "alb_health_endpoint" {
  description = "Endpoint /health para probar comunicacion EC2 ↔ RDS"
  value       = "http://${aws_lb.main.dns_name}/health"
}

output "node1_info" {
  value = {
    instance_id = aws_instance.node1.id
    az          = aws_instance.node1.availability_zone
    private_ip  = aws_instance.node1.private_ip
  }
}

output "node2_info" {
  value = {
    instance_id = aws_instance.node2.id
    az          = aws_instance.node2.availability_zone
    private_ip  = aws_instance.node2.private_ip
  }
}

output "rds_info" {
  value = {
    endpoint = aws_db_instance.main.address
    port     = aws_db_instance.main.port
    az       = aws_db_instance.main.availability_zone
    db_name  = aws_db_instance.main.db_name
  }
}

output "db_password" {
  description = "Password generado de la BD (sensible)"
  value       = random_password.db.result
  sensitive   = true
}
