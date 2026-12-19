# kind (Windows local) + GitHub Actions + ArgoCD — Web + App GitOps Demo

## Architecture

```
  git push (web/ ya app/ change)
        │
        ▼
┌───────────────────── GitHub ─────────────────────┐
│ Actions: build web+app ──push──▶ GHCR            │
│          (ghcr.io/<you>/demo-web, demo-app)      │
│        └─commit──▶ k8s/overlays/dev (new tag)    │
└──────────────────────────────────────────────────┘
        ▲ ArgoCD har 60s Git poll karta hai (outbound)     ▲ image pull (outbound)
        │                                                  │
┌──── Windows laptop: Docker Desktop ── kind cluster "demo" ─────────────────────┐
│  ArgoCD ──sync──▶ ns demo-dev (auto)  /  ns demo-prod (manual)                 │
│                       web (nginx) ◀── / ──┐                                    │
│                       app (node)  ◀─ /api ┤ Traefik (NodePort 30080 → host :80)│
│  cloudflared (2 pods) ── outbound tunnel ─┘                                    │
└────────────────────────────────────────────────────────────────────────────────┘
        ▲                                   ▲
  Laptop browser                      Internet users
  http://dev.localtest.me             https://demo-dev.<domain>  (Cloudflare Tunnel)
```

**Is design ki khaas baat:** GitHub Actions ko tumhare laptop tak pahunchne ki zaroorat nahi padti. Actions sirf GHCR me image push karta hai aur Git me naya tag commit karta hai. Laptop pe chal raha ArgoCD khud GitHub ko poll karta hai, yaani pull model. Isme public IP, port-forwarding ya self-hosted runner, kuch nahi chahiye.

## Folder structure
```
.github/workflows/ci.yaml   CI: build → GHCR → dev tag bump; manual prod promote
web/  app/                  source + Dockerfiles
k8s/base                    Deployments + Services
k8s/overlays/dev|prod       namespace, image tags, Ingress (local + public host)
argocd/                     ArgoCD Applications
platform/                   kind config, Traefik, ArgoCD values, cloudflared
scripts/                    init.ps1, setup.ps1, teardown.ps1
```

## 1. Windows prerequisites (ek baar)
PowerShell (Admin):
```powershell
winget install Docker.DockerDesktop Kubernetes.kind Kubernetes.kubectl Helm.Helm Git.Git Cloudflare.cloudflared
```
- Docker Desktop → Settings → **Use WSL 2 based engine** ON. Resources ke liye 4 CPU / 6-8 GB RAM theek hai.
- Script block ho to: `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`
- Port 80 busy ho (IIS etc.) to `platform/kind-config.yaml` me `hostPort` ko 8080 kar do.

## 2. GitHub repo banao + placeholders
```powershell
# GitHub pe khali repo banao: kind-gitops-demo
.\scripts\init.ps1 -Owner <github-user> -Repo kind-gitops-demo -Domain <cloudflare-domain>
git init; git add .; git commit -m "init"; git branch -M main
git remote add origin https://github.com/<github-user>/kind-gitops-demo.git
git push -u origin main
```
GitHub repo settings:
- **Settings → Actions → General → Workflow permissions → Read and write**
- **Settings → Environments → New: `production`** → Required reviewers me khud ko daalo. Ye prod ka approval gate hai. Required reviewers public repo pe free hai, private repo pe paid plan chahiye.

## 3. Pehla CI run
Push hote hi workflow chal jayega (ya Actions tab → *ci-cd* → **Run workflow**).
Run ke baad **GHCR packages public karo**, ye sabse aasaan raasta hai:
GitHub profile → **Packages** → `demo-web` → Package settings → *Change visibility → Public*. Yahi `demo-app` ke liye bhi karo.
> Private hi rakhna hai to setup me `-GitHubUser`/`-GitHubPat` do (PAT scope: `read:packages`, aur private repo ho to `repo`).

## 4. Local cluster setup
```powershell
.\scripts\setup.ps1
# private repo/images:  .\scripts\setup.ps1 -GitHubUser <u> -GitHubPat <ghp_...>
```
Ye kind (1 control-plane + 1 worker), Traefik, ArgoCD aur Applications sab bana deta hai.

| Kya | Local URL |
|---|---|
| ArgoCD | http://argocd.localtest.me (admin / script ne print kiya password) |
| Dev | http://dev.localtest.me |
| Prod | http://prod.localtest.me |

`localtest.me` hamesha 127.0.0.1 pe resolve hota hai, isliye hosts file edit karne ki zaroorat nahi.

## 5. Bahar se access (Cloudflare Tunnel)

### Option A: Quick test (domain nahi chahiye, 1 command)
```powershell
cloudflared tunnel --url http://localhost:80 --http-host-header dev.localtest.me
```
→ `https://xxxx.trycloudflare.com` jaisa random URL milega, jo turant public ho jata hai. Ye sirf testing ke liye hai; window band karte hi URL chala jaata hai.

### Option B: Permanent (apna domain, cluster ke andar connector)
1. Cloudflare dashboard → **Zero Trust → Networks → Tunnels → Create tunnel** (Cloudflared) → naam `kind-demo` → **token copy karo**.
2. Usi tunnel me **Public Hostnames** add karo. Sab ka service ek hi hai:

| Public hostname | Service |
|---|---|
| `demo-dev.<domain>` | `http://traefik.traefik.svc.cluster.local:80` |
| `demo.<domain>` | `http://traefik.traefik.svc.cluster.local:80` |
| `argocd.<domain>` | `http://traefik.traefik.svc.cluster.local:80` |

3. Connector deploy karo:
```powershell
.\scripts\setup.ps1 -TunnelToken "<token>"
```
4. ⚠️ **ArgoCD ko Cloudflare Access ke peeche rakho**, kyunki admin UI public internet pe khula nahi hona chahiye. Zero Trust → Access → Applications → Self-hosted → `argocd.<domain>` → Policy: sirf tumhara email (One-time PIN).

Traefik Host header se routing karta hai, aur Ingress me local aur public dono hostnames pehle se likhe hain. Isliye ek hi tunnel se dev, prod aur ArgoCD teeno chal jaate hain.

### (Optional) Instant sync via GitHub webhook
Default me ArgoCD har 60s me Git poll karta hai. Instant sync chahiye to webhook lagao:
- GitHub repo → Settings → Webhooks → `https://argocd.<domain>/api/webhook`, content type `application/json`, event *push*.
- Cloudflare Access me `/api/webhook` path ke liye **Bypass** policy add karo, warna GitHub block ho jaayega.

## 6. Daily flow
1. `app/server.js` ya `web/index.html` me change karo, phir `git push`.
2. Actions images build karke GHCR pe `sha-abc1234` tag ke saath push karta hai, aur `k8s/overlays/dev` me naya tag commit karta hai.
3. ArgoCD lagbhag 60s me `demo-dev` sync kar deta hai, aur `http://dev.localtest.me` pe naya version dikhne lagta hai.
4. Prod ke liye: Actions → ci-cd → **Run workflow → promote_prod ✔**. Isme do approval steps hain:
   - GitHub environment approval
   - ArgoCD UI me `demo-prod` pe **SYNC**

Rollback: `git revert <deploy commit>; git push`. Ye GitOps ka sahi tareeka hai.

## Verify / debug
```powershell
kubectl get pods -A
kubectl -n demo-dev get pods,svc,ingress
curl.exe http://dev.localtest.me/api/hello
kubectl -n argocd get applications
kubectl -n cloudflared logs deploy/cloudflared
```

| Problem | Fix |
|---|---|
| `ImagePullBackOff` (pehli baar) | CI abhi chala nahi, tag `initial` hai. Ek CI run ke baad theek ho jaata hai |
| `ImagePullBackOff` baad me bhi | GHCR package private hai: public karo ya `-GitHubPat` ke saath setup dobara chalao |
| Actions push fail `403` | Workflow permissions *Read and write* karo; branch protection hai to bot ko allow karo |
| `kind create` port 80 error | Port busy hai: `netstat -ano \| findstr :80` se check karo, ya hostPort 8080 kar do |
| ArgoCD `ComparisonError` / repo not accessible | Private repo hai: `-GitHubUser/-GitHubPat` ke saath setup chalao |
| Tunnel pe 404 | Cloudflare hostname aur Ingress host same hone chahiye (`init.ps1 -Domain` sahi diya tha?) |
| Laptop restart ke baad | Docker Desktop start karo, kind cluster khud wapas aa jaata hai. Nahi aaya to `docker start demo-control-plane demo-worker` |

## Cleanup
```powershell
.\scripts\teardown.ps1
```

## Next level (seekhne ke liye)
- **Trivy / Grype scan** ko CI me add karo, aur third-party actions ko commit SHA pe pin karo (supply-chain safety).
- **ArgoCD Image Updater**: isse CI ka git-commit step hat jaata hai.
- **Argo Rollouts**: canary aur blue-green deployments locally try karo.
- **Sealed Secrets / External Secrets** se app secrets bhi Git me safely rakh sakte ho.
