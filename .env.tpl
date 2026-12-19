# 1Password-CLI-Vorlage: wird von start.sh/launchd-pilisten.sh/backup-s3.sh per
#   op run --env-file=.env.tpl -- <befehl>
# geladen. Die eigentlichen Werte liegen in 1Password (Vault Private, Item pi-listen-secrets).
# Keine Secrets in dieser Datei!
SONIOX_API_KEY=op://pi-listen/pi-listen-secrets/SONIOX_API_KEY
DEEPGRAM_API_KEY=op://pi-listen/pi-listen-secrets/DEEPGRAM_API_KEY
TYPESAFE_API_KEY=op://pi-listen/pi-listen-secrets/TYPESAFE_API_KEY
CLOUDFLARE_ACCOUNT_ID=op://pi-listen/pi-listen-secrets/CLOUDFLARE_ACCOUNT_ID
CLOUDFLARE_API_KEY=op://pi-listen/pi-listen-secrets/CLOUDFLARE_API_KEY
AI_GATEWAY_API_KEY=op://pi-listen/pi-listen-secrets/AI_GATEWAY_API_KEY
S3_BUCKET=op://pi-listen/pi-listen-secrets/S3_BUCKET
S3_ENDPOINT_URL=op://pi-listen/pi-listen-secrets/S3_ENDPOINT_URL
S3_PREFIX=op://pi-listen/pi-listen-secrets/S3_PREFIX
S3_INCLUDE_SESSIONS=op://pi-listen/pi-listen-secrets/S3_INCLUDE_SESSIONS
S3_EXTRA_PATHS=op://pi-listen/pi-listen-secrets/S3_EXTRA_PATHS
AWS_ACCESS_KEY_ID=op://pi-listen/pi-listen-secrets/AWS_ACCESS_KEY_ID
AWS_SECRET_ACCESS_KEY=op://pi-listen/pi-listen-secrets/AWS_SECRET_ACCESS_KEY
AWS_DEFAULT_REGION=op://pi-listen/pi-listen-secrets/AWS_DEFAULT_REGION
