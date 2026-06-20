#!/usr/bin/env bash

# ==============================================================================
# Teardown Script for KCD Kuala Lumpur 2026 Policy Workshop
# Deletes the local Kind cluster.
# ==============================================================================

set -euo pipefail

CLUSTER_NAME="kcd-kl-2026"

echo "⏳ Deleting Kind cluster '${CLUSTER_NAME}'..."
kind delete cluster --name "${CLUSTER_NAME}"
echo "✅ Teardown complete."
