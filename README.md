# Nexus · Despliegue de evaluación AWS

| Requisito de la rúbrica               | Cómo se cumple                                                                                           |
| ------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| Mínimo 3 nodos en AWS                 | NODO 1 (EC2 AZ-a) + NODO 2 (EC2 AZ-b) + RDS PostgreSQL                                                   |
| 2 servicios distintos comunicándose   | Servicio A: API REST en Node.js · Servicio B: PostgreSQL en RDS                                          |
| Protocolos, puertos, SGs documentados | HTTP/80 (Internet → ALB), HTTP/8080 (ALB → EC2), PostgreSQL/5432 (EC2 → RDS). SGs en cadena              |
| Conexión cross-AZ                     | NODO 2 (en AZ-b) consulta RDS (en AZ-a) por 5432                                                         |
| Evidencia funcional                   | `/health` ejecuta `SELECT NOW()` y devuelve el resultado + AZ + instance ID. CloudWatch logs vía journal |

**Costo estimado:** dentro de free tier si la cuenta es nueva. Estimado sin free tier: ~ USD 30 / mes (mayoría ALB y RDS).

---

## Arquitectura desplegada

```
Internet
   │  HTTP/80
   ▼
┌──────────────────────────────────────────────────┐
│  Application Load Balancer (sg_alb)              │
│  subredes publicas: 10.0.1.0/24, 10.0.2.0/24     │
└────────────┬────────────────────┬────────────────┘
             │ HTTP/8080          │ HTTP/8080
             ▼                    ▼
   ┌──────────────────┐  ┌──────────────────┐
   │  NODO 1 (EC2)    │  │  NODO 2 (EC2)    │
   │  AZ-a · t3.micro │  │  AZ-b · t3.micro │
   │  Node.js :8080   │  │  Node.js :8080   │
   │  sg_app          │  │  sg_app          │
   └────────┬─────────┘  └────────┬─────────┘
            │  PostgreSQL/5432    │  PostgreSQL/5432  (cross-AZ ✓)
            └──────────┬──────────┘
                       ▼
            ┌─────────────────────┐
            │  NODO 3: RDS PG     │
            │  AZ-a · db.t3.micro │
            │  sg_db              │
            └─────────────────────┘
```

---

## Prerrequisitos

1. AWS CLI configurado con un usuario con permisos para crear VPC, EC2, RDS, IAM, ALB.
   ```bash
   aws configure   # o aws sso login
   aws sts get-caller-identity   # verificar
   ```
2. Terraform ≥ 1.6 instalado.
   ```bash
   terraform version
   ```
3. Cuenta sin recursos previos en `sa-east-1` (o cambia `region` en `variables.tf`).

---

## Despliegue paso a paso

```bash
cd terraform

# 1. Inicializar (descarga providers)
terraform init

# 2. Ver el plan (no aplica nada)
terraform plan

# 3. Aplicar (tarda ~6-8 min por el RDS)
terraform apply
# escribir "yes" cuando lo pida
```

Cuando termine, te muestra los outputs:

```
alb_health_endpoint = "http://nexus-eval-alb-xxx.sa-east-1.elb.amazonaws.com/health"
node1_info = { az = "sa-east-1a", instance_id = "i-...", ... }
node2_info = { az = "sa-east-1b", instance_id = "i-...", ... }
rds_info   = { az = "sa-east-1a", endpoint = "nexus-eval-db.xxx.rds.amazonaws.com", ... }
```

**Espera 2-3 minutos adicionales** después del `apply` para que el `user_data` termine de instalar Node.js y arrancar el servicio. El target group muestra `unhealthy` hasta entonces — es normal.

---

## Evidencias a capturar

### 1. Consola — recursos creados

| Captura                                  | Dónde                                                 |
| ---------------------------------------- | ----------------------------------------------------- |
| VPC con sus subredes                     | EC2 → VPC → `nexus-eval-vpc`                          |
| ALB activo con 2 targets healthy         | EC2 → Load Balancers → `nexus-eval-alb` → Targets     |
| 2 EC2 corriendo en AZs distintas         | EC2 → Instances filtrado por tag `Project=nexus-eval` |
| RDS en estado `available`                | RDS → Databases → `nexus-eval-db`                     |
| Security Groups con las reglas en cadena | EC2 → Security Groups (3)                             |

### 2. Comunicación funcional — curl al ALB

```bash
ALB=$(terraform output -raw alb_dns_name)

# 5 llamadas para que el ALB reparta entre NODO 1 y NODO 2:
for i in 1 2 3 4 5; do
  echo "--- llamada $i ---"
  curl -s $ALB/health | head -c 400; echo
done
```

**Respuesta esperada** (variando entre NODO-1 y NODO-2):

```json
{
  "service": "nexus-api-eval",
  "node_id": "NODO-2",
  "node_az": "sa-east-1b",
  "instance_id": "i-0abc...",
  "db": "ok",
  "db_result": {
    "ts": "2026-06-09T15:42:11.123Z",
    "db": "nexusdb",
    "server_ip": "10.0.11.45"
  },
  "ts": "2026-06-09T15:42:11.150Z"
}
```

Lo importante para la evidencia:

- `node_id` y `node_az` distintos entre llamadas → demuestra balanceo entre las 2 EC2
- `db: "ok"` → conexión EC2 → RDS funcional
- `server_ip` de RDS en `10.0.11.x` (subred db_a, AZ-a)
- Cuando `node_az` es `sa-east-1b` y `server_ip` es de AZ-a → **conexión cross-AZ documentada ✓**

### 3. Logs en la EC2 (CloudWatch journal)

Conectar a una EC2 con Session Manager:

```bash
aws ssm start-session --target $(terraform output -raw node1_info | jq -r .instance_id)
```

Dentro de la EC2:

```bash
sudo journalctl -u nexus -n 50 --no-pager
```

Se ven líneas como:

```
[nexus-api-eval] listening on 8080
{"event":"health_check","node_id":"NODO-1","node_az":"sa-east-1a","db":"ok","ts":"..."}
```

Capturar este output como evidencia de logs.

### 4. Consola RDS — Performance Insights / Monitoring

RDS → Databases → `nexus-eval-db` → Monitoring → ver gráfico de conexiones activas. Mientras se hacen `curl` al ALB, sube el contador.

---

## Tabla de comunicación (para el documento final)

| Origen       | Destino           | Protocolo      | Puerto   | SG origen → SG destino | Cross-AZ             |
| ------------ | ----------------- | -------------- | -------- | ---------------------- | -------------------- |
| Cliente HTTP | ALB               | HTTP/REST      | 80       | 0.0.0.0/0 → sg_alb     | N/A                  |
| ALB          | NODO 1 (EC2 AZ-a) | HTTP/REST      | 8080     | sg_alb → sg_app        | No                   |
| ALB          | NODO 2 (EC2 AZ-b) | HTTP/REST      | 8080     | sg_alb → sg_app        | Sí (ALB es multi-AZ) |
| NODO 1       | RDS (AZ-a)        | PostgreSQL     | 5432     | sg_app → sg_db         | No                   |
| **NODO 2**   | **RDS (AZ-a)**    | **PostgreSQL** | **5432** | **sg_app → sg_db**     | **Sí ✓**             |

---

## Limpieza (importante para no gastar)

```bash
terraform destroy
# escribir "yes"
```

Tarda ~5-7 min por el RDS. Después borra todo y deja el state vacío.

---

## Troubleshooting

| Síntoma                                   | Causa                      | Solución                                                                                                                        |
| ----------------------------------------- | -------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| `target unhealthy` después de 5 min       | user_data falló            | SSM a la EC2: `sudo cat /var/log/cloud-init-output.log`                                                                         |
| `curl /health` devuelve `db: error`       | RDS aún no listo o SG mal  | Esperar 2 min más; revisar SG_db permite SG_app                                                                                 |
| `Error: timeout waiting for state` en RDS | RDS tarda 6-8 min normales | Esperar; no cancelar                                                                                                            |
| Free tier excedido                        | Cuenta no nueva            | Cambiar a `db.t3.micro` y `t3.nano` no aplica para RDS Postgres — borrar y volver a crear en cuenta nueva, o pagar las ~$30/mes |

---

## Estructura del repo

```
terraform/
├── main.tf            # VPC, subredes, IGW, route tables
├── security.tf        # 3 SGs en cadena
├── compute.tf         # ALB + 2 EC2 + IAM role SSM
├── database.tf        # RDS PostgreSQL
├── variables.tf       # region, project_name, db_*
├── outputs.tf         # ALB DNS, info de cada nodo
├── userdata.sh.tftpl  # bootstrap de las EC2 (Node.js + API)
└── README.md          # este archivo
```
