<#
  Placeholders replace karta hai (sirf ek baar chalao, git push se pehle)
  Usage:
    .\scripts\init.ps1 -Owner my-github-user -Repo kind-gitops-demo -Domain neetpaths.com
  -Domain optional: Cloudflare pe jo domain hai. Nahi diya to example.com hi rahega (sirf local access).
#>
param(
  [Parameter(Mandatory = $true)][string]$Owner,
  [Parameter(Mandatory = $true)][string]$Repo,
  [string]$Domain = "example.com"
)
$ErrorActionPreference = "Stop"
Set-Location (Split-Path $PSScriptRoot -Parent)

$ownerLower = $Owner.ToLower()   # GHCR image names lowercase hone chahiye
$files = Get-ChildItem -Recurse -File -Include *.yaml, *.yml |
  Where-Object { $_.FullName -notmatch '\\\.github\\' }

foreach ($f in $files) {
  $c = [IO.File]::ReadAllText($f.FullName)
  $n = $c.Replace("ghcr.io/GH_OWNER", "ghcr.io/$ownerLower").
          Replace("GH_OWNER", $Owner).
          Replace("GH_REPO", $Repo).
          Replace("example.com", $Domain)
  if ($n -ne $c) {
    [IO.File]::WriteAllText($f.FullName, $n, (New-Object Text.UTF8Encoding($false)))
    Write-Host "updated: $($f.FullName)"
  }
}
Write-Host ""
Write-Host "Done. Ab: git init; git add .; git commit -m init; git remote add origin https://github.com/$Owner/$Repo.git; git push -u origin main" -ForegroundColor Green
