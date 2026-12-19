<#
  kind cluster + Traefik + ArgoCD + (optional) Cloudflare Tunnel - Windows (Docker Desktop) pe

  Usage (PowerShell, repo root se):
    .\scripts\setup.ps1                                        # sirf local
    .\scripts\setup.ps1 -TunnelToken "<cloudflare-token>"      # + bahar se access
    .\scripts\setup.ps1 -GitHubUser me -GitHubPat ghp_xxx      # private repo / private GHCR images

  Pehli baar script block ho to:  Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
#>
param(
  [string]$ClusterName = "demo",
  [string]$TunnelToken = $env:CF_TUNNEL_TOKEN,
  [string]$GitHubUser  = $env:GH_USER,
  [string]$GitHubPat   = $env:GH_PAT
)
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

function Exec([scriptblock]$Block) {
  & $Block
  if ($LASTEXITCODE -ne 0) { throw "Command failed (exit $LASTEXITCODE): $Block" }
}
function Ensure-Namespace([string]$Ns) {
  Exec { kubectl create namespace $Ns --dry-run=client -o yaml | kubectl apply -f - | Out-Null }
}
function Step([string]$Msg) { Write-Host "`n>> $Msg" -ForegroundColor Cyan }

# ---------- 0. Prerequisites ----------
Step "Prerequisites check"
foreach ($c in "docker", "kind", "kubectl", "helm") {
  if (-not (Get-Command $c -ErrorAction SilentlyContinue)) {
    throw "$c nahi mila. Install: winget install Docker.DockerDesktop Kubernetes.kind Kubernetes.kubectl Helm.Helm"
  }
}
docker info *> $null
if ($LASTEXITCODE -ne 0) { throw "Docker Desktop chalu nahi hai - pehle start karo." }

$repoUrl = (Select-String -Path argocd/demo-dev.yaml -Pattern 'repoURL:\s*(\S+)').Matches[0].Groups[1].Value
if ($repoUrl -match "GH_OWNER") { throw "Pehle .\scripts\init.ps1 chalao (placeholders replace karne ke liye)." }

# ---------- 1. kind cluster ----------
Step "kind cluster '$ClusterName'"
$existing = kind get clusters 2>$null
if ($existing -contains $ClusterName) {
  Write-Host "   already exists - reuse kar rahe hain"
} else {
  Exec { kind create cluster --name $ClusterName --config platform/kind-config.yaml --wait 120s }
}
Exec { kubectl config use-context "kind-$ClusterName" | Out-Null }

# ---------- 2. Helm repos ----------
Step "Helm repos"
Exec { helm repo add traefik https://traefik.github.io/charts --force-update | Out-Null }
Exec { helm repo add argo https://argoproj.github.io/argo-helm --force-update | Out-Null }
Exec { helm repo update | Out-Null }

# ---------- 3. Traefik ----------
Step "Traefik ingress controller (host :80 -> NodePort 30080)"
Exec { helm upgrade --install traefik traefik/traefik -n traefik --create-namespace -f platform/traefik-values.yaml --wait --timeout 5m }

# ---------- 4. ArgoCD ----------
Step "ArgoCD"
Exec { helm upgrade --install argocd argo/argo-cd -n argocd --create-namespace -f platform/argocd-values.yaml --wait --timeout 10m }
Exec { kubectl apply -f platform/argocd-ingress.yaml }

# ---------- 5. App namespaces + GHCR pull secret ----------
Step "App namespaces"
foreach ($ns in "demo-dev", "demo-prod") {
  Ensure-Namespace $ns
  if ($GitHubUser -and $GitHubPat) {
    Exec { kubectl -n $ns create secret docker-registry ghcr-pull --docker-server=ghcr.io --docker-username=$GitHubUser --docker-password=$GitHubPat --dry-run=client -o yaml | kubectl apply -f - | Out-Null }
    Write-Host "   ghcr-pull secret -> $ns"
  }
}

# ---------- 6. Private repo credentials for ArgoCD ----------
if ($GitHubUser -and $GitHubPat) {
  Step "ArgoCD repo credentials ($repoUrl)"
  Exec { kubectl -n argocd create secret generic repo-demo --from-literal=type=git --from-literal=url=$repoUrl --from-literal=username=$GitHubUser --from-literal=password=$GitHubPat --dry-run=client -o yaml | kubectl apply -f - | Out-Null }
  Exec { kubectl -n argocd label secret repo-demo argocd.argoproj.io/secret-type=repository --overwrite | Out-Null }
}

# ---------- 7. Cloudflare Tunnel ----------
if ($TunnelToken) {
  Step "Cloudflare Tunnel connector"
  Ensure-Namespace "cloudflared"
  Exec { kubectl -n cloudflared create secret generic cloudflared-token --from-literal=token=$TunnelToken --dry-run=client -o yaml | kubectl apply -f - | Out-Null }
  Exec { kubectl apply -f platform/cloudflared.yaml }
  Exec { kubectl -n cloudflared rollout status deploy/cloudflared --timeout=180s }
} else {
  Write-Host "`n   (TunnelToken nahi diya - bahar se access skip. Quick test: cloudflared tunnel --url http://dev.localtest.me:80 --http-host-header dev.localtest.me)" -ForegroundColor Yellow
}

# ---------- 8. ArgoCD Applications ----------
Step "ArgoCD Applications (dev = auto-sync, prod = manual)"
Exec { kubectl apply -f argocd/ }

# ---------- Done ----------
$pwB64 = kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}'
$pw = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($pwB64))

Write-Host "`n==================== READY ====================" -ForegroundColor Green
Write-Host " ArgoCD : http://argocd.localtest.me   (admin / $pw)"
Write-Host " Dev    : http://dev.localtest.me"
Write-Host " Prod   : http://prod.localtest.me"
Write-Host " Pehle CI run tak pods ImagePullBackOff dikhenge - normal hai."
Write-Host "================================================" -ForegroundColor Green
