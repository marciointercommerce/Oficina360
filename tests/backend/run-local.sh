#!/usr/bin/env bash
# Roda os testes de backend contra o Supabase local já iniciado (supabase start).
set -euo pipefail
cd "$(dirname "$0")/../.."
status=$(${SUPABASE_BIN:-supabase} status -o env 2>/dev/null | tr -d '"')
export SUPABASE_ANON_KEY=$(sed -n 's/^ANON_KEY=//p' <<<"$status")
export SUPABASE_SERVICE_ROLE_KEY=$(sed -n 's/^SERVICE_ROLE_KEY=//p' <<<"$status")
cd tests/backend && node --test
