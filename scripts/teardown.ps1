# Pura kind cluster delete (Docker container hata deta hai). Cloudflare tunnel dashboard me rahega - wahan se delete karo agar chahiye.
param([string]$ClusterName = "demo")
kind delete cluster --name $ClusterName
