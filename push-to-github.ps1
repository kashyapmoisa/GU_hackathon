#!/usr/bin/env powershell
# push-to-github.ps1
# Run this ONCE to connect to GitHub and push everything.
# Usage: .\push-to-github.ps1 -RepoUrl "https://github.com/YOUR_USERNAME/aegis_mesh.git"

param(
    [Parameter(Mandatory=$true)]
    [string]$RepoUrl
)

Write-Host "🔗 Adding remote origin..." -ForegroundColor Cyan
git remote add origin $RepoUrl

Write-Host "📤 Pushing all branches..." -ForegroundColor Cyan
git push -u origin master

Write-Host "🏷️  Pushing tags (including v0.5.0)..." -ForegroundColor Cyan
git push origin --tags

Write-Host ""
Write-Host "✅ Done! Check your repository at:" -ForegroundColor Green
Write-Host "   $($RepoUrl -replace '\.git$','')" -ForegroundColor Yellow
Write-Host ""
Write-Host "CI will automatically:" -ForegroundColor White
Write-Host "  • Run flutter analyze + flutter test on every push" -ForegroundColor Gray
Write-Host "  • Build debug APK as a downloadable artifact" -ForegroundColor Gray
Write-Host "  • Build signed release APK when you push a vX.Y.Z tag" -ForegroundColor Gray
