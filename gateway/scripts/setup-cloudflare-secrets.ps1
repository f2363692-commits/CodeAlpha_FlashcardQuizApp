# Safe Interactive Cloudflare Workers Secrets Setup Script (Phase 3 Staging)
# NEVER paste API keys into chat, git commits, or source files.
# Run directly in your local PowerShell terminal:
#   cd "E:\Flashcard Quiz App\gateway"
#   .\scripts\setup-cloudflare-secrets.ps1

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Write-Host "=== Flashcard AI Gateway — Secure Cloudflare Workers Secrets Setup ===" -ForegroundColor Cyan

# 1. Verify Cloudflare Wrangler authentication
Write-Host "`n[1/4] Checking Cloudflare Wrangler authentication..." -ForegroundColor Yellow
$whoamiOutput = npx wrangler whoami 2>&1 | Out-String
if ($whoamiOutput -match "not authenticated") {
    Write-Host "Not logged in to Cloudflare. Launching browser login (npx wrangler login)..." -ForegroundColor Yellow
    npx wrangler login
} else {
    Write-Host "Cloudflare Wrangler authenticated." -ForegroundColor Green
}

# 2. Configure mandatory JWT signing secret (auto-generated locally if user prefers)
Write-Host "`n[2/4] Setting JWT_SIGNING_SECRET in Cloudflare Workers Secrets..." -ForegroundColor Yellow
Write-Host "Tip: Paste a random 32+ byte secret (never commit it)." -ForegroundColor DarkGray
npx wrangler secret put JWT_SIGNING_SECRET

# 3. Configure AI Provider API Keys directly into Cloudflare encrypted Secrets
Write-Host "`n[3/4] Setting AI Provider Secrets (entered directly into Cloudflare; never stored in repo)..." -ForegroundColor Yellow

$secrets = @(
    @{ Name = "GOOGLE_AI_STUDIO_API_KEY"; Note = "Google AI Studio Free Tier key (unbilled project)" },
    @{ Name = "GROQ_API_KEY";             Note = "Groq key (connected with 0 enabled models in FREE_ONLY_MODE until $0 pricing is verified)" },
    @{ Name = "OPENROUTER_API_KEY";       Note = "OpenRouter key (strictly filtered to :free models with prompt=='0' and completion=='0')" },
    @{ Name = "UNOROUTER_API_KEY";        Note = "UnoRouter key (strictly filtered to is_free=true, online=true, input_price=0, output_price=0, !is_fixed_price)" }
)

foreach ($s in $secrets) {
    Write-Host "`n-> $($s.Name): $($s.Note)" -ForegroundColor Cyan
    $choice = Read-Host "Set $($s.Name) now? [Y/n]"
    if ($choice -eq "" -or $choice -match "^[Yy]$") {
        npx wrangler secret put $s.Name
    } else {
        Write-Host "Skipped $($s.Name) (provider remains disabled)." -ForegroundColor DarkGray
    }
}

# 4. Optional: Play Integrity Server-Side Service Account JSON
Write-Host "`n[4/4] Optional: Google Play Integrity Service Account JSON (for server-side token decoding)" -ForegroundColor Yellow
$piChoice = Read-Host "Set PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON now? [y/N]"
if ($piChoice -match "^[Yy]$") {
    npx wrangler secret put PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON
}

Write-Host "`nDone! Verify secret names (values are never shown):" -ForegroundColor Green
npx wrangler secret list
Write-Host "`nNext: Deploy staging Worker and run POST /v1/staging/verify-providers:" -ForegroundColor Cyan
Write-Host "  npx wrangler deploy"
Write-Host "  Invoke-RestMethod -Method Post -Uri https://<your-worker>.workers.dev/v1/staging/verify-providers | ConvertTo-Json -Depth 6"
