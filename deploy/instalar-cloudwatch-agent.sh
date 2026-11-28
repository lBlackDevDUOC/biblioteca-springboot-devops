#!/usr/bin/env bash
# ============================================================
# AMAZON CLOUDWATCH AGENT - Métricas y logs de la EC2
# ============================================================
# Envía a CloudWatch:
#   - Métricas: CPU, memoria, swap y disco (namespace Biblioteca/EC2)
#   - Logs: contenedores de Docker y User Data
#
# Requisito: la EC2 debe tener el rol IAM LabInstanceProfile
# (Acciones > Seguridad > Modificar rol de IAM).
#
# Lo ejecuta el pipeline en cada deploy; también se puede correr a mano:
#   sudo bash deploy/instalar-cloudwatch-agent.sh
# ============================================================
set -euo pipefail

CONFIG="$(cd "$(dirname "$0")" && pwd)/cloudwatch-agent.json"
CTL=/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl

# Instalación del agente (paquete oficial de Amazon Linux)
if [ ! -x "$CTL" ]; then
  sudo yum install -y amazon-cloudwatch-agent
fi

# Rol IAM disponible: sin rol el agente no puede publicar
TOKEN=$(curl -fsS -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
ROL=$(curl -fsS -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/iam/security-credentials/ || true)
if [ -z "$ROL" ]; then
  echo "AVISO: la EC2 no tiene rol IAM. Asignar LabInstanceProfile para enviar datos a CloudWatch."
  exit 1
fi
echo "Rol IAM de la instancia: $ROL"

# Carga de la configuración y reinicio del agente
sudo "$CTL" -a fetch-config -m ec2 -c "file:$CONFIG" -s
sudo "$CTL" -a status
