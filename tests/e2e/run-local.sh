#!/usr/bin/env bash
# Exige: supabase start, painel compilado em app/build/web e Playwright disponível.
# SHOTS=/pasta salva as telas.
set -euo pipefail
cd "$(dirname "$0")/../.."
status=$(${SUPABASE_BIN:-supabase} status -o env 2>/dev/null | tr -d '"')
export SUPABASE_ANON_KEY=$(sed -n 's/^ANON_KEY=//p' <<<"$status")
export SUPABASE_SERVICE_ROLE_KEY=$(sed -n 's/^SERVICE_ROLE_KEY=//p' <<<"$status")
for t in ${@:-onboarding operation}; do node "tests/e2e/$t.mjs"; done
