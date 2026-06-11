###############################################################################
# ALB + 2 EC2 (una por AZ) + rol IAM para Session Manager.
# La EC2 corre una mini API Node.js (server.js inyectado via user_data) que:
#   GET /         → mensaje + AZ + instance id
#   GET /health   → ejecuta SELECT NOW() contra RDS y devuelve el resultado
###############################################################################

# --- AMI Amazon Linux 2023 (siempre la mas reciente) ------------------------
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-kernel-6.1-x86_64"]
  }
}

# --- Rol IAM para Session Manager (sin necesidad de SSH key) ----------------
data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "ec2" {
  name               = "${var.project_name}-ec2-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ec2" {
  name = "${var.project_name}-ec2-profile"
  role = aws_iam_role.ec2.name
}

# --- ALB --------------------------------------------------------------------
resource "aws_lb" "main" {
  name               = "${var.project_name}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = [aws_subnet.public_a.id, aws_subnet.public_b.id]
  tags               = merge(local.tags, { Name = "${var.project_name}-alb" })
}

resource "aws_lb_target_group" "api" {
  name        = "${var.project_name}-tg"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = aws_vpc.main.id
  target_type = "instance"

  health_check {
    path                = "/health"
    interval            = 30
    timeout             = 10
    healthy_threshold   = 2
    unhealthy_threshold = 3
    matcher             = "200"
  }

  tags = merge(local.tags, { Name = "${var.project_name}-tg" })
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }
}

# --- EC2 NODO 1 (AZ-a) ------------------------------------------------------
resource "aws_instance" "node1" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = "t3.micro"  # free tier
  subnet_id                   = aws_subnet.public_a.id
  vpc_security_group_ids      = [aws_security_group.app.id]
  iam_instance_profile        = aws_iam_instance_profile.ec2.name
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/userdata.sh.tftpl", {
    db_host = aws_db_instance.main.address
    db_user = var.db_username
    db_pass = random_password.db.result
    db_name = var.db_name
    node_id = "NODO-1"
  })

  user_data_replace_on_change = true

  tags = merge(local.tags, {
    Name = "${var.project_name}-node-1"
    Node = "NODO-1"
    AZ   = local.az_a
  })

  depends_on = [aws_db_instance.main]
}

# --- EC2 NODO 2 (AZ-b) ------------------------------------------------------
resource "aws_instance" "node2" {
  ami                         = data.aws_ami.al2023.id
  instance_type               = "t3.micro"
  subnet_id                   = aws_subnet.public_b.id
  vpc_security_group_ids      = [aws_security_group.app.id]
  iam_instance_profile        = aws_iam_instance_profile.ec2.name
  associate_public_ip_address = true

  user_data = templatefile("${path.module}/userdata.sh.tftpl", {
    db_host = aws_db_instance.main.address
    db_user = var.db_username
    db_pass = random_password.db.result
    db_name = var.db_name
    node_id = "NODO-2"
  })

  user_data_replace_on_change = true

  tags = merge(local.tags, {
    Name = "${var.project_name}-node-2"
    Node = "NODO-2"
    AZ   = local.az_b
  })

  depends_on = [aws_db_instance.main]
}

# --- Registro de las EC2 en el target group ---------------------------------
resource "aws_lb_target_group_attachment" "node1" {
  target_group_arn = aws_lb_target_group.api.arn
  target_id        = aws_instance.node1.id
  port             = 8080
}

resource "aws_lb_target_group_attachment" "node2" {
  target_group_arn = aws_lb_target_group.api.arn
  target_id        = aws_instance.node2.id
  port             = 8080
}
